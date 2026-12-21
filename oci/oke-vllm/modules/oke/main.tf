# Copyright (c) 2022, 2023 Oracle and/or its affiliates. All rights reserved.
# Licensed under the Universal Permissive License v 1.0 as shown at http://oss.oracle.com/licenses/upl.
#
# Trimmed by @CloudThrill for the vLLM production stack:
#   - always creates a new cluster (no "existent cluster" branch)
#   - PUBLIC Kubernetes API endpoint only (the ORM private-endpoint path was removed)
#   - no OCI Vault / KMS wiring, no image policy, no tiller / PSP legacy flags

resource "oci_containerengine_cluster" "oke_cluster" {
  compartment_id     = var.compartment_ocid
  kubernetes_version = local.deployed_k8s_version
  name               = "${local.app_name} (${local.deploy_id})"
  vcn_id             = var.vcn_id
  type               = var.cluster_type
  freeform_tags      = var.cluster_tags.freeformTags
  defined_tags       = var.cluster_tags.definedTags

  endpoint_config {
    is_public_ip_enabled = true
    subnet_id            = var.k8s_endpoint_subnet_id
    nsg_ids              = []
  }

  options {
    service_lb_subnet_ids = [var.lb_subnet_id]

    add_ons {
      is_kubernetes_dashboard_enabled = false
    }
    kubernetes_network_config {
      services_cidr = lookup(var.network_cidrs, "KUBERNETES-SERVICE-CIDR")
      pods_cidr     = lookup(var.network_cidrs, "PODS-CIDR")
    }
    persistent_volume_config {
      freeform_tags = var.block_volumes_tags.freeformTags
    }
    service_lb_config {
      freeform_tags = var.load_balancers_tags.freeformTags
    }
  }

  cluster_pod_network_options {
    cni_type = var.cni_type
  }

  lifecycle {
    ignore_changes = [freeform_tags, defined_tags, kubernetes_version, id]
  }
}

locals {
  cluster_k8s_latest_version = reverse(sort(data.oci_containerengine_cluster_option.oke.kubernetes_versions))[0]
  deployed_k8s_version       = (var.k8s_version == "Latest") ? local.cluster_k8s_latest_version : var.k8s_version

  app_name  = var.cluster_tags.freeformTags.AppName
  deploy_id = var.cluster_tags.freeformTags.DeploymentID
}
