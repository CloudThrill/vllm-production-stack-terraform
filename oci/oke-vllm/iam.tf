################################################################################
#  IAM for the worker nodes (from my quickstart fork's policies.tf)
#
#  Dynamic group = every instance (and cluster) in the stack compartment.
#  Policies      = what those nodes may do inside that SAME compartment:
#                  resize node pools, launch/terminate instances, attach VNICs/IPs.
#  This is what lets the Cluster Autoscaler add-on act with instance principals.
#
#  Scope: the dynamic group lives at tenancy level (OCI requirement), the policies
#  are attached to the compartment only. Nothing is granted outside the compartment.
################################################################################
module "cluster_dynamic_group" {
  source = "./modules/oci-policies"
  count  = local.create_iam ? 1 : 0

  providers = {
    oci             = oci
    oci.home_region = oci.home_region
  }

  tenancy_ocid   = var.tenancy_ocid
  oci_tag_values = local.oci_tag_values

  create_dynamic_group = true
  dynamic_group_name   = "OKE Cluster Nodes"
  dynamic_group_matching_rules = [
    "ALL {instance.compartment.id = '${var.compartment_ocid}'}",
    "ALL {resource.type = 'cluster', resource.compartment.id = '${var.compartment_ocid}'}"
  ]
}

module "cluster_compartment_policies" {
  source = "./modules/oci-policies"
  count  = local.create_iam ? 1 : 0

  providers = {
    oci             = oci
    oci.home_region = oci.home_region
  }

  tenancy_ocid     = var.tenancy_ocid
  compartment_ocid = var.compartment_ocid
  oci_tag_values   = local.oci_tag_values

  create_policy = true
  policy_name   = "OKE Cluster Compartment Policies"
  policy_statements = [
    "Allow dynamic-group ${local.dynamic_group_name} to manage cluster-node-pools in compartment id ${var.compartment_ocid}",
    "Allow dynamic-group ${local.dynamic_group_name} to manage instance-family in compartment id ${var.compartment_ocid}",
    "Allow dynamic-group ${local.dynamic_group_name} to use subnets in compartment id ${var.compartment_ocid}",
    "Allow dynamic-group ${local.dynamic_group_name} to read virtual-network-family in compartment id ${var.compartment_ocid}",
    "Allow dynamic-group ${local.dynamic_group_name} to use vnics in compartment id ${var.compartment_ocid}",
    "Allow dynamic-group ${local.dynamic_group_name} to inspect compartments in compartment id ${var.compartment_ocid}",
    "Allow dynamic-group ${local.dynamic_group_name} to use network-security-groups in compartment id ${var.compartment_ocid}",
    "Allow dynamic-group ${local.dynamic_group_name} to use private-ips in compartment id ${var.compartment_ocid}",
    "Allow dynamic-group ${local.dynamic_group_name} to manage public-ips in compartment id ${var.compartment_ocid}"
  ]
}

locals {
  create_iam         = var.enable_cluster_autoscaler && var.create_iam_policies
  dynamic_group_name = local.create_iam ? module.cluster_dynamic_group[0].dynamic_group_name : var.existing_dynamic_group_name
}
