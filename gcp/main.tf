resource "restful_operation" "cake_hosted_hostname" {
  count = var.install_key == null ? 0 : 1

  method = "GET"
  path   = "/api/install/hostname"
}

locals {
  cake_agents_default_chart_version = "0.17.1-alpha.2"
  cake_agents_chart_version         = var.cake_agents_chart_version == null ? local.cake_agents_default_chart_version : trimspace(var.cake_agents_chart_version) == "" ? local.cake_agents_default_chart_version : var.cake_agents_chart_version
  hostname                          = nonsensitive(var.install_key == null ? var.hostname : restful_operation.cake_hosted_hostname[0].output.hostname)
}

resource "restful_operation" "cake_hosted_managed_dns" {
  count = var.install_key == null ? 0 : 1

  method = "PUT"
  path   = "/api/install/managed-dns-records"

  body = {
    target = module.cluster.lb_ip
  }

  depends_on = [module.cluster]
}

locals {
  zone_id          = var.zone_id
  certificate_name = var.certificate_name
}

module "cluster" {
  source = "./modules/cluster"

  name       = var.name
  project_id = var.project_id
  region     = var.region
  hostname   = local.hostname

  cake_console_url = var.cake_console_url

  zone_id          = local.zone_id
  certificate_name = local.certificate_name
  install_key      = var.install_key

  vpc_cidr   = var.vpc_cidr
  vpc_name   = var.vpc_name
  subnetwork = var.subnetwork

  kubernetes_version = var.kubernetes_version
  release_channel    = var.release_channel

  enable_artifact_registry     = var.enable_artifact_registry
  registry                     = var.registry
  image_registry               = var.image_registry
  grant_registry_access        = var.grant_registry_access
  artifact_registry_repository = var.artifact_registry_repository

  cake_agents_chart_version = local.cake_agents_chart_version
  cake_agents_image_tag     = var.cake_agents_image_tag

  database_multi_az            = var.database_multi_az
  database_deletion_protection = var.database_deletion_protection
  database_final_snapshot      = var.database_final_snapshot

  object_storage_enabled     = var.object_storage_enabled
  object_storage_bucket      = var.object_storage_bucket
  object_storage_region      = var.object_storage_region
  object_storage_endpoint    = var.object_storage_endpoint
  object_storage_prefix      = var.object_storage_prefix
  object_storage_credentials = var.object_storage_credentials

  extra_hosts = var.extra_hosts
  extra_env   = var.extra_env

  password_auth_enabled = var.password_auth_enabled

  oidc  = var.oidc
  slack = var.slack
}
