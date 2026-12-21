# 🧑🏼‍🚀 vLLM Production Stack on Oracle Cloud OKE with terraform
<!-- canvas.md -->
```mermaid
%%{init: {'theme':'base', 'themeVariables':{ 'primaryColor':'#00ff00', 'primaryTextColor':'#0f0f0f', 'primaryBorderColor':'#00ff00','lineColor':'#007700', 'secondaryColor':'#007700', 'tertiaryColor':'#fff'}}}%%

flowchart TD
    subgraph "Terraform Provision"
        A[terraform plan] --> B[terraform apply]
    end

    subgraph "OCI Infrastructure"
        C[VCN + 3 Subnets<br>IGW / NAT / Service GW] --> D[OKE Enhanced Cluster<br>public API endpoint<br>Flannel overlay]
        D --> E[GPU Node Pool<br>VM.GPU.A10.1<br>Oracle Linux GPU image<br>drivers pre-baked]
        D --> F[CPU Node Pool<br>VM.Standard.E5.Flex]
        G[IAM Dynamic Group<br>+ Compartment Policies] --> H[Cluster Autoscaler<br>OKE add-on]
        I[NvidiaGpuPlugin<br>OKE add-on] --> E
    end

    subgraph "Helm Releases"
        J[NGINX Ingress Controller<br>flexible OCI LB] -->|public IP| K[Let's Encrypt ACME<br>HTTP-01 solver]
        L[kube-prometheus-stack<br>Grafana + Prometheus] --> M[GPU & vLLM dashboards]
        N[cert-manager] --> K
    end

    subgraph "vLLM Production Stack"
        O[vLLM Helm Chart] --> P[TinyLlama-1.1B / Qwen3-8B Pod]
        P -->|OpenAI-compatible API| Q[https://vllm-api.ip.nip.io]
        R[ServiceMonitor<br>prometheus metrics] --> L
    end

    subgraph "Outputs Terraform"
        K --> S[ingress_lb_ip<br>nip.io subdomain]
        L --> T[grafana_url]
        P --> U[vllm_api_url]
    end

    %% flow
    B --> C
    B --> E
    B --> F
    B --> G
    B --> J
    B --> L
    B --> N
    B --> O

    classDef terraform fill:#00ff00,stroke:#007700,color:#000
    classDef helm fill:#00ccff,stroke:#005577,color:#fff
    classDef user fill:#ff9900,stroke:#cc7700,color:#000
    classDef output fill:#ffcc00,stroke:#cc9900,color:#000

    class A,B terraform
    class J,L,N,O helm
    class Q,R user
    class S,T,U output
```

✍🏼 This guide shows how to deploy the **vLLM Production Stack** on **Oracle Cloud Infrastructure Kubernetes Engine (OKE)** with GPU support, leveraging Terraform.

| Project Item           | Description                                                                                                                       |
| ---------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| **Author**             | [@cloudthrill](https://cloudthrill.ai)                                                                                            |
| **Stack**              | Terraform ◦ helm ◦ Oracle Cloud (OCI) ◦ Kubernetes Engine (OKE) ◦ Observability ◦ LetsEncrypt ◦ vLLM                              |
| **Module**             | Opinionated **GPU-first** blueprint, built on my own [terraform-oci-oke-quickstart fork](https://cloudthrill.ai/my-terraform-oci-oke-quickstart-fork) |
| **CNI**                | **Flannel overlay**                                                                                                               |
| **Inference hardware** | **GPU** – `VM.GPU.A10.1` by default, Oracle Linux GPU image with **pre-baked NVIDIA drivers**; **auto-scaling** CPU + GPU pools   |

<details><summary><b>📦 Self-contained on purpose — vendored modules, no external sources 👇🏼</b></summary>
<br>

Oracle archived `oracle-quickstart/terraform-oci-oke-quickstart`, so every OCI module this stack needs is vendored
under [`./modules`](./modules). Nothing is pulled from an external module repository at `terraform init`, only the
providers. [`modules/UPSTREAM.md`](./modules/UPSTREAM.md) records where each module came from, what is still stock,
and what was changed locally.

</details>

<!-- markdownlint-disable MD051 MD036 MD056 -->
## 📋 Table of Contents

1. [Project Structure](#-project-structure)
2. [Prerequisites](#-prerequisites)
3. [What Terraform Deploys](#%EF%B8%8F-what-terraform-deploys)
4. [Hardware Options](#-hardware-options)
5. [Configuration knobs](#%EF%B8%8Fconfiguration-knobs)
6. [Quick start](#-quick-start)
7. [Deployment Steps](#-deployment-steps)
8. [Quick Test](#-quick-test)
9. [Observability](#-observability)
10. [Troubleshooting](#-troubleshooting)
11. [Destroy](#-destroy)
12. [Additional Resources](#-additional-resources)

---

## 📂 Project Structure

```bash
oci/oke-vllm/
├── main.tf                     # tags, OKE cluster, NVIDIA GPU plugin add-on, node pools, autoscaler add-on, kubeconfig
├── iam.tf                      # dynamic group + compartment policies for the worker nodes (autoscaler)
├── network.tf                  # VCN, gateways, route tables, security lists, subnets, ingress-nginx
├── cluster-tools.tf            # cert-manager, Let's Encrypt issuer, kube-prometheus-stack
├── vllm-production-stack.tf    # namespace, HF secret, vllm-stack helm release, ServiceMonitor, dashboard
├── datasources.tf              # ingress lookups + OCI services data source
├── provider.tf                 # oci, kubernetes, helm (v3), kubectl
├── variables.tf / output.tf    # all input variables / HTTPS endpoints, stack details
├── env-vars.template           # Quick environment variable setup
├── terraform.tfvars.template   # Terraform variables template
├── config/
│   ├── helm/kube-prome-stack.yaml                               # Prometheus + Grafana values
│   ├── manifests/letsencrypt-issuer.yaml                        # Let's Encrypt ClusterIssuer
│   ├── llm-stack/helm/cpu/cpu-tinyllama-light-ingress-oke.tpl   # inference_hardware = cpu
│   ├── llm-stack/helm/gpu/gpu-tinyllama-light-ingress-oke.tpl   # default, smoke test
│   ├── llm-stack/helm/gpu/gpu-qwen3-8b-ingress-oke.tpl          # Qwen3-8B sized for one A10 (24GB), 8k context
│   ├── kubeconfig.tpl                                           # Local kubeconfig template
│   ├── vllm-dashboard.json                                      # Pre-built vLLM Grafana dashboard
│   └── vllm-dashboard-oci.json                                  # Per-model vLLM Inference Observability dashboard
├── docs/images/                # Grafana screenshots used in this README
├── modules/                    # vendored from my OKE quickstart fork (see modules/UPSTREAM.md)
│   ├── UPSTREAM.md             # provenance: source, local changes, how to re-check on a provider bump
│   ├── oci-networking/{vcn,gateway,route_table,security_list,subnet}
│   ├── oci-policies/           # dynamic group + policy (home region)
│   ├── oke/                    # trimmed: public API endpoint only
│   └── oke-node-pool/          # + automatic OKE node image selection
├── scripts/
│   └── check-gpu-capacity.sh   # survey GPU shape availability per AD (works with quota at 0)
├── tests/offline.tftest.hcl    # mocked-provider smoke test (no credentials, no cost)
└── README.md                   # ← you are here
```

---

## ✅ Prerequisites

| Tool                    | Version tested | Notes                                                   |
| ----------------------- | -------------- | ------------------------------------------------------- |
| **Terraform**           | ≥ 1.5          | validated on 1.17.0 (`terraform test` needs ≥ 1.7)      |
| **OCI CLI**             | any recent     | configured `~/.oci/config` profile; used by Terraform and by `kubectl` for tokens |
| **kubectl**             | ≥ 1.30         | ±1 of control-plane                                     |
| **helm**                | ≥ 3.14         | used by `helm_release`                                  |
| **oci** provider        | 9.15.0         | Oracle Cloud resources                                  |
| **kubernetes** provider | 2.38.0         | core K8s resources                                      |
| **helm** provider       | 3.3.0          | v3 syntax (`kubernetes = {...}`)                        |
| **kubectl** provider    | 1.19.0         | raw manifests                                           |

<details>
 <summary><b>Follow steps to Install the OCI CLI (Linux/macOS) below 👇🏼</b></summary>

 ```bash
# Install the CLI
bash -c "$(curl -L https://raw.githubusercontent.com/oracle/oci-cli/master/scripts/install/install.sh)"

# Configure a profile (creates ~/.oci/config)
oci setup config

# Verify
oci iam region list --profile DEFAULT --output table
```

</details>

**Before you apply, check the things Terraform cannot fix:**

| Check | What to verify |
| :--- | :--- |
| **GPU service limit** | Console → Governance → Limits, Quotas and Usage, for your shape in the target region and AD. **GPU limits start at 0 on a standard tenancy** — the increase must be approved before a GPU node pool will launch. |
| **IAM** | Manage `cluster-family`, `virtual-network-family`, `instance-family`, `load-balancers`, `volume-family` in the compartment, **plus** `dynamic-groups` and `policies` in the tenancy for the autoscaler. Without them: set `create_iam_policies=false` and pass `existing_dynamic_group_name`, or set `enable_cluster_autoscaler=false`. A brand-new tenancy may also need `Allow service OKE to manage all-resources in tenancy`. |
| **Region / AD** | Pick a region where the GPU shape has capacity; set `gpu_node_ad` if only one AD carries it. |

---

## 🏗️ What Terraform Deploys

### 1.📶 Networking

| Feature | Configuration |
| :--- | :--- |
| **VCN** | `10.20.0.0/16` with internet, NAT and service gateways. |
| **Subnets** | Three regional: API endpoint `/28` (public), worker nodes `/22` (**private**, egress via NAT), load balancers `/22` (public). |
| **Security lists** | Per subnet, including Let's Encrypt HTTP-01 (port 80) and kube-proxy health checks (10256). |
| **CNI** | Flannel overlay — pods on `10.244.0.0/16`, services on `10.96.0.0/16`. |
| **Ingress** | NGINX Ingress Controller exposed via a **flexible OCI Load Balancer**. |
| **SSL Certification** | Let's Encrypt ClusterIssuer certifies the vLLM and Grafana ingress endpoints. |

### 2. ☸️ OKE Cluster

- **Enhanced cluster** (required for cluster add-ons), public API endpoint restricted by `api_allowed_cidr`
- Two managed node pools: **CPU** (`VM.Standard.E5.Flex`, 4 OCPU / 32 GB, 1→3 nodes) and **GPU** (`VM.GPU.A10.1`, 200 GB boot volume, 1→2 nodes)
- Node image is **auto-selected**: newest image OKE publishes for the cluster's Kubernetes version, GPU build for GPU shapes

### 3. 📦 Add-ons

OKE ships managed cluster add-ons, so this stack does **not** deploy a GPU Operator — the Oracle Linux GPU image already carries the NVIDIA driver and container toolkit.

| Category          | Add-on                                                            |
| ----------------- | ----------------------------------------------------------------- |
| **CNI**           | **Flannel overlay**                                               |
| **Storage**       | **`oci-bv`** block volume CSI (minimum volume size 50 GB)         |
| **Ingress/LB**    | **NGINX Ingress Controller** (flexible OCI Load Balancer)         |
| **Autoscaling**   | **OKE Cluster Autoscaler add-on**, instance-principal auth        |
| **Observability** | kube-prometheus-stack                                             |
| **Security**      | cert-manager (Let's Encrypt HTTP-01)                              |
| **GPU**           | **Pre-baked NVIDIA drivers** + OKE `NvidiaGpuPlugin` add-on (no GPU operator) |

### 4. 🧠 vLLM Production Stack (CPU/GPU)

| Feature | Implementation |
| :--- | :--- |
| **Model Serving** | (Default) single TinyLlama-1.1B replica; Qwen3-8B template available on GPU. |
| **Load Balancing** | Round-robin request router service. |
| **Hugging Face Token** | Securely stored as a Kubernetes Secret. |
| **LLM Storage** | Init container for persistent model caching under `/data/models/` on an `oci-bv` PVC. |
| **Default Helm Charts** | One per `inference_hardware` mode — see [Model templates](#-model-templates). |
| **Observability** | **2x vLLM Dashboards** + `ServiceMonitor`, pre-configured in Grafana. |

---

## 💡 Hardware Options

You can choose to deploy the vLLM production stack on either CPU or GPU using the `inference_hardware` parameter:

<div align="center">

| Mode | Setting | Resources |
|------|---------|-----------|
| **CPU** | `inference_hardware = "cpu"` | Uses the existing CPU node pool (`VM.Standard.E5.Flex`) |
| **GPU** | `inference_hardware = "gpu"` | Provisions a GPU node pool (`VM.GPU.A10.1` + OKE `NvidiaGpuPlugin` add-on, drivers pre-installed) |

</div>

### 🧠 Model templates

| Template | Mode | Model | Notes |
| -------- | ---- | ----- | ----- |
| [`cpu/cpu-tinyllama-light-ingress-oke.tpl`](./config/llm-stack/helm/cpu/cpu-tinyllama-light-ingress-oke.tpl) | CPU (default) | TinyLlama 1.1B | Rehearsal profile — ~15 tok/s on `VM.Standard.E5.Flex` |
| [`gpu/gpu-qwen3-8b-ingress-oke.tpl`](./config/llm-stack/helm/gpu/gpu-qwen3-8b-ingress-oke.tpl) | GPU | Qwen/Qwen3-8B, bf16, 8k context | Fits `VM.GPU.A10.1` — ~30 tok/s per stream, ~210 tok/s at 8 concurrent. See budget and measurements below |

Set with `cpu_vllm_helm_config` / `gpu_vllm_helm_config`. GPU mode defaults to the matching
[`gpu/gpu-tinyllama-light-ingress-oke.tpl`](./config/llm-stack/helm/gpu/gpu-tinyllama-light-ingress-oke.tpl) smoke test —
point `gpu_vllm_helm_config` at Qwen3-8B for real serving.

<details><summary><b>Memory budget on <code>VM.GPU.A10.1</code> 👇🏼</b></summary>
<br>

Qwen3-8B runs at **8k context** (`--max-model-len=8192`) on an A10. Where the 24 GB goes:

| | GiB |
| --- | ---: |
| A10 memory as the driver reports it | ~22.5 |
| × `--gpu-memory-utilization=0.90` → budget | ~20.2 |
| Qwen3-8B bf16 weights (16.38 GB) | −15.3 |
| CUDA context + activations + graph capture | ~−2 |
| **left for the KV cache** (measured: 2.74) | **~3** |
| one 8192-token sequence @ 144 KiB/token | 1.13 |

That is 2–3 concurrent full-length requests, more at shorter prompts: vLLM reports a KV cache of **19,968 tokens (2.44×
8192)** on a first start and 27,216 tokens (3.32×) on restarts that reuse the compile cache. `--enforce-eager` reclaims
the ~1–2 GiB held by CUDA graph capture, at some throughput cost.

**The 8k cap is an A10 limit, not a model one.** Qwen3-8B's full 40960-token context needs 5.6 GiB of KV cache on top
of 15.3 GiB of weights — ~21 GiB, which fits an A100 40 GB and is trivial on 48/80 GB. There, set
`--max-model-len=40960` and drop `--enforce-eager`.

</details>

<details><summary><b>Measured on <code>VM.GPU.A10.1</code> (us-phoenix-1, vLLM v0.31.0) 👇🏼</b></summary>
<br>

**Cold start** — new cluster, empty volume, nothing cached on the node:

| Step | Time |
| --- | ---: |
| Model download, 16.4 GB to the PVC | 3m07s |
| `vllm/vllm-openai` image pull (~10 GB) | 5m35s |
| Weight load to the GPU (15.3 GiB) | 2m17s |
| `torch.compile` + CUDA graph capture + warmup | 58s |
| **`helm_release.vllm_stack`, end to end** | **13m54s** |

**Restart** — same volume, so the model and the compile cache are already there:

| Step | Cold | Restart |
| --- | ---: | ---: |
| Model download | 3m07s | ~5s (nothing to fetch) |
| Weight load | 2m17s | 2m44s from disk, 3s when the node still has the files in memory |
| `torch.compile` | 34s | 0.4s (loaded from `/data/cache`) |

**Serving** — Qwen3-8B, 256-token completions through the public HTTPS endpoint:

| | 1 request | 8 concurrent |
| --- | ---: | ---: |
| Generation throughput | ~30 tok/s | ~210 tok/s |
| Time to first token (engine, mean) | ~42 ms | ~98 ms (P99 ~247 ms) |
| Time per output token (P50 / P99) | — | 37.5 ms / ~50 ms |
| KV cache in use | — | ~10% |

**Why the model PVC is 200Gi for a 16 GB model.** An `oci-bv` volume at the default Balanced level gets 480 KB/s of
throughput per GB, so its size sets its speed. The same download and weight load, measured on both sizes:

| `pvcStorage` | Throughput | Model download | Weight load |
| --- | ---: | ---: | ---: |
| `50Gi` | ~24 MB/s | 11m36s | 9m12s |
| `200Gi` | ~95 MB/s | 3m07s | 2m17s |

The compile caches (`VLLM_CACHE_ROOT`, `TORCHINDUCTOR_CACHE_DIR`, `TRITON_CACHE_DIR`, `CUDA_CACHE_PATH`) live on the same
PVC under `/data/cache`, which is what makes the restart column possible.

</details>

## 🖥️ OCI GPU Instance Types Available

Runs on OCI **GPU virtual machine shapes**, which any tenancy can request. Default is **`VM.GPU.A10.1`** — 1 × A10 / 24 GB,
the cheapest single-GPU VM, the most widely stocked across regions, and what every example and timing here is written
against. Bigger cards are a one-variable change (`gpu_node_shape`).

<details><summary><b>Available VM GPU shapes, and what is actually stocked 👇🏼</b></summary>
<br>

`VM.GPU.A100.40G.1` runs Qwen3-8B at its full 40960-token context instead of the A10's 8k cap, but is stocked in far
fewer ADs — check capacity first. Full list: [OCI Compute shapes reference](https://docs.oracle.com/iaas/Content/Compute/References/computeshapes.htm).

| Shape                    | GPU               | GPU memory | Notes                                                           |
| ------------------------ | ----------------- | ---------- | --------------------------------------------------------------- |
| **VM.GPU.A10.1** (default) | 1 × NVIDIA A10 | 24 GB      | Stack default. Qwen3-8B fits at 8k context — see the budget below |
| **VM.GPU.A10.2**         | 2 × NVIDIA A10    | 24 GB each | Same family, two cards                                          |
| **VM.GPU.A100.40G.1**    | 1 × NVIDIA A100   | 40 GB      | Qwen3-8B at its full 40960 context. **Stocked in few regions**  |
| **VM.GPU.A100.80G.1**    | 1 × NVIDIA A100   | 80 GB      | Same, more headroom. **Stocked in few regions**                 |
| **VM.GPU.L40S.1**        | 1 × NVIDIA L40S   | 48 GB      | Ada, fp8 capable. **Stocked in few regions**                    |
| **VM.GPU.H100.1**        | 1 × NVIDIA H100   | 80 GB      | Hopper, fp8 capable. **Stocked in few regions**                 |

> [!WARNING]
> **A valid shape name is not an available shape.** Everything above `VM.GPU.A10.*` is stocked in only a handful of
> regions and availability domains. Measured across a tenancy subscribed to `ca-toronto-1`, `us-ashburn-1` and
> `us-phoenix-1` (seven ADs): A10 is available in all six US ADs and out of capacity in Toronto; `VM.GPU.A100.40G.1`
> is available in **one** AD (`US-ASHBURN-AD-1`); `VM.GPU.A100.80G.1` appears only in `PHX-AD-3`, and out of capacity
> there; L40S and H100 VMs are `HARDWARE_NOT_SUPPORTED` in **all seven**.
> **Run the capacity check before planning around any of them** (Troubleshooting → *GPU quota & capacity*) — and before filing a limit request, since
> quota in a region with no hardware is useless.
>
> **Shape names are easy to get wrong.** These do not exist on OCI at all: `VM.GPU.A100.1`, `VM.GPU.H200.1`,
> `BM.GPU.L40S.1`, and — despite being common on other clouds — **any L4 or plain L40 shape**. OCI's Ada offering is
> L40S only. Note the A100 VM naming in particular: `VM.GPU.A100.40G.1` / `VM.GPU.A100.80G.1`, **not** `VM.GPU.A100.1`.

</details>

## GPU Specifications

| GPU Type (OCI)         | Compute capability | Precision                  | Best For                                        |
| ---------------------- | ------------------ | -------------------------- | ----------------------------------------------- |
| **NVIDIA A10 24 GB**   | 8.6 (Ampere)       | fp16 **and bf16**          | Cost-effective inference, 7–8B models at bf16   |
| **NVIDIA A100 40/80 GB** | 8.0 (Ampere)     | fp16, bf16, tf32           | 7–8B at full context; 80 GB fits far larger     |
| **NVIDIA L40S 48 GB**  | 8.9 (Ada Lovelace) | fp16, bf16, **fp8**        | 7–8B at full context, or a 13–14B class model   |
| **NVIDIA H100 80 GB**  | 9.0 (Hopper)       | fp16, bf16, **fp8**        | Highest throughput; 30B class or heavy concurrency |

OCI also lists `VM.GPU3.*` (NVIDIA V100 16 GB, Volta): fp16 only, no bf16, and too small for the Qwen3-8B template — not a target here.


---

## 🛠️Configuration knobs

This stack provides extensive customization options to tailor your deployment:

| Variable | Default | Description |
| -------- | ------- | ----------- |
| `tenancy_ocid` | — (required) | Tenancy OCID |
| `compartment_ocid` | — (required) | Compartment for every resource |
| `region` | `ca-toronto-1` | OCI region |
| `oci_profile` | `DEFAULT` | `~/.oci/config` profile |
| `cluster_name` | `vllm-oke` | Cluster name (a 4 char deploy id is appended) |
| `k8s_version` | `Latest` | Or pin, e.g. `v1.36.4` |
| `node_image_os_version` | `""` | `""` = newest image OKE publishes for the Kubernetes version; set e.g. `8` to pin |
| `vcn_cidr` | `10.20.0.0/16` | VCN CIDR |
| `api_allowed_cidr` | `0.0.0.0/0` | Who can reach the public API endpoint |
| `cpu_node_shape` / `cpu_node_ocpus` / `cpu_node_memory_gb` | `VM.Standard.E5.Flex` / `4` / `32` | CPU pool shape |
| `cpu_node_min` / `cpu_node_max` | `1` / `3` | CPU pool autoscaling range |
| `gpu_node_shape` | `VM.GPU.A10.1` | GPU pool shape |
| `gpu_node_min` / `gpu_node_max` | `1` / `2` | GPU pool autoscaling range (**max = cost ceiling**) |
| `gpu_node_ad` | `0` | AD number with GPU capacity (0 = any) |
| `gpu_disk_size_gb` | `200` | GPU node boot volume |
| `enable_cluster_autoscaler` | `true` | OKE Cluster Autoscaler add-on |
| `create_iam_policies` | `true` | Dynamic group + compartment policies for the autoscaler |
| `enable_cert_manager` | `true` | cert-manager + Let's Encrypt issuer |
| `letsencrypt_email` | _(none - you must set it)_ | Your own Let's Encrypt account email. Required when `enable_cert_manager = true` |
| `grafana_admin_password` | **«secret»** | Change it |
| `inference_hardware` | `cpu` | `cpu` = CPU pool only, vLLM CPU image, no GPU billed; `gpu` = CPU + GPU pools + NVIDIA plugin add-on |
| `enable_vllm` | `false` | Deploy the vLLM stack |
| `hf_token` | **«secret»** | Hugging Face token. Optional for public models such as TinyLlama and Qwen3; required for gated ones |
| `vllm_image_tag` | `v0.31.0` | `vllm/vllm-openai` image tag (GPU mode) |
| `vllm_cpu_image_tag` | `v0.31.0` | `vllm/vllm-openai-cpu` image tag |
| `gpu_vllm_helm_config` | `config/...tpl` | Helm values template used in `gpu` mode |
| `cpu_vllm_helm_config` | `config/...tpl` | Helm values template used in `cpu` mode |

### 📋 Complete Configuration Options

The table above is a subset. All 41 variables are declared in [`variables.tf`](./variables.tf); the ready-to-edit templates are:

- **Environment variables**: [`env-vars.template`](./env-vars.template)
- **Terraform variables tfvars**: [`terraform.tfvars.template`](./terraform.tfvars.template)

<details><summary><b> Full list of variables 👇🏼</b></summary>

## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.5 |
| <a name="requirement_helm"></a> [helm](#requirement\_helm) | >= 3.0 |
| <a name="requirement_kubectl"></a> [kubectl](#requirement\_kubectl) | >= 1.19.0 |
| <a name="requirement_kubernetes"></a> [kubernetes](#requirement\_kubernetes) | ~> 2.32 |
| <a name="requirement_local"></a> [local](#requirement\_local) | >= 2.5 |
| <a name="requirement_oci"></a> [oci](#requirement\_oci) | ~> 9.15 |
| <a name="requirement_random"></a> [random](#requirement\_random) | >= 3.6 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_cloudinit"></a> [cloudinit](#provider\_cloudinit) | 2.4.1 |
| <a name="provider_helm"></a> [helm](#provider\_helm) | 3.3.0 |
| <a name="provider_kubectl"></a> [kubectl](#provider\_kubectl) | 1.19.0 |
| <a name="provider_kubernetes"></a> [kubernetes](#provider\_kubernetes) | 2.38.0 |
| <a name="provider_local"></a> [local](#provider\_local) | 2.9.1 |
| <a name="provider_oci"></a> [oci](#provider\_oci) | 9.15.0 |
| <a name="provider_random"></a> [random](#provider\_random) | 3.9.1 |

## Modules

| Name | Source | Description |
|------|--------|-------------|
| <a name="module_cluster_compartment_policies"></a> [cluster\_compartment\_policies](#module\_cluster\_compartment\_policies) | ./modules/oci-policies | Compartment policies for the autoscaler |
| <a name="module_cluster_dynamic_group"></a> [cluster\_dynamic\_group](#module\_cluster\_dynamic\_group) | ./modules/oci-policies | Dynamic group matching the worker nodes |
| <a name="module_gateways"></a> [gateways](#module\_gateways) | ./modules/oci-networking/gateway | Internet / NAT / service gateways |
| <a name="module_oke"></a> [oke](#module\_oke) | ./modules/oke | Enhanced OKE cluster, public API endpoint |
| <a name="module_oke_node_pools"></a> [oke\_node\_pools](#module\_oke\_node\_pools) | ./modules/oke-node-pool | CPU + GPU node pools (`for_each`) |
| <a name="module_route_tables"></a> [route\_tables](#module\_route\_tables) | ./modules/oci-networking/route\_table | Route tables (`for_each`) |
| <a name="module_security_lists"></a> [security\_lists](#module\_security\_lists) | ./modules/oci-networking/security\_list | Security lists (`for_each`) |
| <a name="module_subnets"></a> [subnets](#module\_subnets) | ./modules/oci-networking/subnet | API endpoint / nodes / load balancer subnets (`for_each`) |
| <a name="module_vcn"></a> [vcn](#module\_vcn) | ./modules/oci-networking/vcn | The VCN |

## Resources

| Name | Type |
|------|------|
| [helm_release.cert_manager](https://registry.terraform.io/providers/hashicorp/helm/latest/docs/resources/release) | resource |
| [helm_release.kube_prometheus_stack](https://registry.terraform.io/providers/hashicorp/helm/latest/docs/resources/release) | resource |
| [helm_release.nginx_ingress](https://registry.terraform.io/providers/hashicorp/helm/latest/docs/resources/release) | resource |
| [helm_release.vllm_stack](https://registry.terraform.io/providers/hashicorp/helm/latest/docs/resources/release) | resource |
| [kubectl_manifest.letsencrypt_issuer](https://registry.terraform.io/providers/gavinbunney/kubectl/latest/docs/resources/manifest) | resource |
| [kubectl_manifest.vllm_service_monitor](https://registry.terraform.io/providers/gavinbunney/kubectl/latest/docs/resources/manifest) | resource |
| [kubectl_manifest.vllm_dashboard_oci](https://registry.terraform.io/providers/gavinbunney/kubectl/latest/docs/resources/manifest) | resource |
| [kubernetes_config_map.vllm_dashboard](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/resources/config_map) | resource |
| [kubernetes_namespace.vllm](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/resources/namespace) | resource |
| [kubernetes_secret.hf_token](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/resources/secret) | resource |
| [local_file.kubeconfig](https://registry.terraform.io/providers/hashicorp/local/latest/docs/resources/file) | resource |
| [oci_containerengine_addon.cluster_autoscaler](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/containerengine_addon) | resource |
| [oci_containerengine_addon.nvidia_gpu_plugin](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/containerengine_addon) | resource |
| [oci_containerengine_cluster.oke_cluster](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/containerengine_cluster) | resource |
| [oci_containerengine_node_pool.oke_node_pool](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/containerengine_node_pool) | resource |
| [oci_core_internet_gateway.gateway](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/core_internet_gateway) | resource |
| [oci_core_local_peering_gateway.gateway](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/core_local_peering_gateway) | resource |
| [oci_core_nat_gateway.gateway](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/core_nat_gateway) | resource |
| [oci_core_route_table.route_table](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/core_route_table) | resource |
| [oci_core_security_list.security_list](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/core_security_list) | resource |
| [oci_core_service_gateway.gateway](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/core_service_gateway) | resource |
| [oci_core_subnet.subnet](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/core_subnet) | resource |
| [oci_core_vcn.main](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/core_vcn) | resource |
| [oci_identity_dynamic_group.for_policies](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/identity_dynamic_group) | resource |
| [oci_identity_policy.policies](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/identity_policy) | resource |
| [random_string.deploy_id](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/string) | resource |
| [cloudinit_config.nodes](https://registry.terraform.io/providers/hashicorp/cloudinit/latest/docs/data-sources/config) | data source |
| [kubernetes_ingress_v1.grafana](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/data-sources/ingress_v1) | data source |
| [kubernetes_resources.vllm_ingresses](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/data-sources/resources) | data source |
| [kubernetes_service.nginx_ingress](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/data-sources/service) | data source |
| [oci_containerengine_cluster_kube_config.oke](https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/containerengine_cluster_kube_config) | data source |
| [oci_containerengine_cluster_option.oke](https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/containerengine_cluster_option) | data source |
| [oci_containerengine_node_pool_option.node_pool](https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/containerengine_node_pool_option) | data source |
| [oci_core_images.node_pool_images](https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/core_images) | data source |
| [oci_core_services.all_services](https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/core_services) | data source |
| [oci_core_vcn.main_or_existent](https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/core_vcn) | data source |
| [oci_identity_availability_domains.ADs](https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/identity_availability_domains) | data source |
| [oci_identity_regions.home_region](https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/identity_regions) | data source |
| [oci_identity_tenancy.tenant_details](https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/identity_tenancy) | data source |

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_api_allowed_cidr"></a> [api\_allowed\_cidr](#input\_api\_allowed\_cidr) | Source CIDR allowed to reach the public Kubernetes API endpoint (6443). Narrow it to your IP/32 for production. | `string` | `"0.0.0.0/0"` | no |
| <a name="input_autoscaler_max_node_provision_time"></a> [autoscaler\_max\_node\_provision\_time](#input\_autoscaler\_max\_node\_provision\_time) | How long the autoscaler waits for a new node before giving up. GPU nodes are slow to provision. | `string` | `"25m"` | no |
| <a name="input_autoscaler_scale_down_unneeded_time"></a> [autoscaler\_scale\_down\_unneeded\_time](#input\_autoscaler\_scale\_down\_unneeded\_time) | How long a node must be unneeded before the autoscaler removes it | `string` | `"10m"` | no |
| <a name="input_cluster_name"></a> [cluster\_name](#input\_cluster\_name) | Cluster name (a 4 char deployment id is appended to every resource name) | `string` | `"vllm-oke"` | no |
| <a name="input_compartment_ocid"></a> [compartment\_ocid](#input\_compartment\_ocid) | OCID of the compartment where every resource of this stack is created | `string` | n/a | yes |
| <a name="input_cpu_disk_size_gb"></a> [cpu\_disk\_size\_gb](#input\_cpu\_disk\_size\_gb) | Boot volume size (GB) of CPU nodes | `number` | `100` | no |
| <a name="input_cpu_node_max"></a> [cpu\_node\_max](#input\_cpu\_node\_max) | Maximum number of CPU nodes the cluster autoscaler may scale to | `number` | `3` | no |
| <a name="input_cpu_node_memory_gb"></a> [cpu\_node\_memory\_gb](#input\_cpu\_node\_memory\_gb) | Memory in GB per CPU node (flex shapes only) | `number` | `32` | no |
| <a name="input_cpu_node_min"></a> [cpu\_node\_min](#input\_cpu\_node\_min) | Minimum (and initial) number of CPU nodes | `number` | `1` | no |
| <a name="input_cpu_node_ocpus"></a> [cpu\_node\_ocpus](#input\_cpu\_node\_ocpus) | OCPUs per CPU node (flex shapes only). 1 OCPU = 2 vCPUs. | `number` | `4` | no |
| <a name="input_cpu_node_shape"></a> [cpu\_node\_shape](#input\_cpu\_node\_shape) | Shape for the CPU node pool. Default is E5 (AMD EPYC Genoa, Zen 4) rather than<br/>E4 (Milan, Zen 3) because Zen 3 has no AVX-512, and the CPU vLLM image asks for<br/>bfloat16, which needs AVX512\_BF16. E6.Flex (Turin, Zen 5) also works. On an E4<br/>or older shape, set dtype to "float32" in the CPU helm template instead. | `string` | `"VM.Standard.E5.Flex"` | no |
| <a name="input_cpu_vllm_helm_config"></a> [cpu\_vllm\_helm\_config](#input\_cpu\_vllm\_helm\_config) | Path to CPU vLLM Helm values template (inference\_hardware = "cpu") | `string` | `"config/llm-stack/helm/cpu/cpu-tinyllama-light-ingress-oke.tpl"` | no |
| <a name="input_create_iam_policies"></a> [create\_iam\_policies](#input\_create\_iam\_policies) | Create the dynamic group (worker nodes) + compartment policies the autoscaler needs. Requires rights to manage dynamic-groups and policies in the tenancy. Set false if an admin created them for you and pass existing\_dynamic\_group\_name. | `bool` | `true` | no |
| <a name="input_enable_cert_manager"></a> [enable\_cert\_manager](#input\_enable\_cert\_manager) | Deploy cert-manager and the Let's Encrypt ClusterIssuer that certifies the vLLM and Grafana ingress hosts | `bool` | `true` | no |
| <a name="input_enable_cluster_autoscaler"></a> [enable\_cluster\_autoscaler](#input\_enable\_cluster\_autoscaler) | Deploy the OKE Cluster Autoscaler add-on for both node pools (min/max above). false = pools stay at their min size. | `bool` | `true` | no |
| <a name="input_enable_vllm"></a> [enable\_vllm](#input\_enable\_vllm) | Deploy vLLM production stack via Helm | `bool` | `false` | no |
| <a name="input_existing_dynamic_group_name"></a> [existing\_dynamic\_group\_name](#input\_existing\_dynamic\_group\_name) | Only when create\_iam\_policies = false: name of a pre-created dynamic group that matches the worker nodes and already has the autoscaler policies. | `string` | `""` | no |
| <a name="input_gpu_disk_size_gb"></a> [gpu\_disk\_size\_gb](#input\_gpu\_disk\_size\_gb) | Boot volume of GPU nodes. Needs room for the vLLM image (~10GB+) and container layers. | `number` | `200` | no |
| <a name="input_gpu_node_ad"></a> [gpu\_node\_ad](#input\_gpu\_node\_ad) | Availability Domain NUMBER (1, 2 or 3) that has capacity for the GPU shape. 0 = spread over all ADs of the region. | `number` | `0` | no |
| <a name="input_gpu_node_max"></a> [gpu\_node\_max](#input\_gpu\_node\_max) | Maximum number of GPU nodes the cluster autoscaler may scale to. This is your cost ceiling - keep it within your GPU service limit. | `number` | `2` | no |
| <a name="input_gpu_node_min"></a> [gpu\_node\_min](#input\_gpu\_node\_min) | Minimum (and initial) number of GPU nodes. Keep >= 1: scale-from-zero is not validated on OKE in this stack. | `number` | `1` | no |
| <a name="input_gpu_node_shape"></a> [gpu\_node\_shape](#input\_gpu\_node\_shape) | GPU shape. VM.GPU.A10.1 = 1x NVIDIA A10 24GB / 15 OCPU / 240GB. Check your service limits and regional capacity first. | `string` | `"VM.GPU.A10.1"` | no |
| <a name="input_gpu_vllm_helm_config"></a> [gpu\_vllm\_helm\_config](#input\_gpu\_vllm\_helm\_config) | Path to GPU vLLM Helm values template (inference\_hardware = "gpu") | `string` | `"config/llm-stack/helm/gpu/gpu-tinyllama-light-ingress-oke.tpl"` | no |
| <a name="input_grafana_admin_password"></a> [grafana\_admin\_password](#input\_grafana\_admin\_password) | Admin password for Grafana in the kube-prometheus-stack release. Change it. | `string` | `"admin1234"` | no |
| <a name="input_hf_token"></a> [hf\_token](#input\_hf\_token) | Hugging Face token for model download | `string` | `""` | no |
| <a name="input_inference_hardware"></a> [inference\_hardware](#input\_inference\_hardware) | Choose the hardware profile for inference workloads.<br/>• "cpu" → only the default CPU node pool<br/>• "gpu" → CPU node pool + a GPU node pool (VM.GPU.A10.1, 1 node) + NVIDIA GPU plugin add-on | `string` | `"cpu"` | no |
| <a name="input_ingress_lb_flex_max_mbps"></a> [ingress\_lb\_flex\_max\_mbps](#input\_ingress\_lb\_flex\_max\_mbps) | Maximum bandwidth (Mbps) of the flexible OCI Load Balancer created for ingress-nginx | `string` | `"100"` | no |
| <a name="input_ingress_lb_flex_min_mbps"></a> [ingress\_lb\_flex\_min\_mbps](#input\_ingress\_lb\_flex\_min\_mbps) | Minimum bandwidth (Mbps) of the flexible OCI Load Balancer created for ingress-nginx | `string` | `"10"` | no |
| <a name="input_k8s_version"></a> [k8s\_version](#input\_k8s\_version) | Kubernetes version for control plane and node pools, e.g. "v1.36.4". "Latest" picks the newest version OKE offers. | `string` | `"Latest"` | no |
| <a name="input_letsencrypt_email"></a> [letsencrypt\_email](#input\_letsencrypt\_email) | Your own email for the Let's Encrypt account (expiry notices go here).<br/>Required when enable\_cert\_manager is true - there is deliberately no default,<br/>so nobody registers certificates under someone else's address.<br/>Let's Encrypt rejects example.com addresses. | `string` | `""` | no |
| <a name="input_node_image_os_version"></a> [node\_image\_os\_version](#input\_node\_image\_os\_version) | Oracle Linux major version of the worker node image. Leave "" to let the stack pick the newest image OKE publishes for the cluster's Kubernetes version (GPU pool gets the GPU build: NVIDIA driver + container toolkit preinstalled). Set e.g. "8" to pin. | `string` | `""` | no |
| <a name="input_oci_profile"></a> [oci\_profile](#input\_oci\_profile) | Profile in ~/.oci/config used by Terraform AND by `oci ce cluster generate-token` | `string` | `"DEFAULT"` | no |
| <a name="input_pods_cidr"></a> [pods\_cidr](#input\_pods\_cidr) | Flannel overlay CIDR for pods (must not overlap vcn\_cidr) | `string` | `"10.244.0.0/16"` | no |
| <a name="input_region"></a> [region](#input\_region) | OCI region (e.g. ca-toronto-1, us-ashburn-1, eu-frankfurt-1) | `string` | `"ca-toronto-1"` | no |
| <a name="input_service_cidr"></a> [service\_cidr](#input\_service\_cidr) | Kubernetes services CIDR (must not overlap vcn\_cidr) | `string` | `"10.96.0.0/16"` | no |
| <a name="input_ssh_public_key"></a> [ssh\_public\_key](#input\_ssh\_public\_key) | (optional) SSH public key content pushed to worker nodes. Nodes are private, so you would also need a bastion. | `string` | `""` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Freeform tags applied to every OCI resource | `map(string)` | <pre>{<br/>  "application": "ai-inference",<br/>  "environment": "production",<br/>  "project": "vllm-production-stack",<br/>  "team": "llmops"<br/>}</pre> | no |
| <a name="input_tenancy_ocid"></a> [tenancy\_ocid](#input\_tenancy\_ocid) | OCID of your tenancy | `string` | n/a | yes |
| <a name="input_vcn_cidr"></a> [vcn\_cidr](#input\_vcn\_cidr) | CIDR block of the VCN. Subnets (API endpoint /28, nodes /22, load balancers /22) are carved out of it. | `string` | `"10.20.0.0/16"` | no |
| <a name="input_vllm_cpu_image_tag"></a> [vllm\_cpu\_image\_tag](#input\_vllm\_cpu\_image\_tag) | Tag of the vllm/vllm-openai-cpu image used when inference\_hardware = "cpu" | `string` | `"v0.31.0"` | no |
| <a name="input_vllm_image_tag"></a> [vllm\_image\_tag](#input\_vllm\_image\_tag) | Tag of the vllm/vllm-openai image used by the GPU values templates. | `string` | `"v0.31.0"` | no |
<!-- END_TF_DOCS -->

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_vllm_stack_summary"></a> [vllm\_stack\_summary](#output\_vllm\_stack\_summary) | Human-readable deployment summary (region, cluster, node pools, endpoints, quick-start commands) |
| <a name="output_vllm_api_url"></a> [vllm\_api\_url](#output\_vllm\_api\_url) | The full HTTPS URL for the vLLM API |

> The per-resource outputs (`cluster_id`, `subnet_cidrs`, `node_images`, `ingress_lb_ip`, …) are kept in
> [`output.tf`](./output.tf) but commented out, so `apply` prints the summary banner rather than a wall of
> values. Uncomment any you want to consume from a script.

</details>

---

## 🚀 Quick start

### ⚙️ Provisioning logic

The deployment automatically provisions only the required infrastructure based on your hardware selection.

| Phase                | Component                | Action                                                             | Condition                    |
| -------------------- | ------------------------ | ------------------------------------------------------------------ | ---------------------------- |
| **1. Infra**         | **VCN + subnets**        | VCN `10.20.0.0/16`, API `/28`, nodes `/22`, LB `/22` + gateways     | Always                       |
|                      | **OKE cluster**          | Enhanced cluster, public API endpoint, Flannel                      | Always                       |
|                      | **CPU node pool**        | `VM.Standard.E5.Flex` 4 OCPU / 32 GB                                | Always                       |
|                      | **GPU node pool**        | `VM.GPU.A10.1`, Oracle Linux GPU image                              | `inference_hardware = "gpu"` |
|                      | **NVIDIA plugin add-on** | `NvidiaGpuPlugin` advertises `nvidia.com/gpu`                       | `inference_hardware = "gpu"` |
| **2. IAM**           | **Dynamic group + policies** | Worker-node instance principals for the autoscaler              | `create_iam_policies = true` |
|                      | **Cluster Autoscaler**   | OKE add-on, min/max per pool                                        | `enable_cluster_autoscaler`  |
| **3. Add-ons**       | **Ingress + TLS**        | NGINX controller (flexible OCI LB) + cert-manager (Let's Encrypt)   | Always                       |
| **4. Observability** | **Prometheus + Grafana** | GPU & vLLM dashboards                                               | Always                       |
| **5. vLLM Stack**    | **HF token secret**      | Create `hf-token-secret` for Hugging Face                           | `enable_vllm = true`         |
|                      | **vLLM Helm release**    | TinyLlama-1.1B by default, init-container model download            | `enable_vllm = true`         |
|                      | **ServiceMonitor + Dashboard** | Scrape `/metrics` endpoint                                    | `enable_vllm = true`         |
| **6. Exposure**      | **HTTPS endpoint**       | `https://vllm-api.<ip-hex>.nip.io`                                  | `enable_vllm = true`         |

### 💸 Cheap rehearsal first (`inference_hardware = "cpu"`)

Like the AWS / GCP / Azure stacks, this one has a hardware switch. In `cpu` mode no GPU pool and no NVIDIA add-on are created,
and TinyLlama runs on the vLLM CPU image. Everything else is identical (VCN, cluster, IAM, autoscaler, ingress, TLS, Grafana),
so you can debug those layers for roughly the price of one small VM, then flip to `gpu`:

```bash
export TF_VAR_inference_hardware="cpu" && terraform apply   # rehearse
export TF_VAR_inference_hardware="gpu" && terraform apply   # adds the GPU pool, swaps the vLLM release
```

The default is `cpu`, same as those stacks; the templates in this folder set `gpu` explicitly.

---

## 🔵 Deployment Steps

### 1. Clone the repository

```bash
git clone https://github.com/CloudThrill/vllm-production-stack-terraform
cd vllm-production-stack-terraform/oci/oke-vllm/
```

### 2. Configure the Environment

```bash
cp env-vars.template .env-vars
vim .env-vars  # Set tenancy/compartment OCIDs, region, HF token and customize deployment options
source ./.env-vars
```

**Usage examples**

- **Option 1: Through Environment Variables**

   ```bash
   # Copy and customize
   $ cp env-vars.template .env-vars
   $ vi .env-vars
   ################################################################################
   # OCI Tenancy Credentials and Region
   ################################################################################
   export TF_VAR_tenancy_ocid="ocid1.tenancy.oc1..xxxx"      # (required)
   export TF_VAR_compartment_ocid="ocid1.compartment.oc1..xxxx"  # (required)
   export TF_VAR_region="ca-toronto-1"
   export TF_VAR_oci_profile="DEFAULT"
   ################################################################################
   # OKE Cluster Configuration
   ################################################################################
   export TF_VAR_cluster_name="vllm-oke"
   export TF_VAR_k8s_version="Latest"
   ################################################################################
   #  🧠 vLLM Inference Configuration
   ################################################################################
   export TF_VAR_inference_hardware="gpu"
   export TF_VAR_enable_vllm="true"
   export TF_VAR_hf_token=""   # Hugging Face token (sensitive)
   ################################################################################
   # ⚙️ GPU / Node pool settings
   ################################################################################
   export TF_VAR_gpu_node_shape="VM.GPU.A10.1"
   export TF_VAR_gpu_node_min="1"
   export TF_VAR_gpu_node_max="2"
   .snip
   $ source ./.env-vars
   ```

- **Option 2: Through Terraform Variables**

  ```bash
   # Copy and customize
   $ cp terraform.tfvars.template terraform.tfvars
   $ vim terraform.tfvars
  ```

### 3. Deploy Infrastructure

```bash
terraform init
terraform test     # optional: offline wiring check, no credentials needed, no cost
terraform plan
terraform apply
```

```bash
export KUBECONFIG=$PWD/kubeconfig
kubectl get nodes -L workload-type
```

---

## 🧪 Quick Test

### Terraform apply output
Example with `inference_hardware="cpu"`, `cluster_name=vllm-oke`, `region=us-phoenix-1`.
Values in `<...>` are assigned at apply time.

<details>
  <summary><b>Expand for full output💬</b> </summary>

    Apply complete! Resources: 29 added, 0 changed, 0 destroyed.
    Outputs:

    vllm_api_url = "https://vllm-api.<lb-ip-hex>.nip.io/v1"
    vllm_stack_summary = <<EOT

      ☁️  ORACLE CLOUD (OKE) × VLLM PRODUCTION STACK 🚀
      -----------------------------------------------------------
      REGION            : us-phoenix-1
      CLUSTER           : vllm-oke (<cluster-ocid>)
      K8s ENDPOINT      : https://<api-public-ip>:6443
      KUBERNETES        : v1.37.1 (ENHANCED_CLUSTER, CNI FLANNEL_OVERLAY)
      VCN / SUBNETS     : 10.20.0.0/16 / api 10.20.0.0/28 · nodes 10.20.12.0/22 · lb 10.20.16.0/22
      NETWORK CIDR      : pod 10.244.0.0/16 · service 10.96.0.0/16
      LOADBALANCER IP   : <lb-ip>

      🖥️  NODEPOOL INFRASTRUCTURE
      -----------------------------------------------------------
      INFERENCE TARGET  : CPU
      AUTOSCALER        : ENABLED (OKE add-on, instance principal)

      CPU POOL          : vllm-oke-cpu
      └─ Shape          : VM.Standard.E5.Flex (4 OCPU / 32 GB)
      └─ Scaling        : [1 Min, 3 Max]
      └─ Image          : Oracle-Linux-9.8-<date>-OKE-1.37.1-<build>

      GPU POOL          : Disabled
      └─ Shape          : n/a
      └─ Scaling        : n/a
      └─ Image          : n/a
      └─ Driver         : not deployed

      🧠 VLLM SERVING
      -----------------------------------------------------------
      STATUS            : ENABLED
      PLATFORM CHART    : vllm-stack (vllm-project/production-stack)
      MODEL             : /data/models/tinyllama
      IMAGE             : vllm/vllm-openai-cpu:v0.31.0
      VALUES            : ./config/llm-stack/helm/cpu/cpu-tinyllama-light-ingress-oke.tpl
      NAMESPACE         : vllm
      CERT-MANAGER      : ENABLED (Let's Encrypt HTTP-01)

      🌐 ACCESS ENDPOINTS
      -----------------------------------------------------------
      VLLM API          : https://vllm-api.<lb-ip-hex>.nip.io/v1
      GRAFANA DASHBOARD : https://grafana.<lb-ip-hex>.nip.io

      🛠️  QUICK START
      -----------------------------------------------------------
      1. Kubeconfig     : export KUBECONFIG=$PWD/kubeconfig
      2. Check nodes    : kubectl get nodes -L workload-type -o wide
      3. List models    : curl -sk https://vllm-api.<lb-ip-hex>.nip.io/v1/models | jq -r '.data[].id'
      4. Chat test      : streaming, no -k = TLS verified (add -k if cert-manager is off)
                          curl -sN https://vllm-api.<lb-ip-hex>.nip.io/v1/chat/completions \
                          -H "Content-Type: application/json" -d '{
                            "model": "/data/models/tinyllama", "max_tokens": 512,
                            "stream": true, "stream_options": {"include_usage": true},
                            "messages": [{"role": "user", "content": "What is vLLM production-stack? Answer in two sentences."}]
                          }' -w '\nHTTP %{http_code} | TLS %{ssl_verify_result} (0 = verified)\n' \
                          | jq -Rrj --unbuffered -n 'now as $t0 | foreach inputs as $l ({};
                            ($l | ltrimstr("data: ") | fromjson? // {}) as $c | .out = ($c.choices[0].delta.content // "")
                            | if $c.usage then .n = $c.usage.completion_tokens | .t2 = now
                              elif .t1 == null and .out != "" then .t1 = now else . end;
                            .out, if ($l | startswith("HTTP")) then
                              ("\($l) | TTFT \((.t1 - $t0) * 1000 | round) ms | \(.n) tokens | \(.n / (.t2 - .t1) * 10 | round / 10) tok/s") as $s
                              | "\n" + "-" * ($s | length) + "\n\u001b[32m" + $s + "\u001b[0m\n" else empty end)'
      5. Generate load  : 200 requests, 8 in parallel (~4 min) to light up the Grafana dashboards
                          seq 200 | xargs -P 8 -I{} curl -sk -o /dev/null -w "%{http_code}\n" https://vllm-api.<lb-ip-hex>.nip.io/v1/chat/completions \
                          -H "Content-Type: application/json" -d '{"model":"/data/models/tinyllama","max_tokens":256,
                          "messages":[{"role":"user","content":"Write a short story about GPU number {}."}]}' | sort | uniq -c

      Built with ❤️ by @Cloudthrill
    EOT

</details>

To reprint the summary at any time without the `vllm_stack_summary = <<EOT … EOT` wrapper (colours included):

```bash
terraform output -raw vllm_stack_summary
```

> On `inference_hardware="cpu"` the helm release takes ~6 min (model download + engine start); TinyLlama on `VM.Standard.E5.Flex` (4 OCPU) serves at ~95 ms to first token, ~15 tok/s.

> On `inference_hardware="gpu"` the apply is `Resources: 31 added` (GPU node pool + `NvidiaGpuPlugin` add-on on top of the 29).
> The banner reports `INFERENCE TARGET : GPU` and the GPU pool with its shape / scaling / image, `└─ GPUs : 1 per node`
> and `└─ Driver : OKE GPU image (driver + toolkit) + NvidiaGpuPlugin add-on`. With the Qwen3-8B template the vLLM helm
> release takes ~14 min on a new node — see [Measured on VM.GPU.A10.1](#-model-templates).

The **chat test** streams the answer, then prints one status line. With no `-k`, a `TLS 0` there means the Let's Encrypt
certificate verified:

```text
vLLM production-stack is ...
-----------------------------------------------------------------------
HTTP 200 | TLS 0 (0 = verified) | TTFT 415 ms | 293 tokens | 30.3 tok/s
```

> [!NOTE]
> Reasoning models such as **Qwen3** print a `<think>…</think>` block before the answer, and the banner adds a `Note` row for
> them. To get the answer only, add `"chat_template_kwargs": {"enable_thinking": false},` to the JSON body.

**Set kubectl context:**
```bash
export KUBECONFIG=$PWD/kubeconfig
```


### 1. Router Endpoint and API URL

1.1 **Router Endpoint through port forwarding**

```bash
# the router service is named after inference_hardware
kubectl -n vllm port-forward svc/vllm-cpu-router-service 30080:80   # inference_hardware = "cpu"
kubectl -n vllm port-forward svc/vllm-gpu-router-service 30080:80   # inference_hardware = "gpu"
```

1.2 **Extracting the Router URL via NGINX Ingress**
If the NGINX Ingress Controller is enabled and the SSL certificate is authenticated by Let's Encrypt, the router endpoint ingress URL is displayed in the `vllm_api_url` output, or by running:

```bash
kubectl get ingress -n vllm -o json | jq -r '.items[0].spec.rules[0].host'
```

### 2. List models

```bash
-- case 1 : Port forwarding
export VLLM_API_URL=http://localhost:30080/v1
-- case 2 : nginx Ingress based SSL URL
export VLLM_API_URL=$(terraform output -raw vllm_api_url)

---- check models
curl -s ${VLLM_API_URL}/models | jq -r '.data[].id'
```

```text
/data/models/tinyllama
```

### 3. Completion
Applicable for both ingress and port forwarding URLs

```bash
MODEL=$(curl -s ${VLLM_API_URL}/models | jq -r '.data[0].id')
curl -s ${VLLM_API_URL}/completions -H "Content-Type: application/json" \
  -d "{\"model\": \"$MODEL\", \"prompt\": \"Toronto is a\", \"max_tokens\": 20, \"temperature\": 0}" | jq -r '.choices[].text'
```

```text
 city that is known for its vibrant nightlife, and there are plenty of bars and clubs
```

### 4. vLLM model service

```bash
kubectl -n vllm get svc
```

---

## 🔬 Observability

### Access Grafana

When the NGINX Ingress Controller is enabled, Grafana is published at `https://grafana.<lb-ip-hex>.nip.io` and the URL is
printed in the stack summary:

```bash
terraform output -raw vllm_stack_summary | grep GRAFANA
```

Port forwarding works as a fallback — URL → "<http://localhost:3000>":

```bash
kubectl port-forward svc/kube-prometheus-stack-grafana 3000:80 -n kube-prometheus-stack
# or read the ingress host directly
kubectl get ingress -n kube-prometheus-stack kube-prometheus-stack-grafana -o json | jq -r '.spec.rules[0].host'
```

- Login: `admin`
- Password: the value of `grafana_admin_password`, or fetch it from the cluster:

```bash
kubectl get secret -n kube-prometheus-stack kube-prometheus-stack-grafana -o jsonpath="{.data.admin-password}" | base64 --decode
```

### Pre-configured Dashboards

Both are provisioned as ConfigMaps labelled `grafana_dashboard=1` and picked up by the Grafana sidecar automatically.

1. **vLLM Dashboard** — `config/vllm-dashboard.json`
   - Available instances, average latency, request latency & TTFT distribution, QPS, ITL, serving-engine load (running / pending requests, GPU KV usage & hit rate), node CPU / memory / disk

<p align="center">
  <img width="950" alt="vLLM Dashboard under load: TTFT distribution, running requests, GPU KV usage" src="./docs/images/grafana-gpu-vllm-dashboard-load.webp" />
</p>

2. **vLLM Inference Observability** — `config/vllm-dashboard-oci.json`
   - Per-model E2E latency, token throughput, TTFT & time-per-output-token, prefill vs decode, scheduler state, cache utilization, prompt / generation length, finish reason, queue time

<p align="center">
  <img width="950" alt="vLLM Inference Observability under load: latency, token throughput, scheduler state, cache utilization" src="./docs/images/grafana-gpu-inference-observability-load.webp" />
</p>
<p align="center">
  <img width="950" alt="vLLM Inference Observability under load: finish reason, queue time, prefill and decode time" src="./docs/images/grafana-gpu-inference-observability-requests.webp" />
</p>
<p align="center">
  <img width="700" alt="Time per output token and time to first token percentiles under load" src="./docs/images/grafana-gpu-latency-percentiles.png" />
</p>

Screenshots: Qwen3-8B on `VM.GPU.A10.1` under the quick-start **Generate load** command (200 requests, 8 in parallel).

<details><summary><b>Dashboard notes 👇🏼</b></summary>
<br>

- Both vLLM dashboards and the `ServiceMonitor` are configured automatically in Grafana. No manual setup needed.
- The panels follow the metric names of current vLLM releases (`vllm:kv_cache_usage_perc`, `vllm:inter_token_latency_seconds`,
  `vllm:prefix_cache_*`). An engine older than the rename shows *No data* on those panels.
- A single short request barely registers. Run the **Generate load** command from the apply summary to populate running
  requests, token throughput, KV usage and the latency percentiles.
- **GPU KV Cache Hit Rate** needs prefix caching, which the GPU templates turn on (`enablePrefixCaching: true`).

</details>

---

## 🎯 Troubleshooting

| Symptom | Likely cause |
| ------- | ------------ |
| GPU node pool stuck creating, `Out of host capacity` | No capacity for the shape in that AD. Try another `gpu_node_ad` or region. |
| `LimitExceeded` on the node pool | GPU service limit is 0. Request an increase — see the GPU quota & capacity fold below. |
| `Invalid index` on `oci_core_images ... images[0]` at plan | No OKE image matched and the platform-image fallback found nothing for that shape. Check `oci ce node-pool-options get --node-pool-option-id all` and pin `node_image_os_version`. |
| `ImagePullBackOff` with `short name mode is enforcing, but image name ... returns ambiguous list` | OKE worker nodes run **CRI-O with `short-name-mode=enforcing`**, which refuses any image reference that is not fully qualified. `python:3.11-slim` still works (CRI-O resolves `library/` images), but `vllm/vllm-openai-cpu` and the chart's default router image `lmcache/lmstack-router` do not. Every image in the `*-oke.tpl` values files is therefore prefixed with `docker.io/`, including an explicit `routerSpec.repository`. Keep that prefix if you swap in another image. |
| Plan wants to replace the VCN, cluster and everything else, and k8s resources fail with `dial tcp [::1]:80: connect: connection refused` | Oracle **tag defaults** add `Oracle-Tags.CreatedBy/CreatedOn` after creation. Terraform plans to strip them; that pending change makes `vcn_id` unknown, which forces replacement downstream, and the unknown cluster endpoint leaves the k8s providers pointing at localhost. Both `oci` providers set `ignore_defined_tags` for those keys ([provider.tf](./provider.tf)) — keep it. |
| `./kubeconfig` has vanished; `kubectl` / `helm` fall back to `localhost:8080` | `terraform test` applies the **root module for real** against mocked cloud providers — any provider that is *not* mocked still performs its side effects. With `local` unmocked, every test run wrote `./kubeconfig` with mock data and deleted it at teardown, clobbering the kubeconfig of a live cluster. Fixed by `mock_provider "local" {}` in [`tests/offline.tftest.hcl`](./tests/offline.tftest.hcl). Recreate with `terraform apply -target=local_file.kubeconfig`. |
| Autoscaler does not add nodes, logs show `NotAuthorizedOrNotFound` | IAM not in place or not propagated yet (can take a few minutes). `terraform output vllm_stack_summary`, then `kubectl -n kube-system logs deploy/cluster-autoscaler`. |
| `NotAuthorized` creating the dynamic group or policy | Your user cannot write IAM in the tenancy. See the **IAM** row under [Prerequisites](#-prerequisites). |
| vLLM pod `Pending`, `0/3 nodes ... Insufficient nvidia.com/gpu` | NVIDIA plugin not running yet: `kubectl -n kube-system get pods \| grep -i nvidia`. |
| Certificates stay `pending` | Let's Encrypt HTTP-01 needs port 80 on the load balancer and a resolvable `nip.io` host. Check `kubectl describe challenge -A`. |
| vLLM pod crashes at start with a CUDA / driver version error | The image's CUDA is newer than the node's NVIDIA driver. Check `nvidia-smi` on the GPU node (`kubectl debug node/...`), then move to a newer node image or an older `vllm_image_tag`. |
| `helm_release.vllm_stack`: `context deadline exceeded` | The release waited longer than its `timeout` (2700 s) for the engine: a large model on a small or slow volume, or a very slow image pull. The pod usually finishes on its own — check `kubectl -n vllm get pods`. The release then exists in the cluster but not in state, so the next apply fails with `cannot re-use a name that is still in use`; adopt it with `terraform import 'helm_release.vllm_stack[0]' vllm/vllm-<cpu\|gpu>` and apply again. |
| Model download or weight load is slow | `oci-bv` throughput scales with volume size (480 KB/s per GB at the Balanced level). Raise `pvcStorage` in the values template — see [Measured on VM.GPU.A10.1](#-model-templates). |
| The answer starts with `<think>` or is cut off before the answer | Reasoning model (Qwen3). Raise `max_tokens`, or send `"chat_template_kwargs": {"enable_thinking": false}`. |
| vLLM exits with `unrecognized arguments` | A flag in the values template was renamed in your vLLM version. `kubectl -n vllm logs <pod>` names it; fix `extraArgs`. |
| `kubectl` unauthorized | The kubeconfig calls `oci ce cluster generate-token --profile <oci_profile>`; check that profile works with `oci iam region list --profile <oci_profile>`. |
| nip.io rate limit on the certificate request | `429 ... too many certificates already issued for "nip.io"`. Swap the host to `sslip.io` in the vLLM values template. |

<details>
  <summary><b>🔍 GPU quota &amp; capacity: how to tell "no quota" from "no hardware"</b></summary>

#### GPU service limits

> [!IMPORTANT]
> **GPU service limits start at 0.** Every GPU shape — `VM.GPU.A10.1` included — needs an approved limit increase
> before a node pool will launch. Request it in Console → Governance → Limits, Quotas and Usage.

A trap worth knowing: `oci compute shape list` and `oci ce node-pool-options get` are **filtered by your quota**.
With GPU limits at 0 they return no GPU shapes at all, which looks like "OCI has no GPUs here" and is not.
The limits catalog is the quota-independent source — this lists every GPU family with a VM variant in a region:

```bash
oci limits definition list --compartment-id <tenancy-ocid> --service-name compute --all \
  --query "data[?starts_with(description,'GPUs for') && contains(description,'VM and BM')].{limit:name,description:description}" \
  --output table
```

Check your current quota, and whether a pending increase has landed:

```bash
oci limits value list --compartment-id <tenancy-ocid> --service-name compute --all \
  --query "data[?name=='gpu-a10-count'||name=='gpu-h100-count'||name=='gpu-l40s-count'].{limit:name,ad:\"availability-domain\",value:value}" \
  --output table
```

Ignore `*-reserved-count` / `*-reservable` rows — they default to 1000000000 for every family and are ceilings on
*capacity reservations*, not launchable quota. The plain `-count` limits are the ones that gate a node pool.

#### Does the shape actually exist here, and is there capacity?

Quota is only half the battle — an approved limit still fails to launch if the region has no free hosts. The
**capacity report** answers both questions, and unlike the shape APIs it works with zero quota:

`scripts/check-gpu-capacity.sh` wraps this and sweeps every AD in a region for you:

```bash
./scripts/check-gpu-capacity.sh us-phoenix-1
```

```text
SHAPE                  AVAILABILITY DOMAIN        STATUS
VM.GPU.A10.1           PHX-AD-1                   AVAILABLE
VM.GPU.A10.2           PHX-AD-1                   OUT_OF_HOST_CAPACITY
VM.GPU.L40S.1          PHX-AD-1                   HARDWARE_NOT_SUPPORTED
```

Pass shapes explicitly to check others, and no region to use the one in your OCI profile:

```bash
./scripts/check-gpu-capacity.sh us-ashburn-1 VM.GPU.A10.1 VM.GPU.L40S.1 VM.GPU.H100.1
```

The underlying call, if you would rather run it by hand:

```bash
echo '[{"instanceShape":"VM.GPU.A10.1"}]' > /tmp/shapes.json
oci compute compute-capacity-report create --compartment-id <tenancy-ocid> \
  --availability-domain "<AD-name>" --shape-availabilities file:///tmp/shapes.json \
  --query 'data."shape-availabilities"[].["instance-shape","availability-status"]' --output table
```

Three statuses, three different problems:

| Status | Meaning | What to do |
| --- | --- | --- |
| `AVAILABLE` | shape exists here and has free hosts | request the service limit for this region |
| `OUT_OF_HOST_CAPACITY` | shape is offered here, but full right now | try another AD, or another region |
| `HARDWARE_NOT_SUPPORTED` | shape is not stocked in this AD at all | use a different shape or region |

An unrecognized shape name makes the **whole call** return `NotAuthorizedOrNotFound` (404) rather than a per-shape
status — so a 404 means you mistyped the shape, and any status at all means the name is real. (That is why the
script queries one shape per call: a single bad name would otherwise hide every valid result.)
**Service limits are per region**, so an approval in one region does not carry to another — check capacity *before*
filing the limit request, or you may get quota in a region with no free hosts.

Once a limit goes above 0, the shape and its specs appear here:

```bash
oci compute shape list --compartment-id <compartment-ocid> --all \
  --query "data[?contains(shape,'GPU')].{shape:shape,ocpus:ocpus,mem_gb:\"memory-in-gbs\",gpus:gpus,gpu:\"gpu-description\"}" \
  --output table
```

</details>

---

## 🧹 Destroy

```bash
terraform destroy
```

A full teardown is `Destroy complete! Resources: 29 destroyed.` in CPU mode and `31 destroyed` in GPU mode (~10 min).
The block volumes behind the PVCs (model cache, Prometheus, Grafana) are deleted with the stack.

Helm prints a warning that the cert-manager CRDs were kept by their resource policy — harmless, the cluster
is gone with them.

If destroy hangs on the VCN, a load balancer or block volume created by Kubernetes is still attached:
delete the `ingress-nginx` service / PVCs first (`terraform destroy -target=helm_release.vllm_stack -target=helm_release.kube_prometheus_stack -target=helm_release.nginx_ingress`), then run destroy again.

---

## 🔭 Not in this version

<details><summary><b>Known gaps and what is planned 👇🏼</b></summary>
<br>

- **Private API endpoint.** Not just a flag: Terraform's own helm/kubernetes providers must reach the API, so it needs an OCI Bastion port-forwarding session and a two-phase apply. Planned as an opt-in; until then, lock the public endpoint to your IP with `api_allowed_cidr`.
- **GPU scale-to-zero** (`gpu_node_min = 0`) is not validated.
- **ingress-nginx** is used for consistency with the other stacks in this repo, but the upstream project has been retired; a Gateway API variant is the natural next step.

</details>

---

## 📚 Additional Resources

- vLLM Production Stack: [https://github.com/vllm-project/production-stack](https://github.com/vllm-project/production-stack)
- OCI Kubernetes Engine (OKE): [https://docs.oracle.com/iaas/Content/ContEng/home.htm](https://docs.oracle.com/iaas/Content/ContEng/home.htm)
- Running Applications on GPU-based Nodes: [https://docs.oracle.com/iaas/Content/ContEng/Tasks/contengrunninggpunodes.htm](https://docs.oracle.com/iaas/Content/ContEng/Tasks/contengrunninggpunodes.htm)
- OCI Compute shapes reference: [https://docs.oracle.com/iaas/Content/Compute/References/computeshapes.htm](https://docs.oracle.com/iaas/Content/Compute/References/computeshapes.htm)
- OCI Terraform provider: [https://registry.terraform.io/providers/oracle/oci/latest/docs](https://registry.terraform.io/providers/oracle/oci/latest/docs)
- OKE cluster add-ons: [https://docs.oracle.com/iaas/Content/ContEng/Tasks/contengconfiguringclusteraddons.htm](https://docs.oracle.com/iaas/Content/ContEng/Tasks/contengconfiguringclusteraddons.htm)
- vLLM Docs: [https://docs.vllm.ai/](https://docs.vllm.ai/)

<!-- markdownlint-disable MD051 MD036 MD056 -->
