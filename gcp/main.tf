resource "restful_operation" "cake_hosted_hostname" {
  count = var.install_key == null ? 0 : 1

  method = "GET"
  path   = "/api/install/hostname"
}

locals {
  cake_agents_default_chart_version = "0.17.1-alpha.3"
  cake_agents_chart_version         = var.cake_agents_chart_version == null ? local.cake_agents_default_chart_version : trimspace(var.cake_agents_chart_version) == "" ? local.cake_agents_default_chart_version : var.cake_agents_chart_version
  hostname                          = nonsensitive(var.install_key == null ? var.hostname : restful_operation.cake_hosted_hostname[0].output.hostname)
}

# Cake-hosted DNS flow: Certificate Manager DNS-01. Issuance needs no load
# balancer and no hostname A record -- only the validation CNAME below, which
# Cake's DNS API creates in its zone (the record name is a subdomain of the
# instance hostname; the value is Google's fixed delegation target,
# <id>.1.authorize.certificatemanager.goog). The terraform create returns once
# provisioning starts (typically ACTIVE within minutes, verified end-to-end);
# the Gateway's LB serves TLS from the moment the certificate is ACTIVE, in
# parallel with the rest of the bring-up. Renewals re-use the same DNS
# authorization, so the validation record must stay in place.

resource "google_certificate_manager_dns_authorization" "cake_hosted" {
  count = var.install_key == null ? 0 : 1

  name     = "${var.name}-cake-agents"
  location = "global"
  project  = var.project_id
  domain   = local.hostname
}

resource "restful_operation" "cake_hosted_validation_records" {
  count = var.install_key == null ? 0 : 1

  method = "PUT"
  path   = "/api/install/validation-records"

  body = {
    records = [
      {
        name  = google_certificate_manager_dns_authorization.cake_hosted[0].dns_resource_record[0].name
        value = google_certificate_manager_dns_authorization.cake_hosted[0].dns_resource_record[0].data
      }
    ]
  }
}

resource "google_certificate_manager_certificate" "cake_hosted" {
  count = var.install_key == null ? 0 : 1

  name     = "${var.name}-cake-agents"
  location = "global"
  project  = var.project_id

  managed {
    dns_authorizations = [google_certificate_manager_dns_authorization.cake_hosted[0].id]
    domains            = [local.hostname]
  }

  depends_on = [restful_operation.cake_hosted_validation_records]
}

# The global Gateway attaches Certificate Manager certificates through a
# certificate map (the networking.gke.io/certmap Gateway annotation, rendered
# by the chart from gkeGateway.certificateMapName); the map entry binds the
# hostname to the certificate.

resource "google_certificate_manager_certificate_map" "cake_hosted" {
  count = var.install_key == null ? 0 : 1

  name    = "${var.name}-cake-agents"
  project = var.project_id
}

resource "google_certificate_manager_certificate_map_entry" "cake_hosted" {
  count = var.install_key == null ? 0 : 1

  name         = "${var.name}-cake-agents"
  project      = var.project_id
  map          = google_certificate_manager_certificate_map.cake_hosted[0].id
  hostname     = local.hostname
  certificates = [google_certificate_manager_certificate.cake_hosted[0].id]
}

resource "restful_operation" "cake_hosted_managed_dns" {
  count = var.install_key == null ? 0 : 1

  method = "PUT"
  path   = "/api/install/managed-dns-records"

  body = {
    target = module.cluster.lb_ip
  }
}

locals {
  zone_id          = var.zone_id
  certificate_name = var.certificate_name
  # Cake-hosted DNS flow: the Gateway attaches the Certificate Manager
  # certificate through this map (certmap annotation); the bring-your-own
  # flows pass certificate_name instead and this is null.
  certificate_map_name = var.install_key == null ? null : google_certificate_manager_certificate_map.cake_hosted[0].name
}

module "cluster" {
  source = "./modules/cluster"

  name       = var.name
  project_id = var.project_id
  region     = var.region
  hostname   = local.hostname

  cake_console_url = var.cake_console_url

  zone_id              = local.zone_id
  certificate_name     = local.certificate_name
  certificate_map_name = local.certificate_map_name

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
