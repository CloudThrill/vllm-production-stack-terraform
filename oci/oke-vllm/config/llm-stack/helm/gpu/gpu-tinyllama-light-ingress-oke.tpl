# This file is a Go template. Variables passed from Terraform are accessed with .VarName
servingEngineSpec:
  enableEngine: true
  # One GPU per node pool: the chart default (maxSurge 100%, maxUnavailable 0) starts the new pod
  # before stopping the old one, so on a single GPU the new pod stays Pending forever.
  strategy:
    type: Recreate
  runtimeClassName: ""  # Use nvidia default runtime for GPU
  tolerations:
    - key: "nvidia.com/gpu"
      operator: "Exists"
      effect: "NoSchedule"
  startupProbe:
    initialDelaySeconds: 180  # <- was 60, give it 3 min
    periodSeconds: 30
    failureThreshold: 120
    httpGet:
      path: /health
      port: 8000
  nodeSelector:
    workload-type: gpu
    node-group: gpu-pool
  containerSecurityContext:
    privileged: true
  modelSpec:
  - name: "tinyllama-gpu"
    repository: "docker.io/vllm/vllm-openai"
    tag: "${vllm_image_tag}"  # var.vllm_image_tag
    modelURL: "/data/models/tinyllama"
    replicaCount: 1
    requestCPU: 1
    requestMemory: "2Gi"
    requestGPU: 1
    limitCPU: 2
    limitMemory: "12Gi"
    pvcStorage: "50Gi"  # OCI block volumes start at 50GB
    storageClass: "oci-bv"  # OKE default block volume storage class (CSI)
    # The chart only mounts a /dev/shm emptyDir when vllmConfig.tensorParallelSize
    # is set. Without it the pod falls back to the runtime's 64 MiB default and the
    # engine dies with "Insufficient space in /dev/shm: 160 MiB required".
    extraVolumes:
      - name: dshm
        emptyDir:
          medium: Memory
          sizeLimit: "2Gi"
    extraVolumeMounts:
      - name: dshm
        mountPath: /dev/shm
    vllmConfig:
      # vLLM enables prefix caching by default, but this chart passes --no-enable-prefix-caching unless it is set here.
      enablePrefixCaching: true
      dtype:  "float16"   # float16 for broad compatibility (A10 also supports bfloat16)
      extraArgs:
        - "--gpu-memory-utilization=0.8"  # GPU-specific optimization
    env: []        # NEW: CPU env vars removed
    #   - name: VLLM_CPU_KVCACHE_SPACE
    #     value: "1"
    #   - name: VLLM_CPU_OMP_THREADS_BIND
    #     value: "0-1"
    initContainer:
      name: downloader
      image: docker.io/library/python:3.11-slim
      command: ["/bin/sh","-c"]
      args:
        - |
          pip install --no-cache-dir --timeout=300 "huggingface_hub" &&
          hf download TinyLlama/TinyLlama-1.1B-Chat-v1.0 \
            --local-dir /data/models/tinyllama
      env:
        - name: HUGGING_FACE_HUB_TOKEN
          valueFrom:
            secretKeyRef:
              name: hf-token-secret
              key: token
      resources:
        requests:
          cpu: "1"
          memory: "1Gi"
        limits:
          memory: "3Gi"
          cpu: "2"
      mountPvcStorage: true

routerSpec:
  enableRouter: true
  # Fully qualified: OKE worker nodes run CRI-O with short-name-mode=enforcing,
  # which rejects the chart default "lmcache/lmstack-router" as ambiguous.
  repository: "docker.io/lmcache/lmstack-router"
  tag: "latest"
  routingLogic: "roundrobin"
  resources:
    requests:
      cpu: "1"
      memory: "1Gi"
    limits:
      cpu: "2"
      memory: "2Gi"

   # Ingress configuration for the router
  ingress:
    enabled: true
    className: "nginx"  # Changed from ALB to NGINX
    annotations:
      # Basic NGINX Ingress Controller annotations
      nginx.ingress.kubernetes.io/ssl-redirect: "true"
      nginx.ingress.kubernetes.io/backend-protocol: "HTTP"

      # Health check configuration (NGINX way)
      nginx.ingress.kubernetes.io/upstream-fail-timeout: "30s"
      nginx.ingress.kubernetes.io/upstream-max-fails: "3"

      # Request size limits for large model requests/responses
      nginx.ingress.kubernetes.io/proxy-body-size: "100m"
      nginx.ingress.kubernetes.io/client-max-body-size: "100m"

      # Timeout configurations for AI model inference
      nginx.ingress.kubernetes.io/proxy-connect-timeout: "60"
      nginx.ingress.kubernetes.io/proxy-send-timeout: "300"
      nginx.ingress.kubernetes.io/proxy-read-timeout: "300"

      # TLS/SSL configuration with cert-manager
      cert-manager.io/cluster-issuer: letsencrypt-prod

    hosts:
      - host: vllm-api.${nginx_ip_hex}.nip.io  # Or Using your sslip.io , traefik.me  pattern
        paths:
          - path: /
            pathType: Prefix

    # TLS configuration with automatic certificate
    tls:
      - secretName: vllm-tls-secret
        hosts:
          - vllm-api.${nginx_ip_hex}.nip.io # Or Using your  sslip.io pattern
