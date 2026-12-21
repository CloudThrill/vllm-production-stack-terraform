# CPU-only rehearsal profile (inference_hardware = "cpu"): TinyLlama on the vLLM CPU image.
# Slow by design - it proves networking, ingress, TLS, router and observability without paying for a GPU.
servingEngineSpec:
  enableEngine: true
  runtimeClassName: ""  # default runtime for CPU
  startupProbe:
    initialDelaySeconds: 180  # <- was 60, give it 3 min
    periodSeconds: 30
    failureThreshold: 120
    httpGet:
      path: /health
      port: 8000
  nodeSelector:
    workload-type: cpu
    node-group: cpu-pool
  containerSecurityContext:
    privileged: true
  modelSpec:
  - name: "tinyllama-cpu"
    repository: "docker.io/vllm/vllm-openai-cpu"
    tag: "${vllm_cpu_image_tag}"  # var.vllm_cpu_image_tag
    modelURL: "/data/models/tinyllama"
    replicaCount: 1
    requestCPU: 2
    requestMemory: "4Gi"
    requestGPU: 0
    limitCPU: 4
    limitMemory: "8Gi"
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
      dtype: "bfloat16"
      extraArgs:
        - "--max-model-len=2048"
    env:
      - name: VLLM_CPU_KVCACHE_SPACE
        value: "2"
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
