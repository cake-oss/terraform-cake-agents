# Private-path self link for Cloud SQL: the GCP equivalent of the AWS module's
# RDS-in-VPC. The subnet carries private_ip_google_access (set at VPC creation),
# so Cloud SQL is reachable from the cluster over the VPC with no public IP.
locals {
  # Cloud SQL's private path targets the NETWORK (the provider requires
  # projects/.../global/networks/...), not the subnet.
  database_private_network = data.google_compute_network.this.self_link
}

# New Cloud SQL (new network architecture) requires a "private services
# connection" on the network: a VPC peering to Google's service producer
# network. The console does this automatically for new projects; Terraform
# must create the peering range + connection explicitly. Only created with
# the new VPC; bring-your-own-VPC callers must have this on their network
# (see README).
resource "google_compute_global_address" "sql_peering" {
  count = local.create_vpc ? 1 : 0

  name          = "google-managed-services-${var.name}-vpc"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 24
  network       = module.vpc[0].network_self_link
}

resource "google_service_networking_connection" "sql_peering" {
  count = local.create_vpc ? 1 : 0

  network                 = module.vpc[0].network_self_link
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.sql_peering[0].name]
}

resource "google_compute_network_peering_routes_config" "sql_peering" {
  count = local.create_vpc ? 1 : 0

  peering              = google_service_networking_connection.sql_peering[0].peering
  network              = module.vpc[0].network_name
  import_custom_routes = true
  export_custom_routes = true
}

module "cake_agents_db" {
  source  = "terraform-google-modules/sql-db/google//modules/postgresql"
  version = "28.3.0"

  project_id = var.project_id
  region     = var.region
  name       = "${var.name}-cake-agents"

  database_version  = "POSTGRES_17"
  edition           = "ENTERPRISE"
  tier              = var.database_multi_az ? "db-custom-2-7680" : "db-f1-micro"
  availability_type = var.database_multi_az ? "REGIONAL" : "ZONAL"
  zone              = local.primary_zone
  # GCP ignores (and doesn't persist) secondary_zone on ZONAL instances, so it
  # would show a perpetual diff; only set it in REGIONAL (multi-AZ) mode.
  secondary_zone    = var.database_multi_az ? local.secondary_zone : null

  enable_default_db   = true
  db_name             = "cake_agents"
  enable_default_user = true
  user_name           = "cake_agents"
  user_password       = random_password.cake_agents_db.result

  disk_type       = "PD_SSD"
  disk_size       = 20
  disk_autoresize = true

  deletion_protection = var.database_deletion_protection
  final_backup_config = var.database_final_snapshot ? {
    enabled        = true
    retention_days = 1
    } : {
    enabled        = false
    retention_days = 1
  }

  ip_configuration = {
    ipv4_enabled      = false
    private_network   = local.database_private_network
    ssl_mode          = "ENCRYPTED_ONLY"
  }

  depends_on = [google_service_networking_connection.sql_peering]
}

resource "kubernetes_secret_v1" "cake_agents_db_creds" {
  metadata {
    name      = "cake-agents-db-creds"
    namespace = kubernetes_namespace_v1.cake_agents.metadata[0].name
  }

  data = {
    connection_string = "postgresql://cake_agents:${urlencode(random_password.cake_agents_db.result)}@${module.cake_agents_db.private_ip_address}:5432/cake_agents?sslmode=require"
  }

  type = "Opaque"
}
