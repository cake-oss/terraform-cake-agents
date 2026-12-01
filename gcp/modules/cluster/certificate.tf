# GCP SSL certificate for the external load balancer. The Gateway references
# it by name via the networking.gke.io/pre-shared-certs listener option (see
# cake_agents.tf); the Gateway controller provisions the global external
# Application LB on the Gateway's behalf -- the GCP equivalent of the AWS LBC
# + ALB path. Use a Google-managed certificate: it renews automatically as
# long as the hostname resolves to a Google LB in this project.
#
# The certificate is only created in the Cake-hosted DNS (install_key) flow. In
# every bring-your-own flow the caller supplies an existing certificate_name
# (whether or not they also supply a zone_id) and this resource is skipped.

locals {
  cake_hosted_dns = var.install_key != null
}

resource "google_compute_managed_ssl_certificate" "this" {
  count = local.cake_hosted_dns ? 1 : 0

  name    = local.cake_hosted_dns ? "${var.name}-cake-agents" : null
  project = var.project_id

  managed {
    domains = [var.hostname]
  }

  lifecycle {
    create_before_destroy = true
  }
}

locals {
  # pre-shared-certs takes the cert NAME.
  cert_name = local.cake_hosted_dns ? google_compute_managed_ssl_certificate.this[0].name : var.certificate_name
}

# No validation dance needed: Google-managed certificates validate over
# HTTP-01 -- once the hostname resolves to this project's Gateway LB (Cake's
# DNS automation does that in the install_key flow via managed-dns-records,
# target = the lb_ip output), Google's frontend answers the ACME challenge on
# the Gateway's HTTP:80 listener and the cert activates by itself.

