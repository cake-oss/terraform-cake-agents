# terraform-cake-agents — GCP (GKE)

Terraform module for installing [Cake Agents](https://cake.ai) on GCP. The
original AWS (EKS) module lives at the repo root — see the
[root README](../README.md). Both targets deploy the same cake-agents Helm
release behind an external load balancer on a hostname you own, in front of a
managed Postgres.

A single `terraform apply` provisions a dedicated **GKE** cluster, supporting
infrastructure (VPC + regional subnet with GKE alias ranges, Cloud SQL
Postgres, the TLS certificate, an opt-in in-project Artifact Registry
mirror), and the cake-agents Helm release behind a GKE external HTTPS load
balancer on a hostname you own.

## Quickstart

See **[examples/gcp-basic](../examples/gcp-basic/)** for the full walkthrough
(new VPC, Cake-hosted DNS automation). By default the Helm chart is pulled
from Cake's **public** registry (`oci://public.ecr.aws/kflow/charts`, no auth)
and the container images from Cake's Artifact Registry
(`us-central1-docker.pkg.dev/kflow-artifacts`) — before applying, ask Cake to
grant `roles/artifactregistry.reader` on the `kflow-artifacts` project to your
node SA — deterministic by design:
`<name>-cake-agents-node@<project_id>.iam.gserviceaccount.com` (also the
`node_service_account_email` output).

Prefer an in-project copy? Set `enable_artifact_registry = true` and run the
one-time ECR mirror first — the example README has the exact commands.

## Prerequisites

- GCP credentials with the permissions to apply the module (GKE admin, Cloud
  SQL admin, Compute network + firewall + SSL cert, Certificate Manager for
  the install_key flow, Artifact Registry admin
  for the opt-in mirror, Cloud DNS record management for the install_key flow)
- Cake's `artifactregistry.reader` grant on the `kflow-artifacts` project for
  the node SA (image pulls) — see Quickstart
- These APIs enabled on the project: compute, container, artifactregistry,
  sqladmin, cloudresourcemanager, certificatemanager (install_key flow),
  servicenetworking (Cloud SQL private IP)
- For Cake-hosted DNS automation: a Cake install key (`install_key`)
- For bring-your-own DNS: a Google-managed SSL certificate for your hostname
  (for `certificate_name` — see TLS below; one `gcloud` command, auto-renews)
  and optionally an existing Cloud DNS managed zone (the module creates the
  apex A record there; without it, point the hostname at the external load
  balancer yourself, e.g. an A record in the parent zone)

## What gets deployed

| Component | Purpose |
| --- | --- |
| VPC + regional subnet with GKE alias ranges | Network for the cluster (or bring your own — see below) |
| GKE Standard cluster (regional) | Kubernetes control plane; node pool autoscales 2–6 nodes cluster-wide (GKE cluster autoscaler, the GCP equivalent of Karpenter) |
| GCE PD CSI driver | Persistent volumes for session workloads (on by default in GKE) |
| GKE external HTTPS load balancer | Provisioned by the GKE Gateway controller for the cake-agents Gateway + HTTPRoute (Gateway API, the GCP equivalent of AWS LBC + ALB) |
| TLS certificate | Bring-your-own DNS: a GCP SSL certificate referenced by name (`certificate_name`) via the Gateway's pre-shared-certs option — use a Google-managed certificate, it renews automatically. install_key flow: a Certificate Manager certificate issued via DNS-01 and attached through a certificate map, both created for you |
| Cloud SQL Postgres (17) | State store for cake-agents, reached over the VPC's private path |
| Artifact Registry (docker, opt-in) | In-project mirror of the cake-agents chart + images (`enable_artifact_registry`); by default the chart comes from Cake's public ECR and the images from Cake's `kflow-artifacts` registry |
| cake-agents Helm release | The app, behind `https://<hostname>` |

## Bring your own VPC

Set `vpc_name` plus `subnetwork` instead of `vpc_cidr`. The subnet must be
regional (GKE regional cluster) and carry the GKE pods/services alias ranges
named `gke-pods` and `gke-services`. When you let the module create the VPC
(`vpc_cidr`), these ranges are derived from that CIDR automatically. The
network must also have a Cloud SQL **private services connection** (a VPC
peering to `servicenetworking.googleapis.com` with a `VPC_PEERING`-purpose
internal address — the console sets this up automatically for new projects;
see the Cloud SQL private-IP docs for the manual steps).

## DNS modes

By default, set `install_key`: the module issues a Certificate Manager
certificate via DNS-01 — Cake's DNS API creates the validation CNAME, so
issuance needs no load-balancer visibility, runs in parallel with the cluster
bring-up, and typically completes within minutes — and Cake's DNS automation
points the Cake-managed hostname at the LB IP (an A record — the module hands
Cake the `lb_ip`). See TLS below.

For bring-your-own DNS, set `hostname` and `certificate_name`, and omit
`install_key`. Optionally also set `zone_id`: when set, the module creates the
apex A record in that Cloud DNS zone; when omitted, you point the hostname at
the external load balancer yourself (for example an A record in Cloudflare or
Route 53).

### TLS

In the `install_key` flow the Gateway terminates TLS with a **Certificate
Manager** certificate (DNS-01): the root module creates a DNS authorization
for the hostname, hands its validation CNAME to Cake's DNS API
(`validation-records`), and issues a Google-managed certificate against it —
no PEM handling, no load-balancer visibility requirement, and automatic
renewals reusing the same DNS authorization (so the validation record must
stay in place). The certificate is attached through a certificate map (the
`networking.gke.io/certmap` Gateway annotation, rendered by the chart).

In the bring-your-own flows the Gateway terminates TLS with the GCP SSL
certificate named by `certificate_name` (pre-shared-certs). Use a
**Google-managed** certificate: Google issues and auto-renews it (90-day
certs) with no PEM handling anywhere. Validation is HTTP-01 and needs no DNS
records from you — Google's frontend answers the ACME challenge itself as
long as the hostname resolves to a Google load balancer in this project,
which is exactly what the DNS step does. The module's Gateway always includes
an HTTP:80 listener, which the validation requires (an HTTPS-only Gateway
fails validation with `FAILED_NOT_VISIBLE`). The same visibility rule applies
at every renewal: keep the hostname pointed at the LB.

### Bring-your-own DNS — manual steps

The module creates no DNS resources in this flow; the hostname is served from
whatever zone is authoritative for it. Steps:

1. **Create the Google-managed certificate** for the hostname (once):

   ```bash
   gcloud compute ssl-certificates create <name>-cake-agents \
     --domains=<hostname> --project=<project_id>
   ```

   It stays `PROVISIONING` until step 4 makes the hostname visible.

2. **Apply** with `hostname` + `certificate_name` (and `zone_id` if you have
   a Cloud DNS zone for the hostname).

3. **Read the `lb_ip` output** (a reserved static IP — known as soon as the
   apply creates it, and stable across load-balancer reprovisions).

4. **Point the hostname at the load balancer**: an A record
   `<hostname> -> lb_ip` in the authoritative zone. (When `zone_id` is set,
   the module creates this record for you.)

5. **Wait for the certificate to reach `ACTIVE`** (`gcloud compute
   ssl-certificates describe <name>-cake-agents --format='value(managed.status)'`
   — typically minutes once DNS resolves), then **verify**
   `https://<hostname>`.

   **Known quirk:** if the certificate went `FAILED_NOT_VISIBLE` (hostname
   not resolving to the LB) and only later became `ACTIVE`, the Gateway's
   HTTPS listener can stay attached to the failed state — touch the Gateway
   to force a resync (`kubectl annotate gateway cake-agents -n cake-agents
   resync=$(date +%s) --overwrite`).

## Object storage

The cake-agents chart uses the AWS SDK for object storage, so a GCS bucket is
**not** supported on GCP. Object storage is off by default. To enable it, bring
your own S3-compatible bucket (R2, MinIO, or an AWS S3 bucket) and pass the
`object_storage_*` variables; the supplied access key/secret is injected as
`AWS_*` env vars on the control plane.

---

## AWS (EKS)

The original AWS module lives at the repo root — EKS, RDS, KMS, ECR
pull-through cache, Karpenter, AWS Load Balancer Controller, EBS CSI — see
the [root README](../README.md).
