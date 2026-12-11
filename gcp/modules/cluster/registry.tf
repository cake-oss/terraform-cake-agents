# Opt-in Artifact Registry docker repository hosting the cake-agents chart and
# images in THIS project (enable_artifact_registry = true). By default the
# chart comes from Cake's public ECR (oci://public.ecr.aws/kflow/charts) and
# the images from Cake's Artifact Registry instead — see variables.tf
# `image_registry` (us-central1-docker.pkg.dev/kflow-artifacts): Cake grants
# the deterministic node SA (<name>-cake-agents-node@<project>)
# artifactregistry.reader there by hand.
#
# The mirror repo here is a SOURCE repository: the upstream Cake registry for
# mirroring is the private AWS ECR, and Terraform cannot push into Artifact
# Registry with upstream credentials. So with enable_artifact_registry = true
# you run a one-time out-of-band mirror before applying -- see the README:
#
#   REG=684117700585.dkr.ecr.us-east-2.amazonaws.com
#   AR="<region>-docker.pkg.dev/<project>/<repo>"   # the repo this module creates
#   VER=0.17.2
#
#   aws ecr get-login-password --region us-east-2 | \
#     helm registry login -u AWS --password-stdin "$REG"
#   gcloud auth configure-docker
#   for img in cake-agents/web cake-agents/data-plane; do
#     docker pull "$REG/$img:$VER"
#     docker tag  "$REG/$img:$VER" "$AR/$img:$VER"
#     docker push "$AR/$img:$VER"
#   done
#   helm pull "oci://$REG/charts/cake-agents" --version "$VER"
#   # push the chart as an OCI artifact under the /charts path:
#   helm push cake-agents-*.tgz "oci://$AR/charts"
#
# Set enable_artifact_registry = false and supply `registry` to use your own
# already-mirrored OCI registry instead.

resource "google_artifact_registry_repository" "cake_agents" {
  count = var.enable_artifact_registry ? 1 : 0

  project       = var.project_id
  location      = var.region
  repository_id = local.registry_repository_id
  description   = "cake-agents chart and container images"
  format        = "DOCKER"

  labels = {
    cake-ai = "cake-agents"
  }
}
