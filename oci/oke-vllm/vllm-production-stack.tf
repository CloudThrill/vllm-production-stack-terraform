################################################################################
# vLLM production stack (GPU or CPU, see var.inference_hardware) - Helm chart
################################################################################

# --- Namespace --------------------------------------------------------------
resource "kubernetes_namespace" "vllm" {
  for_each = var.enable_vllm ? toset(["vllm"]) : toset([])
  metadata {
    name = each.key # The name of the namespace will be "vllm"
  }
  timeouts {
    delete = "5m" # Increase from default 5m
  }

  depends_on = [module.oke_node_pools]
}



# --- Hugging-Face token (opaque secret) -------------------------------------
resource "kubernetes_secret" "hf_token" {
  for_each = var.enable_vllm ? toset(["hf_token"]) : toset([])
  metadata {
    name = "hf-token-secret"
    # This should be kubernetes_namespace.vllm["vllm"], not vllm_namespace
    namespace = kubernetes_namespace.vllm["vllm"].metadata[0].name
  }

  type = "Opaque"
  data = {
    token = var.hf_token
  }
}

######################
#  VLLM helm chart
######################

# templatefile() instead of the archived hashicorp/template provider
# (that provider has no darwin_arm64 build, so it breaks `terraform init` on Apple Silicon)
locals {
  vllm_values = var.enable_vllm ? templatefile(
    lower(var.inference_hardware) == "gpu"
    ? "${path.module}/${var.gpu_vllm_helm_config}"
    : "${path.module}/${var.cpu_vllm_helm_config}",
    {
      nginx_ip_hex       = local.nginx_ip_hex
      vllm_image_tag     = var.vllm_image_tag
      vllm_cpu_image_tag = var.vllm_cpu_image_tag
    }
  ) : ""

  # vLLM registers the model under its modelURL, so that path - not the modelSpec
  # name - is the id the API expects. Read it back out of the rendered values so the
  # banner stays correct when gpu_vllm_helm_config points at another template.
  vllm_model_id = var.enable_vllm ? try(regex("modelURL:\\s*\"?([^\"\\s]+)\"?", local.vllm_values)[0], "<model-id>") : "<model-id>"
  # Reasoning model families that emit a <think> block before the answer. Extend the pattern when adding one.
  vllm_is_reasoning_model = can(regex("(?i)qwen3|qwq|deepseek-r1", local.vllm_model_id))
  # Extra quick-start note, printed in the summary only for those models.
  vllm_thinking_note = local.vllm_is_reasoning_model ? "\nNote              : to disable thinking, add  \"chat_template_kwargs\": {\"enable_thinking\": false},  to the JSON" : ""
}

# Helm release
resource "helm_release" "vllm_stack" {
  count = var.enable_vllm ? 1 : 0

  name             = "vllm-${var.inference_hardware}"
  repository       = "https://vllm-project.github.io/production-stack"
  chart            = "vllm-stack"
  namespace        = kubernetes_namespace.vllm["vllm"].metadata[0].name
  create_namespace = false

  values  = [local.vllm_values]
  timeout = 2700 # 45 min: a cold GPU start is serial - model download, then the ~10 GB engine image pull, then weight load

  # Add cleanup settings
  cleanup_on_fail = true
  # false: with force, Helm replaces objects instead of patching them, and replacing the bound model
  # PVC is rejected ("spec is immutable"), so every in-place upgrade of the release failed.
  force_update  = false
  recreate_pods = true
  wait          = true
  wait_for_jobs = true

  depends_on = [
    kubernetes_secret.hf_token,
    helm_release.nginx_ingress,          # Ensure NGINX Ingress is ready before deploying vLLM
    kubectl_manifest.letsencrypt_issuer, # Ensure Let's Encrypt issuer is ready
    module.oke_node_pools                # Ensure CPU + GPU node pools are ready
  ]

}

#################################################################################
# Observability stack VLLM
#################################################################################
resource "kubectl_manifest" "vllm_service_monitor" {
  count     = var.enable_vllm ? 1 : 0
  yaml_body = <<YAML
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: vllm-monitor
  namespace: kube-prometheus-stack
  labels:
    release: kube-prometheus-stack
spec:
  selector:
    matchExpressions:
      - key: app.kubernetes.io/managed-by
        operator: In
        values: [Helm]
      - key: release
        operator: In
        values: [test, router]
      - key: environment
        operator: In
        values: [test, router]
  namespaceSelector:
    matchNames:
    - vllm
  endpoints:
  - port: router-sport
    path: /metrics
  - port: service-port
    path: /metrics
YAML

  depends_on = [helm_release.vllm_stack,
  helm_release.kube_prometheus_stack] # Ensure vLLM stack is ready before creating the ServiceMonitor
}

# vLLm Dashboard integration with Prometheus
resource "kubernetes_config_map" "vllm_dashboard" {
  count = var.enable_vllm ? 1 : 0
  metadata {
    name      = "vllm-dashboard"
    namespace = "kube-prometheus-stack" # kube-prometheus-stack
    labels = {
      grafana_dashboard = "1"
    }
  }

  data = {
    "vllm-dashboard.json" = file("${path.module}/config/vllm-dashboard.json")
  }
  depends_on = [helm_release.vllm_stack, helm_release.kube_prometheus_stack] # Ensure vLLM stack is ready before creating the ConfigMap
}

# 💡Destroy tips

#  Inference vLLM dashboard (per model)

locals {
  vllm_dashboard_oci_cm = {
    apiVersion = "v1"
    kind       = "ConfigMap"
    metadata = {
      name      = "vllm-model-dashboard"
      namespace = "kube-prometheus-stack"
      labels = {
        grafana_dashboard = "1"
      }
    }
    data = {
      "vllm-dashboard-oci.json" = file("${path.module}/config/vllm-dashboard-oci.json")
    }
  }
}

resource "kubectl_manifest" "vllm_dashboard_oci" {
  count     = var.enable_vllm ? 1 : 0
  yaml_body = yamlencode(local.vllm_dashboard_oci_cm)

  depends_on = [helm_release.vllm_stack, helm_release.kube_prometheus_stack]
}
