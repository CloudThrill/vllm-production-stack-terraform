###################################################################
# Cert manager for Kubernetes
###################################################################
resource "helm_release" "cert_manager" {
  count = var.enable_cert_manager ? 1 : 0

  name       = "cert-manager"
  repository = "https://charts.jetstack.io"
  chart      = "cert-manager"
  namespace  = "cert-manager"
  version    = "v1.15.5"

  create_namespace = true
  set = [
    { name = "installCRDs", value = "true" },
    { name = "ingressShim.defaultIssuerName", value = "letsencrypt-prod" },
    { name = "ingressShim.defaultIssuerKind", value = "ClusterIssuer" }
  ]

  depends_on = [module.oke_node_pools]
}

# ClusterIssuer for Let's Encrypt
resource "kubectl_manifest" "letsencrypt_issuer" {
  count = var.enable_cert_manager ? 1 : 0

  yaml_body = templatefile(
    "${path.module}/config/manifests/letsencrypt-issuer.yaml",
    {
      letsencrypt_email = var.letsencrypt_email
    }
  )

  depends_on = [helm_release.cert_manager]

  lifecycle {
    precondition {
      condition     = trimspace(var.letsencrypt_email) != ""
      error_message = "letsencrypt_email must be set to your own address when enable_cert_manager is true (set TF_VAR_letsencrypt_email, or disable cert-manager)."
    }
  }
}

##########################
# Observability Stack
##########################
resource "helm_release" "kube_prometheus_stack" {
  name             = "kube-prometheus-stack"
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  namespace        = "kube-prometheus-stack"
  version          = "75.15.0"
  create_namespace = true
  timeout          = 900

  values = [
    templatefile(
      "${path.module}/config/helm/kube-prome-stack.yaml",
      {
        nginx_ip_hex           = local.nginx_ip_hex
        grafana_admin_password = var.grafana_admin_password
      }
    )
  ]

  depends_on = [
    helm_release.cert_manager,           # cert-manager must be up first
    kubectl_manifest.letsencrypt_issuer, # ClusterIssuer must exist
    module.oke_node_pools,
    data.kubernetes_service.nginx_ingress
  ]
}
