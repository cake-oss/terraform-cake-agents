output "cluster_name" {
  description = "GKE cluster name."
  value       = module.cluster.cluster_name
}

output "cluster_endpoint" {
  description = "GKE cluster API endpoint."
  value       = module.cluster.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64-encoded certificate authority data for the GKE cluster."
  value       = module.cluster.cluster_certificate_authority_data
}

output "vpc_name" {
  description = "Name of the VPC the cluster runs in."
  value       = module.cluster.vpc_name
}

output "hostname" {
  description = "Apex hostname for cake-agents."
  value       = local.hostname
}

output "lb_ip" {
  description = "IP of the external load balancer fronting cake-agents."
  value       = module.cluster.lb_ip
}

output "nameservers" {
  description = "Deprecated: nameserver delegation output from the legacy module-managed DNS flow. Always null in the install_key and bring-your-own DNS flows."
  value       = null
}

output "nameservers_bind" {
  description = "Deprecated: nameserver delegation output from the legacy module-managed DNS flow. Always null in the install_key and bring-your-own DNS flows."
  value       = null
}

output "helm_registry_url" {
  description = "oci:// registry host the cake-agents chart and images are pulled from. Used to configure the helm provider's registries entry for authenticated pulls."
  value       = module.cluster.helm_registry_url
}

output "node_service_account_email" {
  description = "Email of the GKE node service account (<name>-cake-agents-node@<project_id>.iam.gserviceaccount.com). Grant this artifactregistry.reader on Cake's kflow-artifacts project for the default direct-pull registry."
  value       = module.cluster.node_service_account_email
}
