output "cluster_name" {
  value = module.cake_agents.cluster_name
}

output "cake_agents_url" {
  value = "https://${module.cake_agents.hostname}"
}

output "node_service_account_email" {
  value = module.cake_agents.node_service_account_email
}
