output "cluster_name" {
  description = "GKE cluster name."
  value       = module.gke.name
}

output "cluster_endpoint" {
  description = "GKE cluster API endpoint."
  value       = module.gke.endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64-encoded cluster CA certificate."
  value       = module.gke.ca_certificate
  sensitive   = true
}

output "lb_ip" {
  description = "IP of the external load balancer GKE provisions for the cake-agents Ingress. Used as the target for the apex DNS record."
  value       = local.lb_ip
}

output "vpc_name" {
  description = "Name of the VPC the cluster runs in (either the one created by this module or var.vpc_name)."
  value       = local.vpc_name
}

output "subnetwork" {
  description = "Subnet name the cluster uses."
  value       = local.create_vpc ? "${var.name}-cake-agents" : var.subnetwork
}

output "object_storage_bucket" {
  description = "Name of the S3-compatible bucket provisioned for cake-agents object storage. Null when object storage is disabled."
  value       = var.object_storage_enabled ? var.object_storage_bucket : null
}

output "helm_registry_url" {
  description = "oci:// registry host the cake-agents chart and images are pulled from. Used to configure the helm provider's registries entry for authenticated pulls (the chart lives at <helm_registry_url>/<repository>/charts)."
  value       = local.helm_registry_url
}

output "node_service_account_email" {
  description = "Email of the GKE node service account (<name>-cake-agents-node@<project_id>.iam.gserviceaccount.com). Grant this artifactregistry.reader on Cake's kflow-artifacts project for the default direct-pull registry."
  value       = module.gke.service_account
}
