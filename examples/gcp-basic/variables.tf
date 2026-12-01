variable "name" {
  type        = string
  description = "Cluster name. Used to name the GKE cluster and tag the supporting GCP resources (VPC, subnet, IAM, etc.), so pick something that identifies this deployment within your GCP project — e.g. \"cake-agents\" or \"cake-agents-prod\". Lowercase alphanumeric and hyphens."
}

variable "project_id" {
  type        = string
  description = "GCP project ID to deploy into."
}

variable "region" {
  type        = string
  description = "GCP region to deploy into (e.g. us-central1). All resources are created in this region, so use one close to your users where GKE and Cloud SQL are available."
  default     = "us-central1"
}

variable "hostname" {
  type        = string
  description = "Apex hostname the cake-agents UI/API is served from (e.g. agents.example.com). Optional when install_key is set, in which case hostname is discovered from Cake Console."
  default     = null

  validation {
    condition     = var.install_key != null || var.hostname != null
    error_message = "Set hostname when install_key is null. When install_key is set, hostname is looked up automatically."
  }
}

variable "install_key" {
  type        = string
  description = "Install key for Cake-hosted DNS automation. Required when zone_id/certificate_name are unset."
  default     = null
  sensitive   = true
}

variable "cake_console_url" {
  type        = string
  description = "Cake Console base URL used for install validation-record provisioning."
  default     = "https://console.cake.ai"
}

variable "password_auth_enabled" {
  type        = bool
  description = "Set to true to enable email/password authentication in addition to OIDC. This allows users to log in with an email and password (managed by Cake) instead of an OIDC token."
  default     = true
}

variable "cake_agents_chart_version" {
  type        = string
  description = "Version of the cake-agents Helm chart to deploy. When null or an empty string, defaults to the version pinned by this module."
  default     = null
}

variable "cake_agents_image_tag" {
  type        = string
  description = "cake-agents container image tag. Defaults to 0.17.0: the default chart 0.17.1-alpha is a chart-only prerelease (adds the GKE Gateway templates) with no matching images. When null, the image tag defaults to cake_agents_chart_version."
  default     = "0.17.0"
}

# --- DNS: bring-your-own or let the module create it ---

variable "zone_id" {
  type        = string
  description = "Existing Cloud DNS managed zone ID for hostname, optional in the bring-your-own flow. When set, an apex A record for hostname is created in the zone. When null, you must point the hostname at the external load balancer yourself (e.g. an A record in the parent zone, such as Cloudflare)."
  default     = null
}

variable "certificate_name" {
  type        = string
  description = "Name of an existing GCP SSL certificate covering hostname, referenced by the Gateway via pre-shared-certs. Use a Google-managed certificate (auto-renews while hostname resolves to a Google LB in this project). Required for bring-your-own DNS (with or without zone_id); otherwise created automatically."
  default     = null

  validation {
    condition = (
      var.install_key == null &&
      var.certificate_name != null
      ) || (
      var.install_key != null &&
      var.zone_id == null &&
      var.certificate_name == null
    )
    error_message = "Provide either: (1) certificate_name (and optionally zone_id) and omit install_key (bring-your-own DNS), or (2) install_key and omit zone_id/certificate_name (Cake-hosted DNS)."
  }
}

# --- VPC: bring-your-own or let the module create it ---

variable "vpc_cidr" {
  type        = string
  description = "CIDR block for a new VPC. Mutually exclusive with vpc_name."
  default     = "10.0.0.0/16"
}

variable "vpc_name" {
  type        = string
  description = "Name of an existing VPC to deploy into. When set, also provide subnetwork. Mutually exclusive with vpc_cidr."
  default     = null

  validation {
    condition     = (var.vpc_cidr == null) != (var.vpc_name == null)
    error_message = "Set exactly one of vpc_cidr (create a new VPC) or vpc_name (bring your own VPC)."
  }
}

variable "subnetwork" {
  type        = string
  description = "Name of an existing regional subnet (in region) to deploy into, when bringing your own VPC. It must carry the GKE pods/services alias ranges."
  default     = null
}

# --- Cluster knobs ---

variable "kubernetes_version" {
  type        = string
  description = "GKE Kubernetes version. Set to 'latest' to use the latest available in the region."
  default     = "latest"
}

variable "release_channel" {
  type        = string
  description = "GKE release channel for the cluster."
  default     = "REGULAR"
}

variable "grant_registry_access" {
  type        = bool
  description = "Grant the cluster node service account storage.objectViewer + artifactregistry.reader so GKE nodes can pull the cake-agents images from the Artifact Registry in this project (GKE-native, no imagePullSecret needed). Required when enable_artifact_registry is true."
  default     = true
}

variable "enable_artifact_registry" {
  type        = bool
  description = "Opt-in: create an Artifact Registry docker repository in this project and pull the chart/images from it, instead of the default direct pulls from Cake's registry (var.registry). Requires a one-time out-of-band mirror from the upstream Cake ECR (see the module README)."
  default     = false
}

variable "registry" {
  type        = string
  description = "OCI chart URL for the cake-agents Helm chart. Defaults to Cake's public chart registry (oci://public.ecr.aws/kflow/charts) — no auth needed. Ignored when enable_artifact_registry is true."
  default     = "oci://public.ecr.aws/kflow/charts"
}

variable "image_registry" {
  type        = string
  description = "Registry hosting the cake-agents container images (<image_registry>/cake-agents/<component>:<tag>). Defaults to Cake's Artifact Registry (us-central1-docker.pkg.dev/kflow-artifacts); grant the node SA roles/artifactregistry.reader on the kflow-artifacts project. Ignored when enable_artifact_registry is true."
  default     = "us-central1-docker.pkg.dev/kflow-artifacts"
}

variable "artifact_registry_repository" {
  type        = string
  description = "ID of the Artifact Registry docker repository hosting the cake-agents chart and images. When null, generated from name. Only used when enable_artifact_registry is true."
  default     = null
}

variable "database_multi_az" {
  type        = bool
  description = "Provision Cloud SQL in REGIONAL (multi-zone) mode. Required for production-grade availability."
  default     = false
}

variable "database_deletion_protection" {
  type        = bool
  description = "Set deletion_protection on the Cloud SQL instance. Stops terraform destroy and console deletes."
  default     = false
}

variable "database_final_snapshot" {
  type        = bool
  description = "Take a final backup when the Cloud SQL instance is destroyed."
  default     = false
}

# --- Object storage (S3-compatible) ---

variable "object_storage_enabled" {
  type        = bool
  description = "Configure the cake-agents chart to use an external S3-compatible object store. The chart uses the AWS SDK, so a GCS bucket is NOT supported; bring your own S3-compatible endpoint (R2, MinIO, or an AWS S3 bucket). Disabled by default on GCP."
  default     = false
}

variable "object_storage_bucket" {
  type        = string
  description = "Name of the S3-compatible bucket for cake-agents object storage. Required when object_storage_enabled is true."
  default     = null

  validation {
    condition     = !var.object_storage_enabled || var.object_storage_bucket != null
    error_message = "object_storage_bucket must be set when object_storage_enabled is true."
  }
}

variable "object_storage_region" {
  type        = string
  description = "Region of the S3-compatible bucket (AWS region or S3-compatible region). Required when object_storage_enabled is true."
  default     = null
}

variable "object_storage_endpoint" {
  type        = string
  description = "Optional S3-compatible endpoint override (e.g. https://<account>.r2.cloudflarestorage.com). Falls back to AWS_REGION / AWS_ENDPOINT_URL_S3 env vars when unset."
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
  description = "AWS access key/secret pair written to a Kubernetes secret and supplied to the control plane as AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY. Required when object_storage_enabled is true (the AWS SDK default provider chain needs explicit credentials on GCP)."
  default     = null
  sensitive   = true

  validation {
    condition     = !var.object_storage_enabled || var.object_storage_credentials != null
    error_message = "object_storage_credentials must be set when object_storage_enabled is true."
  }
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
  description = "Optional OIDC configuration for the cake-agents Helm chart."
  default     = null
  sensitive   = true
}

variable "slack" {
  type = object({
    signing_secret = string
    bot_token      = string
  })
  description = "Optional Slack credentials for the cake-agents Helm chart."
  default     = null
  sensitive   = true
}
