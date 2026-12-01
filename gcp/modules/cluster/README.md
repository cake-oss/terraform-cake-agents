# modules/cluster

Provisions everything to run cake-agents on GCP:

- VPC (or attaches to your existing one) with a regional subnet carrying the GKE pods/services alias ranges
- GKE Standard regional cluster with a single autoscaling node pool (GKE cluster autoscaler — the GCP equivalent of the AWS module's Karpenter)
- Cloud SQL Postgres (Enterprise) for cake-agents state, reached over the VPC's private path (no public IP)
- Chart pulled from Cake's public ECR (`oci://public.ecr.aws/kflow/charts`) by default; images from Cake's Artifact Registry (`us-central1-docker.pkg.dev/kflow-artifacts`); opt-in in-project Artifact Registry mirror (the GCP equivalent of the AWS module's ECR pull-through cache)
- The cake-agents Helm release + GKE Gateway (Gateway API) external HTTPS load balancer with a pre-shared GCP SSL certificate or a Certificate Manager map + apex A record
- Optional external S3-compatible object storage (the chart speaks AWS SDK only; GCS is not supported)

## Bring your own VPC

Either set `vpc_cidr` (and the module creates a VPC) or set `vpc_name` + `subnetwork`. The subnet must be regional (the cluster is regional) and carry the GKE alias ranges named `gke-pods` and `gke-services` — when you set `vpc_cidr`, the module derives those ranges from the CIDR (the first two equal slices) so they always fit the subnet. The subnet needs `private_ip_google_access` enabled so Cloud SQL can reach the VPC over its private path.

## Registry

By default the Helm chart is pulled from Cake's **public** registry —
`registry = oci://public.ecr.aws/kflow/charts`, anonymous pull, no grants —
and the container images from Cake's Artifact Registry: `image_registry =
us-central1-docker.pkg.dev/kflow-artifacts` resolves images to
`us-central1-docker.pkg.dev/kflow-artifacts/cake-agents/<component>:<tag>`.
One manual grant makes image pulls work (Cake performs it):

- `roles/artifactregistry.reader` on the `kflow-artifacts` project for the
  node SA — deterministic by design:
  `<name>-cake-agents-node@<project_id>.iam.gserviceaccount.com` (also
  exposed as the `node_service_account_email` output)

Set `registry`/`image_registry` to your own mirrors to pull from elsewhere.

### Opt-in: in-project Artifact Registry mirror

With `enable_artifact_registry = true` the module creates an Artifact
Registry **docker** repository (`<name>-cake-agents` by default, override via
`artifact_registry_repository`) that serves both the chart (under its
`/charts` path) and the container images — the same single-registry layout as
the AWS ECR pull-through cache. The node SA is granted
`artifactregistry.reader` in this project (`grant_registry_access`, on by
default) so nodes pull without an imagePullSecret.

The upstream for the mirror is the private AWS ECR, and Terraform cannot push
into Artifact Registry with upstream credentials, so run a one-time
out-of-band mirror before applying (full commands in the example README):

```bash
REG=684117700585.dkr.ecr.us-east-2.amazonaws.com
AR="<region>-docker.pkg.dev/<project>/<repo>"
VER=0.16.3

aws ecr get-login-password --region us-east-2 | helm registry login -u AWS --password-stdin "$REG"
gcloud auth configure-docker
for img in cake-agents/web cake-agents/data-plane; do
  docker pull "$REG/$img:$VER"
  docker tag  "$REG/$img:$VER" "$AR/$img:$VER"
  docker push "$AR/$img:$VER"
done
helm pull "oci://$REG/charts/cake-agents" --version "$VER"
helm push cake-agents-*.tgz "oci://$AR/charts"
```

The GKE node service account is granted `artifactregistry.reader` (`grant_registry_access`, on by default) so nodes pull images without an imagePullSecret. The Helm provider (configured by the caller) authenticates with the `oauth2accesstoken` convention — see `examples/gcp-basic/providers.tf`.

## TLS

The external entrypoint is a GKE Gateway API Gateway (`gke-l7-global-external-managed`, a global external Application LB) + HTTPRoute, terminating TLS with either the pre-shared compute SSL certificate (`certificate_name`) via the Gateway's `networking.gke.io/pre-shared-certs` listener option, or a Certificate Manager map (`certificate_map_name`) via the `networking.gke.io/certmap` Gateway annotation — exactly one of the two (enforced by variable validation). A `HealthCheckPolicy` pins the backend health-check Host header to the hostname (cake-agents rejects disallowed Host headers, and the Gateway controller does not derive health checks from readiness probes).

For `certificate_name`, use a Google-managed certificate: Google issues and auto-renews it with no PEM handling. Validation is HTTP-01 with no DNS records to create — Google's frontend answers the ACME challenge as long as the hostname resolves to a Google LB in this project; the Gateway's HTTP:80 listener (always present) is required for that, and the same visibility rule applies at every renewal.

In the Cake-hosted DNS flow the root module issues a Certificate Manager certificate via DNS-01 (the validation CNAME goes through Cake's `validation-records` API — no LB visibility needed, issuance typically completes within minutes), binds it to the hostname with a certificate-map entry, and passes the map as `certificate_map_name`; it also hands Cake's DNS automation the Gateway's LB IP (`managed-dns-records`, target = the IP — an A record). For bring-your-own DNS the caller supplies `certificate_name` and points the hostname at the `lb_ip` output; the full procedure is in the root README under "Bring-your-own DNS — manual steps".

The Gateway resources are rendered by the chart (`gkeGateway` values), not terraform `kubernetes_manifest` resources — terraform needs no cluster API access at plan time, so a single apply works against a cluster created in the same run (including from inside a k8s pod). The module reserves the LB's static IP (`google_compute_global_address`, attached via `gkeGateway.addressName`), so `lb_ip` is known at plan time: the Cloud DNS record or Cake-hosted DNS automation completes in the same apply, with no cluster read and no provisioning race. Apply-time notes: helm needs the Gateway API CRDs (installed at cluster creation via `gateway_api_channel`), and attaching a reserved address to an *existing* Gateway reprovisions its load balancer — retrofitting onto a running deployment changes its IP once.
