apiVersion: v1
clusters:
- cluster:
    certificate-authority-data: ${cluster_ca}
    server: ${cluster_endpoint}
  name: ${cluster_name}
contexts:
- context:
    cluster: ${cluster_name}
    user: ${cluster_name}
  name: ${cluster_name}
current-context: ${cluster_name}
kind: Config
users:
- name: ${cluster_name}
  user:
    exec:
      apiVersion: client.authentication.k8s.io/v1beta1
      command: oci
      interactiveMode: IfAvailable
      args:
        - ce
        - cluster
        - generate-token
        - --cluster-id
        - ${cluster_id}
        - --region
        - ${region}
        - --profile
        - ${profile}
