data "google_compute_zones" "available" {
  project = var.project_id
  region  = var.region
}

locals {
  create_vpc = var.vpc_name == null

  # A GKE regional cluster runs from one regional subnet across its zones. We
  # pick the first three available zones for node placement and Cloud SQL's
  # location preference.
  zones = slice(data.google_compute_zones.available.names, 0, 3)

  # network_name is the literal "${var.name}-vpc" (see networking.tf).
  vpc_name = local.create_vpc ? "${var.name}-vpc" : var.vpc_name

  pod_range_name      = "gke-pods"
  services_range_name = "gke-services"
  # The VPC CIDR is split into four equal slices: the subnet's primary range
  # (node IPs + Cloud SQL's private IP), the GKE pods alias range, the GKE
  # services alias range, and a spare. Secondary (alias) ranges may not
  # overlap the subnet's primary, so the primary gets its own slice.
  subnet_primary_cidr = var.vpc_cidr == null ? null : cidrsubnet(var.vpc_cidr, 2, 0)
  pod_range_cidr      = var.vpc_cidr == null ? null : cidrsubnet(var.vpc_cidr, 2, 1)
  services_range_cidr = var.vpc_cidr == null ? null : cidrsubnet(var.vpc_cidr, 2, 2)

  # Helm and the GKE nodes pull the chart and images from here. By default
  # the chart comes from Cake's PUBLIC ECR (var.registry =
  # oci://public.ecr.aws/kflow/charts, anonymous pull) and the images from
  # Cake's Artifact Registry (var.image_registry =
  # us-central1-docker.pkg.dev/kflow-artifacts): images resolve to
  # <image_registry>/cake-agents/<component>, and the node SA needs
  # artifactregistry.reader on kflow-artifacts. With the opt-in mirror
  # (enable_artifact_registry) both come from the project's own AR docker
  # repo, same single-registry layout (images at the repo root path, chart
  # under /charts).
  #   image_registry    = host[/project[/repo]] (chart builds <image_registry>/cake-agents/<component>:<tag>)
  #   chart_registry    = oci:// chart URL for the helm_release
  #   helm_registry_url = oci:// bare HOST for the helm provider's registries
  #                       (helm matches credentials by hostname)
  mirror_enabled         = var.enable_artifact_registry
  mirror_host            = local.mirror_enabled ? "${var.region}-docker.pkg.dev/${var.project_id}/${local.registry_repository_id}" : ""
  registry_repository_id = coalesce(var.artifact_registry_repository, substr("${var.name}-cake-agents", 0, 40))
  image_registry         = local.mirror_enabled ? local.mirror_host : var.image_registry
  chart_registry         = local.mirror_enabled ? "oci://${local.mirror_host}/charts" : var.registry
  helm_registry_url      = local.mirror_enabled ? "oci://${var.region}-docker.pkg.dev" : "oci://${element(split("/", trimprefix(var.registry, "oci://")), 0)}"

  # Deterministic node service-account name so upstream-registry grants can
  # target <name>-cake-agents-node@<project>.iam.gserviceaccount.com ahead of
  # time (Google caps account_id at 30 characters).
  node_service_account_name = substr("${var.name}-cake-agents-node", 0, 30)

  # GKE requires a zone for Cloud SQL's location preference.
  primary_zone   = local.zones[0]
  secondary_zone = local.zones[1 % length(local.zones)]
}
