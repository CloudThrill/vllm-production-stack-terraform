################################################################################
#  Author: Kosseila HD (@CloudThrill)  --  re-tooled for Oracle Cloud (OKE)
#  License: MIT
#  Date: Autumn 2026
#  Description: IaC for vLLM production stack on OCI Kubernetes Engine (OKE) -
#               public API endpoint, autoscaled private CPU + GPU node pools, NGINX ingress
#               with Let's Encrypt, optional observability.
#  Part of the CloudThrill Kubernetes contribution to lm-cache vLLM-production-stack.
#  https://cloudthrill.ai
#
#  The OCI layer (./modules) is vendored from my terraform-oci-oke-quickstart fork
#  so this stack has ZERO dependency on external module repositories.
################################################################################

###############################################################################
# 0.  Naming & tags
###############################################################################
resource "random_string" "deploy_id" {
  length  = 4
  special = false
  upper   = false
}

locals {
  deploy_id        = random_string.deploy_id.result
  app_name         = var.cluster_name
  app_name_for_dns = substr(lower(replace(local.app_name, "/\\W|_|\\s/", "")), 0, 6)

  # Tag structure expected by the vendored modules
  oci_tag_values = {
    freeformTags = merge(var.tags, {
      DeploymentID   = local.deploy_id
      AppName        = local.app_name
      Stack          = "vllm-production-stack-terraform"
      OKEclusterName = "${local.app_name} (${local.deploy_id})"
    })
    definedTags = {}
  }
}

###############################################################################
# 1.  OKE cluster (enhanced, public API endpoint, Flannel)
###############################################################################
module "oke" {
  source = "./modules/oke"

  compartment_ocid = var.compartment_ocid
  cluster_type     = "ENHANCED_CLUSTER" # required for cluster add-ons (NVIDIA GPU plugin)
  k8s_version      = var.k8s_version
  cni_type         = "FLANNEL_OVERLAY"

  vcn_id                 = module.vcn.vcn_id
  network_cidrs          = local.network_cidrs
  k8s_endpoint_subnet_id = module.subnets["oke_k8s_endpoint_subnet"].subnet_id
  lb_subnet_id           = module.subnets["oke_lb_subnet"].subnet_id

  cluster_tags        = local.oci_tag_values
  load_balancers_tags = local.oci_tag_values
  block_volumes_tags  = local.oci_tag_values
}

###############################################################################
# 2.  NVIDIA GPU device plugin (OKE cluster add-on)
#     Oracle Linux GPU images already ship the NVIDIA driver + container toolkit,
#     so there is NO GPU Operator in this stack: the add-on only advertises
#     nvidia.com/gpu to the scheduler. It is enabled before the GPU pool exists.
###############################################################################
resource "oci_containerengine_addon" "nvidia_gpu_plugin" {
  count = lower(var.inference_hardware) == "gpu" ? 1 : 0

  addon_name                       = "NvidiaGpuPlugin"
  cluster_id                       = module.oke.oke_cluster_ocid
  remove_addon_resources_on_delete = true
  override_existing                = true # adopt it if OKE already enabled it on the cluster
}

###############################################################################
# 3.  Node pools (CPU for system workloads, GPU for inference)
###############################################################################
locals {
  # --- 1️⃣  CPU pool (always present) ---
  base_cpu_pool = {
    cpu = {
      name        = "${var.cluster_name}-cpu"
      shape       = var.cpu_node_shape
      ocpus       = var.cpu_node_ocpus
      memory_gb   = var.cpu_node_memory_gb
      min         = var.cpu_node_min
      max         = var.cpu_node_max
      boot_volume = var.cpu_disk_size_gb
      specific_ad = 0
      labels      = [{ key = "workload-type", value = "cpu" }, { key = "node-group", value = "cpu-pool" }]
    }
  }

  # --- 2️⃣  GPU pool (only when inference_hardware = "gpu") ---
  gpu_pool = {
    gpu = {
      name        = "${var.cluster_name}-gpu"
      shape       = var.gpu_node_shape
      ocpus       = 0 # ignored: GPU shapes are fixed shapes
      memory_gb   = 0 # ignored: GPU shapes are fixed shapes
      min         = var.gpu_node_min
      max         = var.gpu_node_max
      boot_volume = var.gpu_disk_size_gb
      specific_ad = var.gpu_node_ad
      # Labels match the nodeSelector of the vLLM helm values templates.
      # No taint is set here: OKE is expected to taint GPU nodes itself (nvidia.com/gpu:NoSchedule)
      # and the vLLM values tolerate it either way. Verify with: kubectl describe node <gpu-node> | grep -i taint
      labels = [{ key = "workload-type", value = "gpu" }, { key = "node-group", value = "gpu-pool" }]
    }
  }

  # --- 3️⃣  Final map: merge pools based on inference hardware ---
  all_node_pools = merge(
    local.base_cpu_pool,
    lower(var.inference_hardware) == "gpu" ? local.gpu_pool : {}
  )
}

module "oke_node_pools" {
  for_each = local.all_node_pools
  source   = "./modules/oke-node-pool"

  tenancy_ocid                 = var.tenancy_ocid
  oke_cluster_ocid             = module.oke.oke_cluster_ocid
  oke_cluster_compartment_ocid = var.compartment_ocid

  node_pool_name                            = each.value.name
  node_k8s_version                          = module.oke.deployed_oke_kubernetes_version # always the control plane version
  node_pool_shape                           = each.value.shape
  node_pool_shape_specific_ad               = each.value.specific_ad
  node_pool_node_shape_config_ocpus         = each.value.ocpus
  node_pool_node_shape_config_memory_in_gbs = each.value.memory_gb
  node_pool_min_nodes                       = each.value.min
  node_pool_max_nodes                       = each.value.max
  node_pool_autoscaler_enabled              = var.enable_cluster_autoscaler
  node_pool_boot_volume_size_in_gbs         = each.value.boot_volume
  image_operating_system                    = "Oracle Linux"
  image_operating_system_version            = var.node_image_os_version == "" ? null : var.node_image_os_version
  extra_initial_node_labels                 = each.value.labels
  public_ssh_key                            = var.ssh_public_key
  cni_type                                  = "FLANNEL_OVERLAY"

  nodes_subnet_id = module.subnets["oke_nodes_subnet"].subnet_id

  node_pools_tags   = local.oci_tag_values
  worker_nodes_tags = local.oci_tag_values

  depends_on = [oci_containerengine_addon.nvidia_gpu_plugin]
}

###############################################################################
# 4.  Cluster Autoscaler (OKE add-on) - min/max per node pool
#     Replaces the quickstart's hand-rolled autoscaler deployment, whose image
#     map had to be updated for every Kubernetes release. Oracle now ships and
#     upgrades the autoscaler as a managed add-on.
#     Auth = instance principal: worker nodes are matched by the dynamic group
#     in iam.tf, which carries the policies.
###############################################################################
resource "oci_containerengine_addon" "cluster_autoscaler" {
  count = var.enable_cluster_autoscaler ? 1 : 0

  addon_name                       = "ClusterAutoscaler"
  cluster_id                       = module.oke.oke_cluster_ocid
  remove_addon_resources_on_delete = true
  override_existing                = true

  configurations {
    key   = "nodes" # <min>:<max>:<node-pool-ocid>, ...
    value = join(", ", [for k, v in local.all_node_pools : "${v.min}:${v.max}:${module.oke_node_pools[k].node_pool_id}"])
  }
  configurations {
    key   = "authType"
    value = "instance"
  }
  configurations {
    key   = "numOfReplicas"
    value = "1"
  }
  configurations {
    key   = "maxNodeProvisionTime"
    value = var.autoscaler_max_node_provision_time
  }
  configurations {
    key   = "scaleDownUnneededTime"
    value = var.autoscaler_scale_down_unneeded_time
  }

  depends_on = [module.cluster_dynamic_group, module.cluster_compartment_policies]
}

###############################################################################
# 5.  Kubeconfig file for local usage
###############################################################################
resource "local_file" "kubeconfig" {
  content = templatefile("${path.module}/config/kubeconfig.tpl", {
    cluster_name     = var.cluster_name
    cluster_endpoint = module.oke.public_endpoint
    cluster_ca       = module.oke.cluster_ca_certificate
    cluster_id       = module.oke.oke_cluster_ocid
    region           = var.region
    profile          = var.oci_profile
  })
  filename             = "${path.module}/kubeconfig"
  file_permission      = "0600"
  directory_permission = "0755"
}

###############################################################################
# source ./.env-vars
# terraform init
# terraform apply
# export KUBECONFIG=$PWD/kubeconfig
# kubectl get nodes
###############################################################################
