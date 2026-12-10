resource "kubernetes_namespace_v1" "cake_agents" {
  metadata {
    name = "cake-agents"
  }

  depends_on = [module.gke]
}

resource "random_password" "cake_agents_db" {
  length           = 32
  special          = true
  override_special = "_-"
}

resource "kubernetes_secret_v1" "cake_agents_oidc_creds" {
  count = var.oidc != null && !var.oidc.public_client ? 1 : 0

  metadata {
    name      = "sso-oidc"
    namespace = kubernetes_namespace_v1.cake_agents.metadata[0].name
  }

  data = {
    clientSecret = var.oidc.client_secret
  }

  type = "Opaque"
}

resource "kubernetes_secret_v1" "cake_agents_slack_creds" {
  count = var.slack != null ? 1 : 0

  metadata {
    name      = "slack"
    namespace = kubernetes_namespace_v1.cake_agents.metadata[0].name
  }

  data = {
    signingSecret = var.slack.signing_secret
    botToken      = var.slack.bot_token
  }

  type = "Opaque"
}

resource "helm_release" "cake_agents" {
  namespace  = kubernetes_namespace_v1.cake_agents.metadata[0].name
  name       = "cake-agents"
  repository = local.chart_registry
  chart      = "cake-agents"
  version    = var.cake_agents_chart_version
  wait       = true

  values = [yamlencode(merge(
    {
      registry = {
        default = local.image_registry
      }
      image = {
        tag = coalesce(var.cake_agents_image_tag, var.cake_agents_chart_version)
      }
      controlPlane = {
        host = var.hostname
        extraHosts = concat(
          var.oidc == null ? [] : [regex("^https?://([^/:]+)", var.oidc.issuer)[0]],
          var.extra_hosts,
        )
        deployment = {
          extraEnv = concat(
            [
              {
                name  = "CAKE_CONSOLE_URL"
                value = var.cake_console_url
              }
            ],
            var.password_auth_enabled ? [
              {
                name  = "CAKE_EMAIL_AND_PASSWORD_ENABLED"
                value = "true"
              }
            ] : [],
            var.object_storage_enabled ? [
              {
                name  = "AWS_ACCESS_KEY_ID"
                value = var.object_storage_credentials.access_key_id
              },
              {
                name  = "AWS_SECRET_ACCESS_KEY"
                value = var.object_storage_credentials.secret_access_key
              },
            ] : [],
            var.extra_env,
          )
        }
      }
      gkeGateway = {
        enabled            = true
        certificateName    = var.certificate_name == null ? "" : var.certificate_name
        certificateMapName = var.certificate_map_name == null ? "" : var.certificate_map_name
        addressName        = google_compute_global_address.cake_agents.name
      }
      pathPrefix = "/"
      postgresql = {
        enabled = false
      }
      externalDatabase = {
        existingSecret    = kubernetes_secret_v1.cake_agents_db_creds.metadata[0].name
        existingSecretKey = "connection_string"
      }
    },
    var.object_storage_enabled ? {
      s3 = {
        enabled  = true
        bucket   = var.object_storage_bucket
        region   = var.object_storage_region
        prefix   = var.object_storage_prefix
        endpoint = var.object_storage_endpoint
      }
    } : {},
    var.slack == null ? {} : {
      slack = {
        secret = {
          create = false
          name   = kubernetes_secret_v1.cake_agents_slack_creds[0].metadata[0].name
        }
      }
    },
    var.oidc == null ? {} : {
      oidc = merge(
        {
          enabled      = true
          providerId   = var.oidc.provider_id
          domain       = var.oidc.domain
          issuer       = var.oidc.issuer
          clientId     = var.oidc.client_id
          publicClient = var.oidc.public_client
          clientSecret = {
            create = false
            name   = var.oidc.public_client ? null : kubernetes_secret_v1.cake_agents_oidc_creds[0].metadata[0].name
            key    = var.oidc.public_client ? null : "clientSecret"
          }
        },
        var.oidc.scopes == null ? {} : { scopes = var.oidc.scopes },
      )
    },
  ))]

  depends_on = [
    kubernetes_secret_v1.cake_agents_db_creds,
    kubernetes_secret_v1.cake_agents_slack_creds,
    kubernetes_secret_v1.cake_agents_oidc_creds,
  ]
}

# External HTTPS entrypoint: rendered by the chart itself (gkeGateway values
# above) -- a GKE Gateway API Gateway (GatewayClass
# gke-l7-global-external-managed, a global external Application LB) +
# HTTPRoute + HealthCheckPolicy, terminating TLS with either the pre-shared
# compute SSL certificate (certificate_name, bring-your-own DNS flows) or the
# Certificate Manager map (certificate_map_name, Cake-hosted DNS flow) via
# the networking.gke.io/certmap Gateway annotation. The
# chart owns the manifests (not terraform kubernetes_manifest resources) so
# plan never needs cluster API access: a single apply works against a cluster
# created in the same run, from any environment (including inside a k8s pod,
# where a plan-time-discovering provider would fall back to the pod's
# in-cluster credentials). The HTTP-01/health-check rationale lives in the
# chart templates (gke-*.yaml).

# Reserved static IP for the Gateway's load balancer, attached via the
# gkeGateway.addressName value above (spec.addresses). Reserving it makes
# lb_ip known at plan time -- no cluster read, no race with LB provisioning:
# the Cloud DNS record and the Cake-hosted DNS automation get the final IP in
# the same apply that creates the load balancer. NOTE: attaching an address
# to an existing Gateway reprovisions its load balancer, so retrofitting this
# onto a running deployment changes its IP once.
resource "google_compute_global_address" "cake_agents" {
  name    = "${var.name}-cake-agents-lb"
  project = var.project_id
}

locals {
  lb_ip = google_compute_global_address.cake_agents.address
}

resource "google_dns_record_set" "cake_agents_apex" {
  count = var.zone_id == null ? 0 : 1

  name = var.hostname
  type = "A"
  ttl  = 300

  managed_zone = var.zone_id

  rrdatas = [local.lb_ip]
}

