terraform {
  required_version = ">= 1.5"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 9.15"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.32"
    }
    helm = {
      source  = "hashicorp/helm"
      version = ">= 3.0" # v3 syntax (kubernetes = {...}), same as the Nebius / GKE / AKS stacks
    }
    kubectl = {
      source  = "gavinbunney/kubectl"
      version = ">= 1.19.0"
    }
    local = {
      source  = "hashicorp/local"
      version = ">= 2.5"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.6"
    }
  }
}

################################################################################
# OCI provider - authenticates with a profile from ~/.oci/config
# (same profile is reused by `oci ce cluster generate-token` for Kubernetes auth)
################################################################################
provider "oci" {
  tenancy_ocid        = var.tenancy_ocid
  region              = var.region
  config_file_profile = var.oci_profile

  # Oracle tag defaults stamp Oracle-Tags.CreatedBy/CreatedOn onto every resource after
  # creation. Unignored, Terraform plans to strip them; that pending change makes
  # dependent data sources unknown and cascades into needless replacements.
  ignore_defined_tags = ["Oracle-Tags.CreatedBy", "Oracle-Tags.CreatedOn"]
}

# IAM resources (dynamic group + policies for the cluster autoscaler) can only be
# written in the tenancy HOME region, which may differ from var.region.
provider "oci" {
  alias               = "home_region"
  tenancy_ocid        = var.tenancy_ocid
  region              = data.oci_identity_regions.home_region.regions[0].name
  config_file_profile = var.oci_profile

  # Oracle tag defaults stamp Oracle-Tags.CreatedBy/CreatedOn onto every resource after
  # creation. Unignored, Terraform plans to strip them; that pending change makes
  # dependent data sources unknown and cascades into needless replacements.
  ignore_defined_tags = ["Oracle-Tags.CreatedBy", "Oracle-Tags.CreatedOn"]
}

data "oci_identity_tenancy" "tenant_details" {
  tenancy_id = var.tenancy_ocid
}

data "oci_identity_regions" "home_region" {
  filter {
    name   = "key"
    values = [data.oci_identity_tenancy.tenant_details.home_region_key]
  }
}

################################################################################
# Kubernetes / Helm / kubectl providers - short-lived token from the OCI CLI
# Requires the `oci` CLI on the machine running terraform.
################################################################################
locals {
  cluster_endpoint       = module.oke.public_endpoint
  cluster_ca_certificate = base64decode(module.oke.cluster_ca_certificate)
  kube_exec_args = [
    "ce", "cluster", "generate-token",
    "--cluster-id", module.oke.oke_cluster_ocid,
    "--region", var.region,
    "--profile", var.oci_profile,
  ]
}

provider "kubernetes" {
  host                   = local.cluster_endpoint
  cluster_ca_certificate = local.cluster_ca_certificate

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "oci"
    args        = local.kube_exec_args
  }
}

provider "helm" {
  kubernetes = {
    host                   = local.cluster_endpoint
    cluster_ca_certificate = local.cluster_ca_certificate

    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "oci"
      args        = local.kube_exec_args
    }
  }
}

provider "kubectl" {
  host                   = local.cluster_endpoint
  cluster_ca_certificate = local.cluster_ca_certificate
  load_config_file       = false

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "oci"
    args        = local.kube_exec_args
  }
}
