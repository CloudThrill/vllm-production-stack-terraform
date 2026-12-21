# output "Stack_Info" {
#   value = "Built with ❤️ by @Cloudthrill"
# }

# output "kubeconfig_cmd" {
#   description = "Either use the generated ./kubeconfig file or regenerate one with the OCI CLI"
#   value       = "export KUBECONFIG=$PWD/kubeconfig   # or: oci ce cluster create-kubeconfig --cluster-id ${module.oke.oke_cluster_ocid} --region ${var.region} --profile ${var.oci_profile} --token-version 2.0.0 --kube-endpoint PUBLIC_ENDPOINT --file $HOME/.kube/config"
# }

# output "deploy_id" {
#   value = local.deploy_id
# }

# output "cluster_id" {
#   value = module.oke.oke_cluster_ocid
# }

# output "cluster_name" {
#   value = module.oke.oke_cluster_name
# }

# output "cluster_endpoint" {
#   value = module.oke.public_endpoint
# }

# output "k8s_version" {
#   value = module.oke.deployed_oke_kubernetes_version
# }

# output "vcn_id" {
#   description = "Created VCN ID"
#   value       = module.vcn.vcn_id
# }

# output "subnet_cidrs" {
#   description = "Subnet CIDRs carved out of the VCN"
#   value = {
#     k8s_api_endpoint = local.network_cidrs["ENDPOINT-REGIONAL-SUBNET-CIDR"]
#     nodes            = local.network_cidrs["NODES-REGIONAL-SUBNET-CIDR"]
#     load_balancers   = local.network_cidrs["LB-REGIONAL-SUBNET-CIDR"]
#   }
# }

# output "cpu_node_pool" {
#   value = format("%s  [%s, %s OCPU / %s GB, min %s - max %s]", module.oke_node_pools["cpu"].node_pool_name,
#   var.cpu_node_shape, var.cpu_node_ocpus, var.cpu_node_memory_gb, var.cpu_node_min, var.cpu_node_max)
# }

# output "gpu_node_pool" {
#   value = lower(var.inference_hardware) == "gpu" ? format("%s  [%s, min %s - max %s]", module.oke_node_pools["gpu"].node_pool_name,
#   var.gpu_node_shape, var.gpu_node_min, var.gpu_node_max) : "not deployed"
# }

#######################################################
#       GPU driver / device plugin status
#######################################################
# output "gpu_driver_status" {
#   description = "GPU driver installation status"
#   value = lower(var.inference_hardware) == "gpu" ? {
#     deployed = true
#     method   = "Oracle Linux GPU node image (driver + container toolkit) + OKE NvidiaGpuPlugin add-on"
#     reason   = "OKE images ship the NVIDIA driver; the add-on advertises nvidia.com/gpu (no GPU Operator)"
#     } : {
#     deployed = false
#     reason   = "inference_hardware is not set to 'gpu'"
#   }
# }

# output "inference_hardware" {
#   value = lower(var.inference_hardware)
# }

# output "cluster_autoscaler" {
#   value = var.enable_cluster_autoscaler ? "enabled (OKE add-on, instance principal via dynamic group '${local.dynamic_group_name}')" : "disabled - node pools stay at their min size"
# }

# output "node_images" {
#   description = "Node image picked for each pool"
#   value       = { for k, v in module.oke_node_pools : k => v.node_image_name }
# }

# output "ingress_lb_ip" {
#   description = "Public IP of the OCI Load Balancer in front of ingress-nginx"
#   value       = local.nginx_ip
# }

#######################################################
#       Ingress EndPoints
#######################################################
# output "grafana_url" {
#   value = "https://${data.kubernetes_ingress_v1.grafana.spec[0].rule[0].host}"
# }

# Output the complete API URL
output "vllm_api_url" {
  description = "The full HTTPS URL for the vLLM API"
  value = var.enable_vllm ? (
    local.vllm_ingress_host != "pending" && local.vllm_ingress_host != "not-deployed"
    ? "https://${local.vllm_ingress_host}/v1"
    : local.vllm_ingress_host
  ) : null
  depends_on = [helm_release.vllm_stack]
}

# ANSI colour for the quick-start commands in the summary. Terminals render it; set both to "" for plain text
# (the codes show up as raw characters if the output is redirected to a file or a CI log).
locals {
  c_cmd = "\u001b[36m" # cyan
  c_off = "\u001b[0m"
}

#######################################################
#       Deployment summary banner
#######################################################
output "vllm_stack_summary" {
  description = "Consolidated summary of the OCI OKE x vLLM stack (endpoints, node pools, quick-start commands)"
  value       = <<-EOT

    ☁️  ORACLE CLOUD (OKE) × VLLM PRODUCTION STACK 🚀
    -----------------------------------------------------------
    REGION            : ${var.region}
    CLUSTER           : ${try(module.oke.oke_cluster_name, "n/a")} (${try(module.oke.oke_cluster_ocid, "n/a")})
    K8s ENDPOINT      : ${try(module.oke.public_endpoint, "pending")}
    KUBERNETES        : ${try(module.oke.deployed_oke_kubernetes_version, "n/a")} (${try(module.oke.cluster_type, "n/a")}, CNI ${try(module.oke.cni_type, "n/a")})
    VCN / SUBNETS     : ${var.vcn_cidr} / api ${local.network_cidrs["ENDPOINT-REGIONAL-SUBNET-CIDR"]} · nodes ${local.network_cidrs["NODES-REGIONAL-SUBNET-CIDR"]} · lb ${local.network_cidrs["LB-REGIONAL-SUBNET-CIDR"]}
    NETWORK CIDR      : pod ${var.pods_cidr} · service ${var.service_cidr}
    LOADBALANCER IP   : ${try(local.nginx_ip, "provisioning...")}

    🖥️  NODEPOOL INFRASTRUCTURE
    -----------------------------------------------------------
    INFERENCE TARGET  : ${upper(lower(var.inference_hardware))}
    AUTOSCALER        : ${var.enable_cluster_autoscaler ? "ENABLED (OKE add-on, instance principal)" : "off (pools stay at min size)"}

    CPU POOL          : ${try(module.oke_node_pools["cpu"].node_pool_name, "n/a")}
    └─ Shape          : ${var.cpu_node_shape} (${var.cpu_node_ocpus} OCPU / ${var.cpu_node_memory_gb} GB)
    └─ Scaling        : ${format("[%s Min, %s Max]", var.cpu_node_min, var.cpu_node_max)}
    └─ Image          : ${try(module.oke_node_pools["cpu"].node_image_name, "pending")}

    GPU POOL          : ${lower(var.inference_hardware) == "gpu" ? try(module.oke_node_pools["gpu"].node_pool_name, "n/a") : "Disabled"}
    └─ Shape          : ${lower(var.inference_hardware) == "gpu" ? var.gpu_node_shape : "n/a"}
    └─ Scaling        : ${lower(var.inference_hardware) == "gpu" ? format("[%s Min, %s Max, AD %s]", var.gpu_node_min, var.gpu_node_max, var.gpu_node_ad == 0 ? "any" : var.gpu_node_ad) : "n/a"}
    └─ GPUs           : ${lower(var.inference_hardware) == "gpu" ? try(format("%s per node (shape %s)", regex("\\.(\\d+)$", var.gpu_node_shape)[0], var.gpu_node_shape), "n/a") : "n/a"}
    └─ Image          : ${lower(var.inference_hardware) == "gpu" ? try(module.oke_node_pools["gpu"].node_image_name, "pending") : "n/a"}
    └─ Driver         : ${lower(var.inference_hardware) == "gpu" ? "OKE GPU image (driver + toolkit) + NvidiaGpuPlugin add-on" : "not deployed"}

    🧠 VLLM SERVING
    -----------------------------------------------------------
    STATUS            : ${var.enable_vllm ? "ENABLED" : "Disabled"}
    PLATFORM CHART    : vllm-stack (vllm-project/production-stack)
    MODEL             : ${var.enable_vllm ? local.vllm_model_id : "None"}
    IMAGE             : ${lower(var.inference_hardware) == "gpu" ? "vllm/vllm-openai:${var.vllm_image_tag}" : "vllm/vllm-openai-cpu:${var.vllm_cpu_image_tag}"}
    VALUES            : ${var.enable_vllm ? "./${lower(var.inference_hardware) == "gpu" ? var.gpu_vllm_helm_config : var.cpu_vllm_helm_config}" : "None"}
    NAMESPACE         : vllm
    CERT-MANAGER      : ${var.enable_cert_manager ? "ENABLED (Let's Encrypt HTTP-01)" : "off"}

    🌐 ACCESS ENDPOINTS
    -----------------------------------------------------------
    VLLM API          : ${var.enable_vllm ? (contains(["pending", "not-deployed"], local.vllm_ingress_host) ? "Pending / internal (${local.vllm_ingress_host})" : "https://${local.vllm_ingress_host}/v1") : "Disabled"}
    GRAFANA DASHBOARD : https://${try(data.kubernetes_ingress_v1.grafana.spec[0].rule[0].host, "monitoring-initializing")}

    🛠️  QUICK START
    -----------------------------------------------------------
    1. Kubeconfig     : ${local.c_cmd}export KUBECONFIG=$PWD/kubeconfig${local.c_off}
    2. Check nodes    : ${local.c_cmd}kubectl get nodes -L workload-type -o wide${local.c_off}
    3. List models    : ${local.c_cmd}curl -sk https://${local.vllm_ingress_host}/v1/models | jq -r '.data[].id'${local.c_off}
    4. Chat test      : streaming, no -k = TLS verified (add -k if cert-manager is off)
                        ${local.c_cmd}curl -sN https://${local.vllm_ingress_host}/v1/chat/completions \
                        -H "Content-Type: application/json" -d '{
                          "model": "${local.vllm_model_id}", "max_tokens": 512,
                          "stream": true, "stream_options": {"include_usage": true},
                          "messages": [{"role": "user", "content": "What is vLLM production-stack? Answer in two sentences."}]
                        }' -w '\nHTTP %%{http_code} | TLS %%{ssl_verify_result} (0 = verified)\n' \
                        | jq -Rrj --unbuffered -n 'now as $t0 | foreach inputs as $l ({};
                          ($l | ltrimstr("data: ") | fromjson? // {}) as $c | .out = ($c.choices[0].delta.content // "")
                          | if $c.usage then .n = $c.usage.completion_tokens | .t2 = now
                            elif .t1 == null and .out != "" then .t1 = now else . end;
                          .out, if ($l | startswith("HTTP")) then
                            ("\($l) | TTFT \((.t1 - $t0) * 1000 | round) ms | \(.n) tokens | \(.n / (.t2 - .t1) * 10 | round / 10) tok/s") as $s
                            | "\n" + "-" * ($s | length) + "\n\u001b[32m" + $s + "\u001b[0m\n" else empty end)'${local.c_off}${local.vllm_thinking_note}
    5. Generate load  : 200 requests, 8 in parallel (~4 min) to light up the Grafana dashboards
                        ${local.c_cmd}seq 200 | xargs -P 8 -I{} curl -sk -o /dev/null -w "%%{http_code}\n" https://${local.vllm_ingress_host}/v1/chat/completions \
                        -H "Content-Type: application/json" -d '{"model":"${local.vllm_model_id}","max_tokens":256,
                        "messages":[{"role":"user","content":"Write a short story about GPU number {}."}]}' | sort | uniq -c${local.c_off}

    Built with ❤️ by @Cloudthrill
    EOT
}
