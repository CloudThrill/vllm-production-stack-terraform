# Provenance of the vendored modules

Everything under `modules/` is vendored. `terraform init` pulls **no** external
module source, so nothing here can change under you between runs.

## Why vendored and not pinned

The upstream these came from, `oracle-quickstart/terraform-oci-oke-quickstart`,
is **archived**. A pinned ref against an archived repository receives no fixes,
while still carrying the risks of a remote module source:

- `.terraform.lock.hcl` records **providers only**. Modules get no lock entry and
  no integrity hash, so a moved tag or a rewritten branch silently substitutes
  code with no checksum failure.
- A rebased, renamed or deleted upstream breaks `init` in a fresh checkout.

So vendoring here is not a style preference — with the upstream archived there is
no maintained counterparty to pin to. The only live alternative,
`oracle-terraform-modules/terraform-oci-oke`, is a different and much larger
module; adopting it would be a rewrite, not a pin.

## Source

| | |
| --- | --- |
| Upstream | `oracle-quickstart/terraform-oci-oke-quickstart` (archived by Oracle) |
| Forked via | `brokedba/terraform-examples`, path `terraform-provider-oci/oke-quickstartz` |
| Upstream commit | _not recorded at vendoring time — fill in if it can be recovered_ |
| Licence | UPL 1.0. Oracle copyright headers (2021–2023) left intact in every file. |

The only version marker in the tree is `oke-node-pool/main.tf:5`
(`# File Version: 0.7.1`). That is a per-file tag Oracle maintained upstream, not
a version of this vendored set, and it is stale — the file has since been
substantially rewritten. Do not cite it as the vendored version.

## What is stock and what is not

| Module | `.tf` files | Lines | State |
| --- | --- | --- | --- |
| `oci-networking/` | 22 | 756 | **Stock.** Five submodules (`vcn`, `subnet`, `gateway`, `route_table`, `security_list`) wrapping the matching `oci_core_*` resources. |
| `oke-node-pool/` | 5 | 373 | **Largely rewritten.** See below. |
| `oke/` | 5 | 145 | **Trimmed.** Marked in `oke/main.tf:4`. |
| `oci-policies/` | 4 | 133 | **Stock.** Kept because the cluster autoscaler needs the dynamic group. |
| | **36** | **1407** | |

`oci-networking/` has **no root module**. The five submodules are generic
primitives, called directly from the stack's own `network.tf` (554 lines), which
is where the whole topology lives — subnet layout, the HTTP-01 port 80 rule, the
load balancer health-check rule on 10256, and `api_allowed_cidr` on 6443. None of
that opinion is inside `modules/`.

### Local changes worth knowing about

| Where | Change |
| --- | --- |
| `oke/main.tf` | Always creates a new cluster (no "existing cluster" branch); public Kubernetes API endpoint only (the Resource Manager private-endpoint path is gone); no Vault/KMS, image policy or tiller/PSP flags. |
| `oke-node-pool/main.tf` | Node image is selected from the images OKE itself publishes for the cluster's Kubernetes version and shape family (GPU / ARM / x86), falling back to the newest compatible platform image. No image version to maintain by hand. |
| `oke-node-pool/main.tf` | `lifecycle.ignore_changes` on `node_config_details.0.size` and `node_source_details.0.image_id`, so the autoscaler owns pool size after creation and an Oracle image refresh does not recycle the pool. |
| `oke-node-pool/datasources.tf` | Node cloud-init runs the standard OKE init script and then `oci-growfs`, so a boot volume larger than the image default (200 GB on GPU nodes) is actually usable. |

## What was trimmed from the fork

| Removed | Reason |
| ------- | ------ |
| Private Kubernetes API endpoint (OCI Resource Manager private endpoint) | It never worked reliably from a laptop. This stack is **public API endpoint only**; restrict it with `api_allowed_cidr`. |
| `cluster-tools` module (standalone Prometheus/Grafana, Keycloak, Jaeger, Redis, Postgres, Verrazzano) | Replaced by the same `kube-prometheus-stack` + cert-manager layer as every other provider in this repo. It was also pinned to the Helm provider v2 syntax. |
| `oke-cluster-autoscaler` module (hand-rolled deployment) | Its image map stopped at Kubernetes 1.30, so it silently disabled itself on current OKE versions. Replaced by the **OKE Cluster Autoscaler add-on**, which Oracle keeps in sync with the cluster version. Same min/max knobs as the other stacks. |
| `oci-vault-kms` module | Customer-managed keys are not needed here; Oracle-managed encryption is used. |
| "Existing cluster / existing VCN / new compartment" branches, VCN-native pod networking, IPv6, extra subnets | Edge cases. One topology only: public API, private workers behind NAT, public load balancer, Flannel. |
| `schema.yaml` (Resource Manager UI) | Local Terraform only. |

Kept from the fork: the `oci-policies` module (dynamic group + compartment policies for the worker nodes), because the autoscaler needs it.

Added on top: a GPU node pool, automatic node image selection, the OKE **NVIDIA GPU plugin** and **Cluster Autoscaler** add-ons, security rules for HTTP-01 (port 80) and load balancer health checks (10256), and a kubeconfig that honours your OCI CLI profile.

## Keeping it current

With the upstream archived, there are no upstream commits to track. The thing
that can actually break this code is the **OCI provider**, so that is what to
check on every bump.

| | Constraint |
| --- | --- |
| `oracle/oci` in `modules/*` | `>= 6` (raised from Oracle's original `~> 4, < 5`) |
| `oracle/oci` at the stack root | `~> 9.15` — the effective constraint |
| `hashicorp/cloudinit` in `oke-node-pool` | `~> 2.3` |

`terraform validate` checks every argument name and type against the real provider
schema, so an argument a newer provider removed fails there rather than at apply.
After changing any provider version:

```
terraform init -upgrade && terraform validate && terraform test
```

Green `validate` plus the mocked suite in `tests/` is the evidence that the
vendored resources are still valid for the provider in the lock file.
