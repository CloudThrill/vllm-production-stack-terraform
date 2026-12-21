# Copyright (c) 2022, 2023 Oracle and/or its affiliates. All rights reserved.
# Licensed under the Universal Permissive License v 1.0 as shown at http://oss.oracle.com/licenses/upl.

variable "compartment_ocid" {}
variable "vcn_id" { description = "VCN OCID to deploy OKE Cluster" }
variable "k8s_endpoint_subnet_id" { description = "Kubernetes Endpoint Subnet OCID to deploy OKE Cluster" }
variable "lb_subnet_id" { description = "Load Balancer Subnet OCID to deploy OKE Cluster" }
variable "network_cidrs" { description = "Map with at least PODS-CIDR and KUBERNETES-SERVICE-CIDR" }

variable "cni_type" {
  default     = "FLANNEL_OVERLAY"
  description = "The CNI type to use for the cluster. Valid values are: FLANNEL_OVERLAY or OCI_VCN_IP_NATIVE"

  validation {
    condition     = var.cni_type == "FLANNEL_OVERLAY" || var.cni_type == "OCI_VCN_IP_NATIVE"
    error_message = "Sorry, but OKE currently only supports FLANNEL_OVERLAY or OCI_VCN_IP_NATIVE CNI types."
  }
}
variable "cluster_type" {
  default     = "ENHANCED_CLUSTER"
  description = "The type of OKE cluster to create. Valid values are: BASIC_CLUSTER or ENHANCED_CLUSTER (cluster add-ons need ENHANCED_CLUSTER)"
}
variable "k8s_version" {
  default     = "Latest"
  description = "Kubernetes version installed on your Control Plane. 'Latest' picks the newest version OKE offers."
}

# Deployment Tags + Freeform Tags + Defined Tags
variable "cluster_tags" {
  description = "Tags to be added to the cluster resources"
}
variable "load_balancers_tags" {
  description = "Tags to be added to the load balancers resources"
}
variable "block_volumes_tags" {
  description = "Tags to be added to the block volumes resources"
}
