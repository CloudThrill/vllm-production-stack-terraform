###############################################################################
# 🔑  OCI TENANCY / AUTH
###############################################################################
variable "tenancy_ocid" {
  description = "OCID of your tenancy"
  type        = string
}

variable "compartment_ocid" {
  description = "OCID of the compartment where every resource of this stack is created"
  type        = string
}

variable "region" {
  description = "OCI region (e.g. ca-toronto-1, us-ashburn-1, eu-frankfurt-1)"
  type        = string
  default     = "ca-toronto-1"
}

variable "oci_profile" {
  description = "Profile in ~/.oci/config used by Terraform AND by `oci ce cluster generate-token`"
  type        = string
  default     = "DEFAULT"
}

variable "tags" {
  description = "Freeform tags applied to every OCI resource"
  type        = map(string)
  default = {
    project     = "vllm-production-stack"
    environment = "production"
    team        = "llmops"
    application = "ai-inference"
  }
}

###############################################################################
# 🌐  NETWORKING
###############################################################################
variable "vcn_cidr" {
  description = "CIDR block of the VCN. Subnets (API endpoint /28, nodes /22, load balancers /22) are carved out of it."
  type        = string
  default     = "10.20.0.0/16"
}

variable "pods_cidr" {
  description = "Flannel overlay CIDR for pods (must not overlap vcn_cidr)"
  type        = string
  default     = "10.244.0.0/16"
}

variable "service_cidr" {
  description = "Kubernetes services CIDR (must not overlap vcn_cidr)"
  type        = string
  default     = "10.96.0.0/16"
}

variable "api_allowed_cidr" {
  description = "Source CIDR allowed to reach the public Kubernetes API endpoint (6443). Narrow it to your IP/32 for production."
  type        = string
  default     = "0.0.0.0/0"
}

variable "ingress_lb_flex_min_mbps" {
  description = "Minimum bandwidth (Mbps) of the flexible OCI Load Balancer created for ingress-nginx"
  type        = string
  default     = "10"
}

variable "ingress_lb_flex_max_mbps" {
  description = "Maximum bandwidth (Mbps) of the flexible OCI Load Balancer created for ingress-nginx"
  type        = string
  default     = "100"
}

###############################################################################
# ☸️  OKE CLUSTER
###############################################################################
variable "cluster_name" {
  description = "Cluster name (a 4 char deployment id is appended to every resource name)"
  type        = string
  default     = "vllm-oke"
}

variable "k8s_version" {
  description = "Kubernetes version for control plane and node pools, e.g. \"v1.36.4\". \"Latest\" picks the newest version OKE offers."
  type        = string
  default     = "Latest"
}

variable "node_image_os_version" {
  description = "Oracle Linux major version of the worker node image. Leave \"\" to let the stack pick the newest image OKE publishes for the cluster's Kubernetes version (GPU pool gets the GPU build: NVIDIA driver + container toolkit preinstalled). Set e.g. \"8\" to pin."
  type        = string
  default     = ""
}

variable "ssh_public_key" {
  description = "(optional) SSH public key content pushed to worker nodes. Nodes are private, so you would also need a bastion."
  type        = string
  default     = ""
}

################################################################################
# ⚙️  NODE‑GROUP STRATEGY
################################################################################

variable "inference_hardware" {
  description = <<EOT
Choose the hardware profile for inference workloads.
• "cpu" → only the default CPU node pool
• "gpu" → CPU node pool + a GPU node pool (VM.GPU.A10.1, 1 node) + NVIDIA GPU plugin add-on
EOT
  type        = string
  default     = "cpu"
  validation {
    condition     = contains(["cpu", "gpu"], lower(var.inference_hardware))
    error_message = "Valid values are \"cpu\" or \"gpu\"."
  }
}

###############################################################################
# 🖥️  CPU NODE POOL (system workloads: ingress, cert-manager, observability, vLLM router)
###############################################################################
variable "cpu_node_shape" {
  description = <<-EOT
    Shape for the CPU node pool. Default is E5 (AMD EPYC Genoa, Zen 4) rather than
    E4 (Milan, Zen 3) because Zen 3 has no AVX-512, and the CPU vLLM image asks for
    bfloat16, which needs AVX512_BF16. E6.Flex (Turin, Zen 5) also works. On an E4
    or older shape, set dtype to "float32" in the CPU helm template instead.
  EOT
  type        = string
  default     = "VM.Standard.E5.Flex"
}

variable "cpu_node_ocpus" {
  description = "OCPUs per CPU node (flex shapes only). 1 OCPU = 2 vCPUs."
  type        = number
  default     = 4
}

variable "cpu_node_memory_gb" {
  description = "Memory in GB per CPU node (flex shapes only)"
  type        = number
  default     = 32
}

variable "cpu_node_min" {
  description = "Minimum (and initial) number of CPU nodes"
  type        = number
  default     = 1
}

variable "cpu_node_max" {
  description = "Maximum number of CPU nodes the cluster autoscaler may scale to"
  type        = number
  default     = 3
}

variable "cpu_disk_size_gb" {
  description = "Boot volume size (GB) of CPU nodes"
  type        = number
  default     = 100
}

###############################################################################
# ⚙️  GPU NODE POOL
###############################################################################
variable "gpu_node_shape" {
  description = "GPU shape. VM.GPU.A10.1 = 1x NVIDIA A10 24GB / 15 OCPU / 240GB. Check your service limits and regional capacity first."
  type        = string
  default     = "VM.GPU.A10.1"
}

variable "gpu_node_min" {
  description = "Minimum (and initial) number of GPU nodes. Keep >= 1: scale-from-zero is not validated on OKE in this stack."
  type        = number
  default     = 1
}

variable "gpu_node_max" {
  description = "Maximum number of GPU nodes the cluster autoscaler may scale to. This is your cost ceiling - keep it within your GPU service limit."
  type        = number
  default     = 2
}

variable "gpu_node_ad" {
  description = "Availability Domain NUMBER (1, 2 or 3) that has capacity for the GPU shape. 0 = spread over all ADs of the region."
  type        = number
  default     = 0
}

variable "gpu_disk_size_gb" {
  description = "Boot volume of GPU nodes. Needs room for the vLLM image (~10GB+) and container layers."
  type        = number
  default     = 200
}

###############################################################################
# 📈  CLUSTER AUTOSCALER (OKE add-on) + IAM
###############################################################################
variable "enable_cluster_autoscaler" {
  description = "Deploy the OKE Cluster Autoscaler add-on for both node pools (min/max above). false = pools stay at their min size."
  type        = bool
  default     = true
}

variable "create_iam_policies" {
  description = "Create the dynamic group (worker nodes) + compartment policies the autoscaler needs. Requires rights to manage dynamic-groups and policies in the tenancy. Set false if an admin created them for you and pass existing_dynamic_group_name."
  type        = bool
  default     = true
}

variable "existing_dynamic_group_name" {
  description = "Only when create_iam_policies = false: name of a pre-created dynamic group that matches the worker nodes and already has the autoscaler policies."
  type        = string
  default     = ""
}

variable "autoscaler_max_node_provision_time" {
  description = "How long the autoscaler waits for a new node before giving up. GPU nodes are slow to provision."
  type        = string
  default     = "25m"
}

variable "autoscaler_scale_down_unneeded_time" {
  description = "How long a node must be unneeded before the autoscaler removes it"
  type        = string
  default     = "10m"
}

###############################################################################
# 🔐  CORE ADDONS + OBSERVABILITY
###############################################################################
variable "enable_cert_manager" {
  description = "Deploy cert-manager and the Let's Encrypt ClusterIssuer that certifies the vLLM and Grafana ingress hosts"
  type        = bool
  default     = true
}

variable "letsencrypt_email" {
  description = <<-EOT
    Your own email for the Let's Encrypt account (expiry notices go here).
    Required when enable_cert_manager is true - there is deliberately no default,
    so nobody registers certificates under someone else's address.
    Let's Encrypt rejects example.com addresses.
  EOT
  type        = string
  default     = ""
}

variable "grafana_admin_password" {
  description = "Admin password for Grafana in the kube-prometheus-stack release. Change it."
  type        = string
  sensitive   = true
  default     = "admin1234" # CHANGE ME
}

###############################################################################
# 🧠  VLLM STACK SETTINGS
###############################################################################
variable "enable_vllm" {
  description = "Deploy vLLM production stack via Helm"
  type        = bool
  default     = false
}

variable "hf_token" {
  description = "Hugging Face token for model download"
  type        = string
  sensitive   = true
  default     = ""
}

variable "vllm_image_tag" {
  description = "Tag of the vllm/vllm-openai image used by the GPU values templates."
  type        = string
  default     = "v0.31.0"
}

variable "vllm_cpu_image_tag" {
  description = "Tag of the vllm/vllm-openai-cpu image used when inference_hardware = \"cpu\""
  type        = string
  default     = "v0.31.0"
}

variable "cpu_vllm_helm_config" {
  description = "Path to CPU vLLM Helm values template (inference_hardware = \"cpu\")"
  type        = string
  default     = "config/llm-stack/helm/cpu/cpu-tinyllama-light-ingress-oke.tpl"
}

variable "gpu_vllm_helm_config" {
  description = "Path to GPU vLLM Helm values template (inference_hardware = \"gpu\")"
  type        = string
  default     = "config/llm-stack/helm/gpu/gpu-tinyllama-light-ingress-oke.tpl"
}
