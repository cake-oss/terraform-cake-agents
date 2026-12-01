# New VPC + one regional subnet (a GKE regional cluster spans its zones from a
# single regional subnet) with the GKE pods/services alias ranges. Skipped when
# bringing your own VPC. The subnet's private_ip_google_access gives Cloud SQL
# a private path into the VPC (the GCP equivalent of RDS-in-VPC on AWS).
module "vpc" {
  count = local.create_vpc ? 1 : 0

  source  = "terraform-google-modules/network/google"
  version = "18.3.1"

  project_id              = var.project_id
  network_name            = "${var.name}-vpc"
  auto_create_subnetworks = false
  routing_mode            = "GLOBAL"

  subnets = [
    {
      subnet_name           = "${var.name}-cake-agents"
      subnet_region         = var.region
      subnet_ip             = local.subnet_primary_cidr
      subnet_private_access = "true"
    },
  ]

  secondary_ranges = {
    "${var.name}-cake-agents" = [
      {
        range_name    = local.pod_range_name
        ip_cidr_range = local.pod_range_cidr
      },
      {
        range_name    = local.services_range_name
        ip_cidr_range = local.services_range_cidr
      },
    ]
  }
}

data "google_compute_network" "this" {
  project = var.project_id
  name    = local.create_vpc ? module.vpc[0].network_name : var.vpc_name
}

data "google_compute_subnetwork" "this" {
  count = local.create_vpc ? 0 : 1

  project = var.project_id
  name    = local.create_vpc ? null : var.subnetwork
  region  = var.region
}
