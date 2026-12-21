# Copyright (c) 2022 Oracle and/or its affiliates. All rights reserved.
# Licensed under the Universal Permissive License v 1.0 as shown at http://oss.oracle.com/licenses/upl.

# Gets supported Kubernetes versions for the control plane
data "oci_containerengine_cluster_option" "oke" {
  cluster_option_id = "all"
}

# Gets kubeconfig (used for the cluster CA certificate)
data "oci_containerengine_cluster_kube_config" "oke" {
  cluster_id = oci_containerengine_cluster.oke_cluster.id
}
