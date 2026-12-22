variable "name" {
  type        = string
  description = "Cluster name. Used for the EKS cluster, VPC (when created), KMS aliases, and the karpenter.sh/discovery tag value."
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
  description = "Install key for Cake-hosted DNS automation. Required when zone_id/certificate_arn are unset."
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

variable "cake_agents_chart_upstream_registry" {
  type        = string
  description = "Upstream ECR registry hosting the cake-agents Helm chart. Used to authenticate Helm when pulling the chart directly."
  default     = "684117700585.dkr.ecr.us-east-2.amazonaws.com"
}

variable "cake_agents_image_tag" {
  type        = string
  description = "Override for the cake-agents container image tag. When null, the image tag defaults to cake_agents_chart_version."
  default     = null
}

# --- DNS: bring-your-own or let the module create it ---

variable "zone_id" {
  type        = string
  description = "Existing Route53 hosted zone ID for hostname. If null, a new zone is created (and you must delegate it from the parent zone — see the nameservers output)."
  default     = null
}

variable "certificate_arn" {
  type        = string
  description = "Existing validated ACM certificate ARN covering hostname. Required with zone_id for bring-your-own DNS; otherwise created and validated automatically via Cake-hosted DNS."
  default     = null

  validation {
    condition = (
      var.zone_id != null &&
      var.certificate_arn != null &&
      var.install_key == null
      ) || (
      var.zone_id == null &&
      var.certificate_arn == null &&
      var.install_key != null
    )
    error_message = "Provide either: (1) zone_id + certificate_arn and omit install_key (bring-your-own DNS), or (2) install_key and omit zone_id/certificate_arn (Cake-hosted DNS)."
  }
}

# --- VPC: bring-your-own or let the module create it ---

variable "vpc_cidr" {
  type        = string
  description = "CIDR block for a new VPC. Mutually exclusive with vpc_id."
  default     = null
}

variable "vpc_id" {
  type        = string
  description = "Existing VPC ID. When set, also provide private_subnet_ids and public_subnet_ids. Mutually exclusive with vpc_cidr."
  default     = null
}

variable "private_subnet_ids" {
  type        = list(string)
  description = "Private subnet IDs for bring-your-own VPC. Auto-tagged for Karpenter discovery."
  default     = []
}

variable "public_subnet_ids" {
  type        = list(string)
  description = "Public subnet IDs for bring-your-own VPC. Auto-tagged for ALB discovery."
  default     = []
}

variable "nat_gateway_per_az" {
  type        = bool
  description = "When creating a VPC, provision one NAT gateway per AZ. Ignored when bringing your own VPC."
  default     = false
}

variable "enable_vpc_flow_logs" {
  type        = bool
  description = "Set to true to enable VPC Flow Logs (ALL traffic) to a CloudWatch Logs log group for module-created VPCs. Ignored when bringing your own VPC."
  default     = false
}

variable "vpc_flow_logs_retention_in_days" {
  type        = number
  description = "Number of days to retain VPC Flow Logs in CloudWatch Logs when enable_vpc_flow_logs is true. Ignored when bringing your own VPC."
  default     = 365

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.vpc_flow_logs_retention_in_days)
    error_message = "vpc_flow_logs_retention_in_days must be a valid CloudWatch Logs retention period."
  }
}

# --- Cluster knobs ---

variable "kubernetes_version" {
  type        = string
  description = "EKS Kubernetes minor version."
  default     = "1.35"
}

variable "deploy_role_name" {
  type        = string
  description = "IAM role granted KMS admin on the per-cluster keys. Leave null when applying with admin credentials."
  default     = null
}

variable "enable_ecr_pull_through" {
  type        = bool
  description = "Set up an ECR pull-through cache for the cake-agents chart. Recommended."
  default     = true
}

variable "registry" {
  type        = string
  description = "OCI registry to pull the chart from. Only required when enable_ecr_pull_through is false."
  default     = null
}

variable "docker_hub_credential_arn" {
  type        = string
  description = "ARN of a Secrets Manager secret holding Docker Hub credentials ({\"username\": ..., \"accessToken\": ...}) for an ECR pull-through cache of Docker Hub. The secret must be named with the ecr-pullthroughcache/ prefix and live in the cluster's account and region. When set (and enable_ecr_pull_through is true), istio images are pulled through that cache; when null, nodes pull them from docker.io directly."
  default     = null
}

variable "docker_hub_repository_prefix" {
  type        = string
  description = "ECR repository prefix of the Docker Hub pull-through cache rule created when docker_hub_credential_arn is set. Images resolve to <account>.dkr.ecr.<region>.amazonaws.com/<prefix>/<namespace>/<image>."
  default     = "docker-hub"
}

variable "istio_image_hub" {
  type        = string
  description = "Overrides the registry istiod and its injected sidecars and gateways pull istio images from (global.hub), e.g. a Docker Hub pull-through cache managed elsewhere in the account. When null, it is the Docker Hub pull-through cache if docker_hub_credential_arn is set, otherwise docker.io/istio."
  default     = null
}

variable "database_multi_az" {
  type        = bool
  description = "Provision RDS in multi-AZ mode."
  default     = false
}

variable "database_deletion_protection" {
  type        = bool
  description = "Set deletion_protection on the RDS instance."
  default     = false
}

variable "database_final_snapshot" {
  type        = bool
  description = "Take a final snapshot on RDS destroy."
  default     = false
}

variable "bedrock_web_search" {
  type = object({
    enabled = optional(bool, true)
    region  = optional(string, "us-east-1")
    model   = optional(string, "us.amazon.nova-2-lite-v1:0")
  })
  description = "Session web search through Amazon Bedrock Nova web grounding, called by the control plane with its pod identity role. Nova web grounding is only offered through US cross-region inference profiles."
  default     = {}
  nullable    = false
}

variable "enable_s3_object_storage" {
  type        = bool
  description = "Provision S3 object storage for cake-agents and configure the Helm chart to use it."
  default     = true
}

variable "s3_bucket_name_prefix" {
  type        = string
  description = "Prefix for the generated S3 bucket name used by cake-agents object storage. When null, a prefix is generated from name and truncated as needed. With account-regional bucket namespace, the maximum length is 22 minus the AWS region name length."
  default     = null
}

variable "s3_prefix" {
  type        = string
  description = "Prefix inside the S3 bucket used by cake-agents."
  default     = "sessions"
}

variable "s3_force_destroy" {
  type        = bool
  description = "Whether to force-destroy the cake-agents S3 bucket even when it contains objects."
  default     = false
}

variable "enable_karpenter_drain" {
  type        = bool
  description = "On destroy, block the Karpenter Helm uninstall until Karpenter has drained and terminated the nodes it launched (the NodePool is deleted first). Prevents orphaned worker nodes whose ENIs block subnet/VPC teardown. Requires the aws CLI on the machine running terraform. Set false to skip the wait and rely on enable_eni_cleanup."
  default     = true
}

variable "enable_eni_cleanup" {
  type        = bool
  description = "On destroy, run an aws-cli local-exec that deletes leftover detached ENIs left in the VPC, which EKS/VPC-CNI can leak and which block subnet/VPC deletion. Node termination is handled by enable_karpenter_drain (Karpenter nodes) and Terraform (system node group); this only sweeps ENIs. Requires the aws CLI on the machine running terraform. Set false to skip."
  default     = true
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

variable "istio" {
  type = object({
    enabled = optional(bool, false)
    inject  = optional(bool, true)
    gateway = optional(object({
      name            = optional(string)
      create          = optional(bool)
      credential_name = optional(string, "istio-gateway-certificate-tls")
    }), {})
    authorization_policy = optional(object({
      create = optional(bool)
    }), {})
    outbound_allowlist = optional(list(object({
      name  = string
      hosts = list(string)
      ports = optional(list(object({
        name     = optional(string)
        number   = number
        protocol = optional(string, "TLS")
      })))
    })), [])
  })
  description = "Optional istio configuration for the cake-agents Helm chart, overriding the chart's istio values. When null, no istio block is passed and the chart defaults apply (istio disabled). Setting enabled = true also installs the mesh (istio base, istiod, ingressgateway), issues the gateway's TLS credential with cert-manager, and fronts the gateway with the ALB instead of routing the ALB straight to the cake-agents Service. gateway.name, gateway.create and authorization_policy.create default to null, which resolves against the mesh the module installs rather than the chart defaults: the module renders a wildcard-host Gateway in istio-system (create = false, name = istio-system/cake-agents-gateway) because the chart's host-scoped Gateway cannot serve an ALB, which sends no SNI, and the chart's ingress AuthorizationPolicies stay off because the module's istiod configures no oauth2-proxy extension provider. Set gateway.name to namespace/name to bind the VirtualService to a different, shared Gateway -- only sensible with a wildcard-host Gateway or a front end that does send SNI. Each outbound_allowlist entry becomes a ServiceEntry, and a non-empty list also enforces REGISTRY_ONLY outbound traffic via a Sidecar resource."
  default     = null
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
