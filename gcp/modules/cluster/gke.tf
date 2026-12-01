# GKE Standard cluster with a single autoscaling node pool. GKE's built-in
# cluster autoscaler replaces the AWS module's Karpenter: min/max node counts
# give the same "scale from a small warm pool, burst for sessions" behaviour
# without a separate autoscaler install or nodeClass.
module "gke" {
  source  = "terraform-google-modules/kubernetes-engine/google"
  version = "46.0.0"

  project_id = var.project_id
  name       = var.name
  region     = var.region
  regional   = true
  # The module resolves these to projects/.../global/networks/<name> and
  # projects/.../regions/<region>/subnetworks/<name>, so pass NAMES.
  network    = local.create_vpc ? module.vpc[0].network_name : var.vpc_name
  subnetwork = local.create_vpc ? "${var.name}-cake-agents" : var.subnetwork
  # Regional cluster: node pool spans these zones.
  zones = local.zones

  kubernetes_version = var.kubernetes_version
  release_channel    = var.release_channel
  # Gateway API (Standard channel) for the GKE Gateway controller — the
  # external HTTPS entrypoint uses Gateway + pre-shared compute SSL certs.
  gateway_api_channel = "CHANNEL_STANDARD"

  ip_range_pods     = local.pod_range_name
  ip_range_services = local.services_range_name

  node_pools = [
    {
      name            = "workload"
      machine_type    = "e2-standard-4"
      disk_size_gb    = 100
      disk_type       = "pd-balanced"
      # Cluster-wide totals (not per-zone): a regional pool spans 3 zones, and
      # per-zone min/max would multiply by 3 (min_count=2 → 6 nodes minimum).
      total_min_count = 2
      total_max_count = 6
      location_policy = "ANY"
    },
  ]
  node_pools_labels = {
    all      = {}
    workload = {}
  }

  # GCE PD CSI driver is on by default in v46 (gce_pd_csi_driver = true), so
  # the GCE Persistent Disk StorageClass exists for the session volumes.
  # The node SA gets a DETERMINISTIC name (<name>-cake-agents-node) so
  # cross-project grants can target
  # <name>-cake-agents-node@<project_id>.iam.gserviceaccount.com ahead of
  # time — notably artifactregistry.reader on Cake's upstream kflow-artifacts
  # registry, which Cake grants by hand. grant_registry_access additionally
  # binds reader in this project (used by the opt-in Artifact Registry
  # mirror), so nodes pull without an imagePullSecret either way.
  create_service_account = true
  service_account_name   = local.node_service_account_name
  grant_registry_access  = var.grant_registry_access
  registry_project_ids   = [var.project_id]

  deletion_protection = false
}
