# OKE cluster submodule (trimmed)

Vendored from my [terraform-oci-oke-quickstart fork](https://github.com/brokedba/terraform-examples/tree/master/terraform-provider-oci/oke-quickstartz)
(originally `oracle-quickstart/terraform-oci-oke-quickstart`, now archived) and trimmed for the vLLM production stack.

What it does: creates one **enhanced** OKE cluster with a **public** Kubernetes API endpoint and Flannel pod networking.

What was removed on purpose: private endpoint through an OCI Resource Manager private endpoint, "existing cluster" mode,
OCI Vault/KMS encryption wiring, image policy, and the legacy tiller / pod-security-policy flags.

```hcl
module "oke" {
  source = "./modules/oke"

  compartment_ocid       = var.compartment_ocid
  vcn_id                 = module.vcn.vcn_id
  network_cidrs          = local.network_cidrs
  k8s_endpoint_subnet_id = module.subnets["oke_k8s_endpoint_subnet"].subnet_id
  lb_subnet_id           = module.subnets["oke_lb_subnet"].subnet_id
  k8s_version            = var.k8s_version

  cluster_tags        = local.oci_tag_values
  load_balancers_tags = local.oci_tag_values
  block_volumes_tags  = local.oci_tag_values
}
```
