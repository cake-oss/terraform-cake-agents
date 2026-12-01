variable "name" {
  type        = string
  description = "Cluster name. Used for the GKE cluster, VPC (when created), and other resource names."
}

variable "project_id" {
  type        = string
  description = "GCP project ID to deploy into."
}

variable "region" {
  type        = string
  description = "GCP region to deploy into."
}

variable "hostname" {
  type        = string
  description = "Apex hostname for the cake-agents Gateway (e.g. agents.example.com)."
}

variable "cake_console_url" {
  type        = string
  description = "Cake Console base URL passed to the cake-agents control plane as the CAKE_CONSOLE_URL environment variable."
  default     = "https://console.cake.ai"
}

variable "certificate_name" {
  type        = string
  description = "Name of an existing GCP SSL certificate covering hostname, referenced by the Gateway via pre-shared-certs. Use a Google-managed certificate (gcloud compute ssl-certificates create --domains): it renews automatically as long as hostname resolves to a Google LB in this project. Bring-your-own DNS flows; null in the Cake-hosted DNS flow, which passes certificate_map_name instead."
  nullable    = true
}

variable "certificate_map_name" {
  type        = string
  description = "Name of a Certificate Manager certificate map covering hostname, attached to the Gateway via the networking.gke.io/certmap annotation. Cake-hosted DNS flow: the root module issues a DNS-01 Certificate Manager certificate through Cake's validation-record API. Null in the bring-your-own flows, which pass certificate_name instead."
  nullable    = true

  validation {
    condition     = (var.certificate_name == null) != (var.certificate_map_name == null)
    error_message = "Set exactly one of certificate_name (pre-shared SSL certificate) or certificate_map_name (Certificate Manager map)."
  }
}

variable "zone_id" {
  type        = string
  description = "ID of the Cloud DNS managed zone for hostname, optional in the bring-your-own flow. When set, an A record at the apex is created pointing to the external load balancer; when null, you must point the hostname at the external load balancer yourself (e.g. an A record in the parent zone)."
  default     = null
}

variable "vpc_cidr" {
  type        = string
  description = "CIDR block for a new VPC dedicated to this cluster. The GKE alias ranges (gke-pods, gke-services) are derived from this CIDR. Mutually exclusive with vpc_name."
  default     = null
}

variable "vpc_name" {
  type        = string
  description = "Name of an existing VPC to deploy into. The subnet must be supplied via subnetwork. Mutually exclusive with vpc_cidr."
  default     = null

  validation {
    condition     = (var.vpc_cidr == null) != (var.vpc_name == null)
    error_message = "Set exactly one of vpc_cidr (create a new VPC) or vpc_name (bring your own VPC)."
  }
}

variable "subnetwork" {
  type        = string
  description = "Name of an existing regional subnet (in var.region) to deploy into, when bringing your own VPC. It must carry the GKE alias ranges named gke-pods and gke-services."
  default     = null

  validation {
    condition     = var.vpc_name == null || var.subnetwork != null
    error_message = "Provide subnetwork when using vpc_name (bring your own VPC)."
  }
}

variable "kubernetes_version" {
  type        = string
  description = "GKE Kubernetes version. 'latest' uses the newest in the region."
  default     = "latest"
}

variable "release_channel" {
  type        = string
  description = "GKE release channel."
  default     = "REGULAR"
}

variable "grant_registry_access" {
  type        = bool
  description = "Grant the cluster node service account storage.objectViewer + artifactregistry.reader so GKE nodes can pull the cake-agents images from the Artifact Registry."
  default     = true
}

variable "enable_artifact_registry" {
  type        = bool
  description = "Opt-in: create an Artifact Registry docker repository in this project and pull the chart/images from it, instead of the default direct pulls from Cake's registry (var.registry). Requires a one-time out-of-band mirror from the upstream Cake ECR (see README)."
  default     = false
}

variable "registry" {
  type        = string
  description = "OCI chart URL for the cake-agents Helm chart. Defaults to Cake's public chart registry (oci://public.ecr.aws/kflow/charts) — no auth needed. Ignored when enable_artifact_registry is true."
  default     = "oci://public.ecr.aws/kflow/charts"
}

variable "image_registry" {
  type        = string
  description = "Registry hosting the cake-agents container images; they resolve to <image_registry>/cake-agents/<component>:<tag>. Defaults to Cake's Artifact Registry (us-central1-docker.pkg.dev/kflow-artifacts): grant the node SA (<name>-cake-agents-node@<project_id>.iam.gserviceaccount.com, see the node_service_account_email output) roles/artifactregistry.reader on the kflow-artifacts project so GKE nodes can pull. Ignored when enable_artifact_registry is true."
  default     = "us-central1-docker.pkg.dev/kflow-artifacts"
}

variable "artifact_registry_repository" {
  type        = string
  description = "ID of the Artifact Registry docker repository. When null, generated from name."
  default     = null
}

variable "cake_agents_chart_version" {
  type        = string
  description = "Resolved version of the cake-agents Helm chart to deploy."
  nullable    = false

  validation {
    condition     = trimspace(var.cake_agents_chart_version) != ""
    error_message = "cake_agents_chart_version must not be empty."
  }
}

variable "cake_agents_image_tag" {
  type        = string
  description = "Override for the cake-agents container image tag. When null, the image tag defaults to cake_agents_chart_version."
  default     = null
}

variable "database_multi_az" {
  type        = bool
  description = "Provision Cloud SQL in REGIONAL (multi-zone) mode."
  default     = false
}

variable "database_deletion_protection" {
  type        = bool
  description = "Set deletion_protection on the Cloud SQL instance."
  default     = false
}

variable "database_final_snapshot" {
  type        = bool
  description = "Take a final backup when the Cloud SQL instance is destroyed."
  default     = false
}

variable "object_storage_enabled" {
  type        = bool
  description = "Configure the cake-agents chart to use an external S3-compatible object store. The chart uses the AWS SDK, so a GCS bucket is not supported."
  default     = false
}

variable "object_storage_bucket" {
  type        = string
  description = "Name of the S3-compatible bucket for cake-agents object storage."
  default     = null
}

variable "object_storage_region" {
  type        = string
  description = "Region of the S3-compatible bucket."
  default     = null
}

variable "object_storage_endpoint" {
  type        = string
  description = "Optional S3-compatible endpoint override."
  default     = null
}

variable "object_storage_prefix" {
  type        = string
  description = "Prefix inside the bucket used by cake-agents."
  default     = "sessions"
}

variable "object_storage_credentials" {
  type = object({
    access_key_id     = string
    secret_access_key = string
  })
  description = "AWS access key/secret pair written to a Kubernetes secret and supplied to the control plane."
  default     = null
  sensitive   = true
}

variable "extra_hosts" {
  type        = list(string)
  description = "Additional entries appended to the cake-agents controlPlane.extraHosts. The OIDC issuer host is added automatically."
  default     = []
}

variable "extra_env" {
  type = list(object({
    name  = string
    value = string
  }))
  description = "Additional env vars appended to the cake-agents controlPlane.deployment.extraEnv."
  default     = []
}

variable "password_auth_enabled" {
  type        = bool
  description = "Set to true to enable email/password authentication in addition to OIDC."
  default     = true
}

variable "oidc" {
  type = object({
    provider_id   = string
    domain        = string
    issuer        = string
    client_id     = string
    public_client = bool
    client_secret = optional(string)
    scopes        = optional(list(string))
  })
  description = "Optional OIDC configuration for the cake-agents Helm chart. When null, no OIDC block is passed."
  default     = null
  sensitive   = true
}

variable "slack" {
  type = object({
    signing_secret = string
    bot_token      = string
  })
  description = "Optional Slack secret configuration for the cake-agents Helm chart. When null, no Slack secret is passed."
  default     = null
  sensitive   = true
}
