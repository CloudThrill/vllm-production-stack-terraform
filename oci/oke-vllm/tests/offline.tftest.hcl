# Offline smoke test: applies the whole stack against MOCKED providers.
# No OCI credentials, no cluster and no cost - it only proves that the wiring
# (modules, for_each keys, CIDR math, templates) evaluates end to end.
#
#   terraform init && terraform test

mock_provider "oci" {
  override_resource {
    target = module.oke.oci_containerengine_cluster.oke_cluster
    values = {
      id        = "ocid1.cluster.oc1.ca-toronto-1.mock"
      endpoints = [{ public_endpoint = "203.0.113.10:6443" }]
    }
  }
  override_data {
    target = module.oke.data.oci_containerengine_cluster_option.oke
    values = { kubernetes_versions = ["v1.35.2", "v1.36.4", "v1.37.1"] }
  }
  override_data {
    target = module.oke.data.oci_containerengine_cluster_kube_config.oke
    values = {
      content = "clusters:\n- cluster:\n    certificate-authority-data: Y2EtY2VydA==\n    server: https://203.0.113.10:6443\n"
    }
  }
  override_data {
    target = module.oke_node_pools["cpu"].data.oci_containerengine_node_pool_option.node_pool
    values = {
      kubernetes_versions = ["v1.35.2", "v1.36.4", "v1.37.1"]
      sources = [
        { source_name = "Oracle-Linux-8.10-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol8-cpu", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-8.10-Gen2-GPU-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol8-gpu", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-8.10-aarch64-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol8-arm", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-9.6-2026.08.31-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol9-cpu-old", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-9.6-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol9-cpu", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-9.6-Gen2-GPU-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol9-gpu", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-9.6-Gen2-GPU-2026.09.30-0-OKE-1.36.4-1188", image_id = "ocid1.image.oc1..ol9-gpu-136", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-10.0-2026.09.30-0-OKE-1.36.4-1188", image_id = "ocid1.image.oc1..ol10-cpu-136", source_type = "IMAGE" }
      ]
    }
  }
  override_data {
    target = module.oke_node_pools["gpu"].data.oci_containerengine_node_pool_option.node_pool
    values = {
      kubernetes_versions = ["v1.35.2", "v1.36.4", "v1.37.1"]
      sources = [
        { source_name = "Oracle-Linux-8.10-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol8-cpu", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-8.10-Gen2-GPU-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol8-gpu", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-8.10-aarch64-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol8-arm", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-9.6-2026.08.31-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol9-cpu-old", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-9.6-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol9-cpu", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-9.6-Gen2-GPU-2026.09.30-0-OKE-1.37.1-1201", image_id = "ocid1.image.oc1..ol9-gpu", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-9.6-Gen2-GPU-2026.09.30-0-OKE-1.36.4-1188", image_id = "ocid1.image.oc1..ol9-gpu-136", source_type = "IMAGE" },
        { source_name = "Oracle-Linux-10.0-2026.09.30-0-OKE-1.36.4-1188", image_id = "ocid1.image.oc1..ol10-cpu-136", source_type = "IMAGE" }
      ]
    }
  }
  override_data {
    target = module.oke_node_pools["cpu"].data.oci_core_images.node_pool_images
    values = { images = [{ id = "ocid1.image.oc1..cpu" }] }
  }
  override_data {
    target = module.oke_node_pools["gpu"].data.oci_core_images.node_pool_images
    values = { images = [{ id = "ocid1.image.oc1..gpu" }] }
  }
  override_data {
    target = module.oke_node_pools["cpu"].data.oci_identity_availability_domains.ADs
    values = { availability_domains = [{ name = "xxxx:CA-TORONTO-1-AD-1" }] }
  }
  override_data {
    target = module.oke_node_pools["gpu"].data.oci_identity_availability_domains.ADs
    values = { availability_domains = [{ name = "xxxx:CA-TORONTO-1-AD-1" }] }
  }
  override_data {
    target = module.gateways.data.oci_core_services.all_services
    values = { services = [{ id = "ocid1.service.oc1..all", cidr_block = "all-yyz-services-in-oracle-services-network" }] }
  }
  override_data {
    target = data.oci_identity_regions.home_region
    values = { regions = [{ key = "YYZ", name = "ca-toronto-1" }] }
  }
  override_data {
    target = data.oci_core_services.all_services_network
    values = { services = [{ id = "ocid1.service.oc1..all", cidr_block = "all-yyz-services-in-oracle-services-network" }] }
  }
}

mock_provider "oci" {
  alias = "home_region"
}

mock_provider "kubernetes" {
  override_data {
    target = data.kubernetes_service.nginx_ingress
    values = { status = [{ load_balancer = [{ ingress = [{ ip = "203.0.113.20" }] }] }] }
  }
  override_data {
    target = data.kubernetes_ingress_v1.grafana
    values = { spec = [{ rule = [{ host = "grafana.cb007114.nip.io" }] }] }
  }
}

# the vLLM ingress lookup returns a dynamic object list, so it is replaced as a whole
override_data {
  target = data.kubernetes_resources.vllm_ingresses[0]
  values = { objects = [] }
}

mock_provider "helm" {}
mock_provider "kubectl" {}

# MUST be mocked. Without this, `terraform test` really writes ./kubeconfig with mock
# data on apply and really deletes it at teardown - silently destroying the kubeconfig
# of a live cluster in this directory. Same for any other provider with a side effect
# outside the mocked cloud APIs.
mock_provider "local" {}
mock_provider "cloudinit" {}
mock_provider "random" {}

variables {
  inference_hardware = "gpu"
  tenancy_ocid       = "ocid1.tenancy.oc1..mock"
  compartment_ocid   = "ocid1.compartment.oc1..mock"
  region             = "ca-toronto-1"
  enable_vllm        = true
  hf_token           = "hf_mock"
  # letsencrypt_email has no default on purpose, so the suite supplies its own.
  letsencrypt_email = "test@example.invalid"
}

run "mock_apply_full_stack" {
  command = apply

  assert {
    condition     = length(module.subnets) == 3
    error_message = "Expected exactly 3 subnets (API endpoint, nodes, load balancers)."
  }
  assert {
    condition     = local.network_cidrs["NODES-REGIONAL-SUBNET-CIDR"] == "10.20.12.0/22" && local.network_cidrs["LB-REGIONAL-SUBNET-CIDR"] == "10.20.16.0/22" && local.network_cidrs["ENDPOINT-REGIONAL-SUBNET-CIDR"] == "10.20.0.0/28"
    error_message = "Subnet CIDR layout changed."
  }
  assert {
    condition     = module.oke.deployed_oke_kubernetes_version == "v1.37.1"
    error_message = "\"Latest\" should resolve to the newest version OKE offers."
  }
  assert {
    condition     = module.oke_node_pools["cpu"].node_image_name == "Oracle-Linux-9.6-2026.09.30-0-OKE-1.37.1-1201" && module.oke_node_pools["gpu"].node_image_name == "Oracle-Linux-9.6-Gen2-GPU-2026.09.30-0-OKE-1.37.1-1201"
    error_message = "Node image auto-selection should pick the newest OKE image for the k8s version: non-GPU for the CPU pool, GPU build for the GPU pool."
  }
  assert {
    condition     = length(regexall("^1:3:.+, 1:2:.+$", one([for c in oci_containerengine_addon.cluster_autoscaler[0].configurations : c.value if c.key == "nodes"]))) == 1
    error_message = "Autoscaler 'nodes' argument should be '<min>:<max>:<cpu pool ocid>, <min>:<max>:<gpu pool ocid>'."
  }
  assert {
    condition     = length(module.cluster_compartment_policies[0].compartment_policy_id) > 0 && strcontains(output.vllm_stack_summary, "AUTOSCALER        : ENABLED")
    error_message = "Autoscaler IAM (dynamic group + compartment policies) should be created by default."
  }
  assert {
    condition     = local.nginx_ip == "203.0.113.20"
    error_message = "Ingress LB IP not read from the ingress-nginx service."
  }
  assert {
    condition     = strcontains(local.vllm_values, "vllm-api.cb007114.nip.io") && strcontains(local.vllm_values, "storageClass: \"oci-bv\"")
    error_message = "vLLM values template did not render the nip.io host / oci-bv storage class."
  }
}

run "qwen3_8b_template_renders" {
  command = apply

  variables {
    gpu_vllm_helm_config = "config/llm-stack/helm/gpu/gpu-qwen3-8b-ingress-oke.tpl"
  }

  assert {
    condition     = can(yamldecode(local.vllm_values)) && yamldecode(local.vllm_values).servingEngineSpec.modelSpec[0].name == "qwen3-8b"
    error_message = "Qwen3-8B values template must render to valid YAML."
  }
  assert {
    condition     = yamldecode(local.vllm_values).servingEngineSpec.modelSpec[0].tag == "v0.31.0-cu129"
    error_message = "vLLM image tag should come from var.vllm_image_tag."
  }
  assert {
    condition     = contains(yamldecode(local.vllm_values).servingEngineSpec.modelSpec[0].vllmConfig.extraArgs, "--max-model-len=8192")
    error_message = "Qwen3-8B template should cap the context for a 24GB GPU."
  }
}

run "cpu_only_profile" {
  command = apply

  variables {
    inference_hardware = "cpu"
  }

  assert {
    condition     = keys(module.oke_node_pools) == ["cpu"] && length(oci_containerengine_addon.nvidia_gpu_plugin) == 0
    error_message = "inference_hardware = cpu must not create the GPU node pool or the NVIDIA plugin add-on."
  }
  assert {
    condition     = length(regexall("^1:3:[^,]+$", one([for c in oci_containerengine_addon.cluster_autoscaler[0].configurations : c.value if c.key == "nodes"]))) == 1
    error_message = "In cpu mode the autoscaler should manage the CPU pool only."
  }
  assert {
    condition     = yamldecode(local.vllm_values).servingEngineSpec.modelSpec[0].repository == "docker.io/vllm/vllm-openai-cpu" && yamldecode(local.vllm_values).servingEngineSpec.modelSpec[0].requestGPU == 0
    error_message = "cpu mode should render the CPU values template (CPU image, no GPU request)."
  }
}
