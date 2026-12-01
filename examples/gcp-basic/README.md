# GCP basic example

Single-apply deployment of cake-agents on GKE with a new VPC and Cake-hosted DNS automation.

## Prerequisites

- GCP credentials (`gcloud auth application-default login`) with permission to apply the module
- A Cake install key (`install_key`) for DNS automation, available from https://console.cake.ai

## Before you apply: registry access

By default the Helm chart comes from Cake's **public** registry
(`oci://public.ecr.aws/kflow/charts`, no auth) and the images from Cake's
Artifact Registry (`us-central1-docker.pkg.dev/kflow-artifacts`). Ask Cake to
grant `roles/artifactregistry.reader` on the `kflow-artifacts` project to your
node SA — deterministic by design:
`<name>-cake-agents-node@<project_id>.iam.gserviceaccount.com` (also the
`node_service_account_email` output).

### Opt-in: mirror into your own Artifact Registry

Set `enable_artifact_registry = true` to create an Artifact Registry docker
repository in your project as the pull target instead (the GCP equivalent of
the AWS module's ECR pull-through cache). The mirror's upstream is the
private AWS ECR, and Terraform cannot push private-ECR content into Artifact
Registry, so run a one-time out-of-band mirror first:

```bash
REG=684117700585.dkr.ecr.us-east-2.amazonaws.com
# The AR repo this module creates: <region>-docker.pkg.dev/<project_id>/<repo>
AR="us-central1-docker.pkg.dev/my-gcp-project/cake-agents-cake-agents"
VER=0.16.3

aws ecr get-login-password --region us-east-2 | helm registry login --username AWS --password-stdin "$REG"
gcloud auth configure-docker

for img in cake-agents/web cake-agents/data-plane; do
  docker pull "$REG/$img:$VER"
  docker tag  "$REG/$img:$VER" "$AR/$img:$VER"
  docker push "$AR/$img:$VER"
done

helm pull "oci://$REG/charts/cake-agents" --version "$VER"
# helm pull saves cake-agents-<ver>.tgz; push it as an OCI artifact under the /charts path:
helm push cake-agents-*.tgz "oci://$AR/charts"
```

No docker daemon? Mirror registry-to-registry with `skopeo` instead:

```bash
TOKEN=$(aws ecr get-login-password --region us-east-2)
GCP_TOKEN=$(gcloud auth print-access-token)
for img in cake-agents/web cake-agents/data-plane; do
  skopeo copy --src-creds "AWS:$TOKEN" "docker://$REG/$img:$VER" \
    "docker://$AR/$img:$VER" --dest-creds "oauth2accesstoken:$GCP_TOKEN"
done
skopeo copy --src-creds "AWS:$TOKEN" "docker://$REG/charts/cake-agents:$VER" \
  "docker://$AR/charts/cake-agents:$VER" --dest-creds "oauth2accesstoken:$GCP_TOKEN"
```

(`VER` should match `cake_agents_chart_version`, which defaults to the version
pinned by this module. The `<repo>` id is `cake-agents-cake-agents` by default,
or set `artifact_registry_repository` in the module to change it.)

Set `registry` (a chart URL, e.g. `oci://my-mirror.example.com/charts`) to
pull from some other registry you maintain instead.

## Usage

```bash
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars: project_id, region, install_key
terraform init
terraform apply
```

This provisions the GKE cluster, supporting infrastructure, and the cake-agents
Helm release. The TLS certificate is a Certificate Manager certificate issued
via DNS-01 — its validation CNAME is created through Cake-hosted DNS from your
`install_key` — and typically reaches ACTIVE within minutes, in parallel with
the bring-up; the load balancer serves TLS once it does. If the certificate
stays PROVISIONING, confirm your `install_key` is valid and re-run
`terraform apply`.

## Object storage

The cake-agents chart speaks S3 only (AWS SDK), so a GCS bucket is **not**
supported. Object storage is off by default on GCP. To enable it, bring your
own S3-compatible bucket (R2, MinIO, or an AWS S3 bucket) and pass the
`object_storage_*` variables to the module; the supplied access key/secret
is injected as `AWS_*` env vars on the control plane.
