# terraform-cake-agents

Terraform module for installing [Cake Agents](https://cake.ai) on AWS.

A single `terraform apply` provisions a dedicated EKS cluster, supporting infrastructure (VPC, RDS, KMS, ECR pull-through cache, Karpenter, AWS Load Balancer Controller, EBS CSI), and the cake-agents Helm release behind an internet-facing ALB on a hostname you own.

## Quickstart

See **[examples/basic](examples/basic/)** for the full walkthrough (new VPC, Cake-hosted DNS automation) — clone the repo, fill in `terraform.tfvars` including your `install_key`, warm the ECR pull-through cache, then apply.

If you want to use your own hostname instead of a Cake-managed `cakeagents.ai` hostname, see **[examples/bring-your-own-dns](examples/bring-your-own-dns/)**. That example uses `modules/dns` for a `demo.cake.ai` Route53 zone + ACM certificate and has you delegate the zone from wherever parent DNS is managed.

## Prerequisites

- AWS credentials with the permissions in [modules/deploy-role](modules/deploy-role/) (or admin/SSO credentials)
- `helm` and `aws` CLIs on the machine running `terraform apply` (the module warms the ECR pull-through cache via `helm pull` before installing the chart)
- For Cake-hosted DNS automation: a Cake install key (`install_key`)
- For bring-your-own DNS: a Route53 hosted zone plus a validated ACM certificate for your hostname

## What gets deployed

| Component | Purpose |
| --- | --- |
| VPC + subnets across 3 AZs | Network for the cluster (or bring your own — see below) |
| VPC Flow Logs | Optional network traffic logs to CloudWatch Logs for module-created VPCs (`enable_vpc_flow_logs`) |
| EKS cluster | Kubernetes control plane, etcd secrets envelope-encrypted with a per-cluster KMS CMK |
| Karpenter | Workload-node autoscaler (`m5`/`m6i`/`m7i` on-demand) |
| AWS Load Balancer Controller | Provisions the ALB from the cake-agents Ingress |
| EBS CSI driver | Persistent volumes for cake-agents workloads, encrypted with a per-cluster CMK |
| RDS Postgres | State store for cake-agents |
| S3 bucket | Object storage for cake-agents session artifacts |
| ECR pull-through cache | Mirrors the cake-agents chart and images into the caller's ECR |
| cake-agents Helm release | The app, behind `https://<hostname>` |
| istio + cert-manager | Optional mesh in front of cake-agents (`istio.enabled`), with the ALB re-encrypting to the ingressgateway |

## Bring your own VPC

Set `vpc_id` plus `private_subnet_ids` and `public_subnet_ids` instead of `vpc_cidr`. Existing subnets are auto-tagged for Karpenter and ALB discovery; the deploying principal needs `ec2:CreateTags` on the supplied subnet IDs.

## DNS modes

By default, set `install_key` and let the module create + validate ACM DNS records through Cake-hosted DNS automation.

For bring-your-own DNS, set `hostname`, `zone_id`, and `certificate_arn`, and omit `install_key`. See [examples/bring-your-own-dns](examples/bring-your-own-dns/) for a `demo.cake.ai` example.

## Istio

By default the ALB routes `hostname` straight to `svc/cake-agents:80`. Set `istio.enabled = true` to put the mesh in the middle instead:

```hcl
istio = {
  enabled = true
}
```

That is the whole switch. The cluster module then:

- installs istio (`base` → `istiod` → `istio-ingressgateway`, pinned in [modules/cluster/istio.tf](modules/cluster/istio.tf)) and labels the `cake-agents` namespace `istio-injection=enabled`, leaving cluster-wide default injection off so the rest of the cluster keeps running without istiod in its admission path. The namespace label — not the chart's `sidecar.istio.io/inject=true` pod annotation — is what meshes the session workloads the control plane creates at runtime, which carry no annotation
- opens 15017 on the node security group so the EKS API server can reach istiod's injection/validation webhooks
- installs cert-manager and issues a self-signed credential for the Gateway
- stops creating the cake-agents Ingress and fronts the ingressgateway with the ALB instead, rendering a wildcard-host Gateway for the chart's VirtualService to bind to

| Hop | Encryption |
| --- | --- |
| client → ALB | TLS with the ACM certificate (`certificate_arn`) |
| ALB → istio-ingressgateway | TLS with the self-signed credential: istio can't use an ACM public certificate (ACM never exports the key), and the ALB doesn't validate its targets' certificates |
| istio-ingressgateway → cake-agents | istio auto-mTLS between sidecars |

The Gateway the module renders uses `hosts: ["*"]` on purpose. istio turns a TLS server's hosts into the listener's SNI match, and an ALB never sends SNI to its targets, so the chart's host-scoped Gateway would reject every connection from the load balancer (`filter_chain_not_found`). With a wildcard server the handshake succeeds and the hostname is matched on the HTTP Host header by the chart's VirtualService — which is why the ALB keeps `routing.http.preserve_host_header.enabled=true`.

The remaining `istio` attributes (`inject`, `gateway.*`, `authorization_policy`, `outbound_allowlist`) override the chart's values. `gateway.name`, `gateway.create` and `authorization_policy.create` default to `null`, which resolves against the mesh this module installs rather than the chart's upstream defaults: the module owns the Gateway (`create = false`, `name = "istio-system/cake-agents-gateway"`), and the chart's ingress AuthorizationPolicies stay off because this istiod configures no `oauth2-proxy` extension provider — istiod turns an unresolvable `CUSTOM` action into deny rules for the matched paths, which would 403 the whole app. Point `gateway.name` at `namespace/name` to bind the VirtualService to a different, shared Gateway; that only works if it is wildcard-hosted or your front end sends SNI.

Flipping `istio.enabled` replaces the load balancer: the ALB, its target groups and the Route53 alias target are all recreated, so expect a brief cutover.

## CI/CD with GitHub Actions

See [examples/github-actions](examples/github-actions/). The example provisions the GitHub OIDC provider and a deploy role that trusts your `<org>/<repo>` and attaches the bundled IAM policies from [modules/deploy-role](modules/deploy-role/). Other CI systems can attach the policy ARNs (returned as a map by `module.deploy.policy_arns`) to any role.

## Modules

| Path                                        | Description                                                                         |
| ------------------------------------------- | ----------------------------------------------------------------------------------- |
| [modules/cluster](modules/cluster/)         | The cluster itself: VPC, EKS, Karpenter, RDS, LBC, EBS CSI, ECR cache, Helm release |
| [modules/dns](modules/dns/)                 | Legacy Route53 zone + wildcard ACM cert flow                                        |
| [modules/deploy-role](modules/deploy-role/) | IAM policies split by component (and optional role) for CI/CD                       |

## Examples

| Path                                                          | Description                                                |
| ------------------------------------------------------------- | ---------------------------------------------------------- |
| [examples/basic](examples/basic/)                             | One `terraform apply`, new VPC, Cake-hosted DNS automation |
| [examples/bring-your-own-dns](examples/bring-your-own-dns/)   | New VPC with `modules/dns` for `demo.cake.ai`              |
| [examples/github-actions](examples/github-actions/)           | OIDC provider + deploy role for GitHub Actions             |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.12 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |
| <a name="requirement_helm"></a> [helm](#requirement\_helm) | >= 3.0.0 |
| <a name="requirement_kubectl"></a> [kubectl](#requirement\_kubectl) | >= 2.1.0 |
| <a name="requirement_kubernetes"></a> [kubernetes](#requirement\_kubernetes) | >= 2.0.0 |
| <a name="requirement_null"></a> [null](#requirement\_null) | ~> 3.0 |
| <a name="requirement_random"></a> [random](#requirement\_random) | ~> 3.0 |
| <a name="requirement_restful"></a> [restful](#requirement\_restful) | >= 0.25.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.0 |
| <a name="provider_restful"></a> [restful](#provider\_restful) | >= 0.25.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_cluster"></a> [cluster](#module\_cluster) | ./modules/cluster | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_acm_certificate.cake_hosted](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/acm_certificate) | resource |
| [aws_acm_certificate_validation.cake_hosted](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/acm_certificate_validation) | resource |
| [restful_operation.cake_hosted_acm_validation_records](https://registry.terraform.io/providers/magodo/restful/latest/docs/resources/operation) | resource |
| [restful_operation.cake_hosted_hostname](https://registry.terraform.io/providers/magodo/restful/latest/docs/resources/operation) | resource |
| [restful_operation.cake_hosted_managed_dns](https://registry.terraform.io/providers/magodo/restful/latest/docs/resources/operation) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_bedrock_web_search"></a> [bedrock\_web\_search](#input\_bedrock\_web\_search) | Session web search through Amazon Bedrock Nova web grounding, called by the control plane with its pod identity role. Nova web grounding is only offered through US cross-region inference profiles. | <pre>object({<br/>    enabled = optional(bool, true)<br/>    region  = optional(string, "us-east-1")<br/>    model   = optional(string, "us.amazon.nova-2-lite-v1:0")<br/>  })</pre> | `{}` | no |
| <a name="input_cake_agents_chart_upstream_registry"></a> [cake\_agents\_chart\_upstream\_registry](#input\_cake\_agents\_chart\_upstream\_registry) | Upstream ECR registry hosting the cake-agents Helm chart. Used to authenticate Helm when pulling the chart directly. | `string` | `"684117700585.dkr.ecr.us-east-2.amazonaws.com"` | no |
| <a name="input_cake_agents_chart_version"></a> [cake\_agents\_chart\_version](#input\_cake\_agents\_chart\_version) | Version of the cake-agents Helm chart to deploy. When null or an empty string, defaults to the version pinned by this module. | `string` | `null` | no |
| <a name="input_cake_agents_image_tag"></a> [cake\_agents\_image\_tag](#input\_cake\_agents\_image\_tag) | Override for the cake-agents container image tag. When null, the image tag defaults to cake\_agents\_chart\_version. | `string` | `null` | no |
| <a name="input_cake_console_url"></a> [cake\_console\_url](#input\_cake\_console\_url) | Cake Console base URL used for install validation-record provisioning. | `string` | `"https://console.cake.ai"` | no |
| <a name="input_certificate_arn"></a> [certificate\_arn](#input\_certificate\_arn) | Existing validated ACM certificate ARN covering hostname. Required with zone\_id for bring-your-own DNS; otherwise created and validated automatically via Cake-hosted DNS. | `string` | `null` | no |
| <a name="input_database_deletion_protection"></a> [database\_deletion\_protection](#input\_database\_deletion\_protection) | Set deletion\_protection on the RDS instance. | `bool` | `false` | no |
| <a name="input_database_final_snapshot"></a> [database\_final\_snapshot](#input\_database\_final\_snapshot) | Take a final snapshot on RDS destroy. | `bool` | `false` | no |
| <a name="input_database_multi_az"></a> [database\_multi\_az](#input\_database\_multi\_az) | Provision RDS in multi-AZ mode. | `bool` | `false` | no |
| <a name="input_deploy_role_name"></a> [deploy\_role\_name](#input\_deploy\_role\_name) | IAM role granted KMS admin on the per-cluster keys. Leave null when applying with admin credentials. | `string` | `null` | no |
| <a name="input_docker_hub_credential_arn"></a> [docker\_hub\_credential\_arn](#input\_docker\_hub\_credential\_arn) | ARN of a Secrets Manager secret holding Docker Hub credentials ({"username": ..., "accessToken": ...}) for an ECR pull-through cache of Docker Hub. The secret must be named with the ecr-pullthroughcache/ prefix and live in the cluster's account and region. When set (and enable\_ecr\_pull\_through is true), istio images are pulled through that cache; when null, nodes pull them from docker.io directly. | `string` | `null` | no |
| <a name="input_docker_hub_repository_prefix"></a> [docker\_hub\_repository\_prefix](#input\_docker\_hub\_repository\_prefix) | ECR repository prefix of the Docker Hub pull-through cache rule created when docker\_hub\_credential\_arn is set. Images resolve to <account>.dkr.ecr.<region>.amazonaws.com/<prefix>/<namespace>/<image>. | `string` | `"docker-hub"` | no |
| <a name="input_enable_ecr_pull_through"></a> [enable\_ecr\_pull\_through](#input\_enable\_ecr\_pull\_through) | Set up an ECR pull-through cache for the cake-agents chart. Recommended. | `bool` | `true` | no |
| <a name="input_enable_eni_cleanup"></a> [enable\_eni\_cleanup](#input\_enable\_eni\_cleanup) | On destroy, run an aws-cli local-exec that deletes leftover detached ENIs left in the VPC, which EKS/VPC-CNI can leak and which block subnet/VPC deletion. Node termination is handled by enable\_karpenter\_drain (Karpenter nodes) and Terraform (system node group); this only sweeps ENIs. Requires the aws CLI on the machine running terraform. Set false to skip. | `bool` | `true` | no |
| <a name="input_enable_karpenter_drain"></a> [enable\_karpenter\_drain](#input\_enable\_karpenter\_drain) | On destroy, block the Karpenter Helm uninstall until Karpenter has drained and terminated the nodes it launched (the NodePool is deleted first). Prevents orphaned worker nodes whose ENIs block subnet/VPC teardown. Requires the aws CLI on the machine running terraform. Set false to skip the wait and rely on enable\_eni\_cleanup. | `bool` | `true` | no |
| <a name="input_enable_s3_object_storage"></a> [enable\_s3\_object\_storage](#input\_enable\_s3\_object\_storage) | Provision S3 object storage for cake-agents and configure the Helm chart to use it. | `bool` | `true` | no |
| <a name="input_enable_vpc_flow_logs"></a> [enable\_vpc\_flow\_logs](#input\_enable\_vpc\_flow\_logs) | Set to true to enable VPC Flow Logs (ALL traffic) to a CloudWatch Logs log group for module-created VPCs. Ignored when bringing your own VPC. | `bool` | `false` | no |
| <a name="input_extra_env"></a> [extra\_env](#input\_extra\_env) | Additional env vars appended to the cake-agents controlPlane.deployment.extraEnv. | <pre>list(object({<br/>    name  = string<br/>    value = string<br/>  }))</pre> | `[]` | no |
| <a name="input_extra_hosts"></a> [extra\_hosts](#input\_extra\_hosts) | Additional entries appended to the cake-agents controlPlane.extraHosts. The OIDC issuer host is added automatically. | `list(string)` | `[]` | no |
| <a name="input_hostname"></a> [hostname](#input\_hostname) | Apex hostname the cake-agents UI/API is served from (e.g. agents.example.com). Optional when install\_key is set, in which case hostname is discovered from Cake Console. | `string` | `null` | no |
| <a name="input_install_key"></a> [install\_key](#input\_install\_key) | Install key for Cake-hosted DNS automation. Required when zone\_id/certificate\_arn are unset. | `string` | `null` | no |
| <a name="input_istio"></a> [istio](#input\_istio) | Optional istio configuration for the cake-agents Helm chart, overriding the chart's istio values. When null, no istio block is passed and the chart defaults apply (istio disabled). Setting enabled = true also installs the mesh (istio base, istiod, ingressgateway), issues the gateway's TLS credential with cert-manager, and fronts the gateway with the ALB instead of routing the ALB straight to the cake-agents Service. gateway.name, gateway.create and authorization\_policy.create default to null, which resolves against the mesh the module installs rather than the chart defaults: the module renders a wildcard-host Gateway in istio-system (create = false, name = istio-system/cake-agents-gateway) because the chart's host-scoped Gateway cannot serve an ALB, which sends no SNI, and the chart's ingress AuthorizationPolicies stay off because the module's istiod configures no oauth2-proxy extension provider. Set gateway.name to namespace/name to bind the VirtualService to a different, shared Gateway -- only sensible with a wildcard-host Gateway or a front end that does send SNI. Each outbound\_allowlist entry becomes a ServiceEntry, and a non-empty list also enforces REGISTRY\_ONLY outbound traffic via a Sidecar resource. | <pre>object({<br/>    enabled = optional(bool, false)<br/>    inject  = optional(bool, true)<br/>    gateway = optional(object({<br/>      name            = optional(string)<br/>      create          = optional(bool)<br/>      credential_name = optional(string, "istio-gateway-certificate-tls")<br/>    }), {})<br/>    authorization_policy = optional(object({<br/>      create = optional(bool)<br/>    }), {})<br/>    outbound_allowlist = optional(list(object({<br/>      name  = string<br/>      hosts = list(string)<br/>      ports = optional(list(object({<br/>        name     = optional(string)<br/>        number   = number<br/>        protocol = optional(string, "TLS")<br/>      })))<br/>    })), [])<br/>  })</pre> | `null` | no |
| <a name="input_istio_image_hub"></a> [istio\_image\_hub](#input\_istio\_image\_hub) | Overrides the registry istiod and its injected sidecars and gateways pull istio images from (global.hub), e.g. a Docker Hub pull-through cache managed elsewhere in the account. When null, it is the Docker Hub pull-through cache if docker\_hub\_credential\_arn is set, otherwise docker.io/istio. | `string` | `null` | no |
| <a name="input_kubernetes_version"></a> [kubernetes\_version](#input\_kubernetes\_version) | EKS Kubernetes minor version. | `string` | `"1.35"` | no |
| <a name="input_name"></a> [name](#input\_name) | Cluster name. Used for the EKS cluster, VPC (when created), KMS aliases, and the karpenter.sh/discovery tag value. | `string` | n/a | yes |
| <a name="input_nat_gateway_per_az"></a> [nat\_gateway\_per\_az](#input\_nat\_gateway\_per\_az) | When creating a VPC, provision one NAT gateway per AZ. Ignored when bringing your own VPC. | `bool` | `false` | no |
| <a name="input_oidc"></a> [oidc](#input\_oidc) | Optional OIDC configuration for the cake-agents Helm chart. | <pre>object({<br/>    provider_id   = string<br/>    domain        = string<br/>    issuer        = string<br/>    client_id     = string<br/>    public_client = bool<br/>    client_secret = optional(string)<br/>    scopes        = optional(list(string))<br/>  })</pre> | `null` | no |
| <a name="input_password_auth_enabled"></a> [password\_auth\_enabled](#input\_password\_auth\_enabled) | Set to true to enable email/password authentication in addition to OIDC. This allows users to log in with an email and password (managed by Cake) instead of an OIDC token. | `bool` | `true` | no |
| <a name="input_private_subnet_ids"></a> [private\_subnet\_ids](#input\_private\_subnet\_ids) | Private subnet IDs for bring-your-own VPC. Auto-tagged for Karpenter discovery. | `list(string)` | `[]` | no |
| <a name="input_public_subnet_ids"></a> [public\_subnet\_ids](#input\_public\_subnet\_ids) | Public subnet IDs for bring-your-own VPC. Auto-tagged for ALB discovery. | `list(string)` | `[]` | no |
| <a name="input_registry"></a> [registry](#input\_registry) | OCI registry to pull the chart from. Only required when enable\_ecr\_pull\_through is false. | `string` | `null` | no |
| <a name="input_s3_bucket_name_prefix"></a> [s3\_bucket\_name\_prefix](#input\_s3\_bucket\_name\_prefix) | Prefix for the generated S3 bucket name used by cake-agents object storage. When null, a prefix is generated from name and truncated as needed. With account-regional bucket namespace, the maximum length is 22 minus the AWS region name length. | `string` | `null` | no |
| <a name="input_s3_force_destroy"></a> [s3\_force\_destroy](#input\_s3\_force\_destroy) | Whether to force-destroy the cake-agents S3 bucket even when it contains objects. | `bool` | `false` | no |
| <a name="input_s3_prefix"></a> [s3\_prefix](#input\_s3\_prefix) | Prefix inside the S3 bucket used by cake-agents. | `string` | `"sessions"` | no |
| <a name="input_slack"></a> [slack](#input\_slack) | Optional Slack credentials for the cake-agents Helm chart. | <pre>object({<br/>    signing_secret = string<br/>    bot_token      = string<br/>  })</pre> | `null` | no |
| <a name="input_vpc_cidr"></a> [vpc\_cidr](#input\_vpc\_cidr) | CIDR block for a new VPC. Mutually exclusive with vpc\_id. | `string` | `null` | no |
| <a name="input_vpc_flow_logs_retention_in_days"></a> [vpc\_flow\_logs\_retention\_in\_days](#input\_vpc\_flow\_logs\_retention\_in\_days) | Number of days to retain VPC Flow Logs in CloudWatch Logs when enable\_vpc\_flow\_logs is true. Ignored when bringing your own VPC. | `number` | `365` | no |
| <a name="input_vpc_id"></a> [vpc\_id](#input\_vpc\_id) | Existing VPC ID. When set, also provide private\_subnet\_ids and public\_subnet\_ids. Mutually exclusive with vpc\_cidr. | `string` | `null` | no |
| <a name="input_zone_id"></a> [zone\_id](#input\_zone\_id) | Existing Route53 hosted zone ID for hostname. If null, a new zone is created (and you must delegate it from the parent zone — see the nameservers output). | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_acm_validation_records"></a> [acm\_validation\_records](#output\_acm\_validation\_records) | ACM validation CNAMEs for the install\_key flow (informational). Null when bringing your own DNS with certificate\_arn. |
| <a name="output_cluster_certificate_authority_data"></a> [cluster\_certificate\_authority\_data](#output\_cluster\_certificate\_authority\_data) | Base64-encoded certificate authority data for the EKS cluster. |
| <a name="output_cluster_endpoint"></a> [cluster\_endpoint](#output\_cluster\_endpoint) | EKS cluster API endpoint. |
| <a name="output_cluster_name"></a> [cluster\_name](#output\_cluster\_name) | EKS cluster name. |
| <a name="output_hostname"></a> [hostname](#output\_hostname) | Apex hostname for cake-agents. |
| <a name="output_nameservers"></a> [nameservers](#output\_nameservers) | Deprecated: nameserver delegation output from the legacy module-managed DNS flow. Always null in the install\_key and bring-your-own DNS flows. |
| <a name="output_nameservers_bind"></a> [nameservers\_bind](#output\_nameservers\_bind) | Deprecated: nameserver delegation output from the legacy module-managed DNS flow. Always null in the install\_key and bring-your-own DNS flows. |
| <a name="output_s3_bucket_arn"></a> [s3\_bucket\_arn](#output\_s3\_bucket\_arn) | ARN of the S3 bucket provisioned for cake-agents object storage. Null when S3 object storage is disabled. |
| <a name="output_s3_bucket_name"></a> [s3\_bucket\_name](#output\_s3\_bucket\_name) | Name of the S3 bucket provisioned for cake-agents object storage. Null when S3 object storage is disabled. |
| <a name="output_vpc_id"></a> [vpc\_id](#output\_vpc\_id) | ID of the VPC the cluster runs in. |
<!-- END_TF_DOCS -->
