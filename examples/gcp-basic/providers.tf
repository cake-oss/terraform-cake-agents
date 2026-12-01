provider "google" {
  project = var.project_id
  region  = var.region
}

# The kubernetes-engine module uses google-beta for the GKE cluster resource.
provider "google-beta" {
  project = var.project_id
  region  = var.region
}

# The cluster module's helm_release / kubernetes_* resources use the default
# (unaliased) providers, which are configured here against the cluster this
# module creates. This is the same deferred-provider pattern the AWS example
# uses; `terraform apply` resolves the endpoint after the cluster exists.
data "google_client_config" "default" {}

provider "helm" {
  kubernetes = {
    # The GKE endpoint has no URL scheme; the providers require one.
    host                   = "https://${module.cake_agents.cluster_endpoint}"
    cluster_ca_certificate = base64decode(module.cake_agents.cluster_certificate_authority_data)
    token                  = data.google_client_config.default.access_token
  }

  # Registry auth is only needed for the opt-in Artifact Registry mirror
  # (enable_artifact_registry); the default chart source (Cake's public ECR)
  # pulls anonymously, and a registries entry for it would fail login. The
  # gcloud token authenticates to AR via the oauth2accesstoken convention.
  # For a BYO private `registry`, add its credentials here.
  registries = var.enable_artifact_registry ? [
    {
      url      = module.cake_agents.helm_registry_url
      username = "oauth2accesstoken"
      password = data.google_client_config.default.access_token
    },
  ] : []
}

provider "kubernetes" {
  host                   = "https://${module.cake_agents.cluster_endpoint}"
  cluster_ca_certificate = base64decode(module.cake_agents.cluster_certificate_authority_data)
  token                  = data.google_client_config.default.access_token
}

provider "restful" {
  base_url = "https://console.cake.ai"

  header = var.install_key == null ? {} : {
    X-Cake-Install-Key = var.install_key
    Content-Type       = "application/json"
  }
}
