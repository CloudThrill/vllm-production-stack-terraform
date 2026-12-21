# Qwen/Qwen3-8B (8.2B params, Apache-2.0, not gated) sized for ONE 24GB GPU (VM.GPU.A10.1).
# bf16 weights are 16.38 GB (15.3 GiB). On a 48GB+ GPU raise --max-model-len toward the
# model's native 40960-token context. Numbers below are arithmetic, not measured results.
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
  - name: "qwen3-8b"
    repository: "docker.io/vllm/vllm-openai"
    tag: "${vllm_image_tag}"  # var.vllm_image_tag
    modelURL: "/data/models/qwen3-8b"
    replicaCount: 1
    requestCPU: 4
    requestMemory: "16Gi"
    requestGPU: 1
    limitCPU: 8
    limitMemory: "32Gi"   # the 16.38 GB of bf16 weights pass through RAM while loading
    # Sized for throughput, not capacity: an oci-bv Balanced volume gets 480 KB/s per GB,
    # so 50Gi is capped near 24 MB/s (measured: 16.4 GB model in 11m36s) and 200Gi near 96 MB/s.
    pvcStorage: "200Gi"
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
      dtype:  "bfloat16"  # native dtype of Qwen3, supported by A10 (Ampere)
      extraArgs:
        # A10: ~22.5 GiB usable, 0.90 -> ~20.2 GiB. Weights take 15.3 GiB, leaving ~3 GiB for KV.
        # KV is 144 KiB/token, so 8192 tokens = 1.13 GiB per sequence -> several concurrent requests fit.
        # Add --enforce-eager to reclaim the ~1-2 GiB held by CUDA graph capture if you want more.
        - "--gpu-memory-utilization=0.90"
        - "--max-model-len=8192"           # native context is 40960; capped to fit the KV cache on 24GB
        # - "--reasoning-parser=qwen3"     # optional: split Qwen3 thinking into reasoning_content (check `vllm serve --help` for your tag)
    # Compile caches on the PVC so a pod restart does not redo the JIT work.
    # vLLM V1 runs torch.compile on the model graph at every cold start; Triton and
    # Inductor cache the generated kernels, CUDA_CACHE_PATH holds the driver's
    # PTX->SASS output. The cache key includes GPU arch, vLLM version, model config
    # and engine flags, so changing --max-model-len or the image tag recompiles.
    # Note: --enforce-eager skips torch.compile and CUDA graphs, which makes most of
    # this moot - do not expect both benefits at once.
    env:
      - name: VLLM_CACHE_ROOT
        value: "/data/cache/vllm"
      - name: TORCHINDUCTOR_CACHE_DIR
        value: "/data/cache/inductor"
      - name: TRITON_CACHE_DIR
        value: "/data/cache/triton"
      - name: CUDA_CACHE_PATH
        value: "/data/cache/nv"
      - name: HF_HOME
        value: "/data/cache/hf"
    initContainer:
      name: downloader
      image: docker.io/library/python:3.11-slim
      command: ["/bin/sh","-c"]
      args:
        - |
          pip install --no-cache-dir --timeout=300 "huggingface_hub" &&
          hf download Qwen/Qwen3-8B \
            --local-dir /data/models/qwen3-8b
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
