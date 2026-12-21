# Copyright (c) 2022, Oracle and/or its affiliates. All rights reserved.
# Licensed under the Universal Permissive License v 1.0 as shown at http://oss.oracle.com/licenses/upl.
# 

terraform {
  required_version = ">= 1.5" #">= 1.1"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 6" #"~> 4, < 5"
      # https://registry.terraform.io/providers/oracle/oci/
    }
    # Used by data.cloudinit_config.nodes (datasources.tf) to package the node
    # boot script. Was previously undeclared, so Terraform inferred it with no
    # version constraint at all; ~> 2.3 keeps it on the 2.x API this code uses.
    cloudinit = {
      source  = "hashicorp/cloudinit"
      version = "~> 2.3"
      # https://registry.terraform.io/providers/hashicorp/cloudinit/
    }
  }
}