# The cake-agents control plane's AWS role, for S3 object storage and Bedrock web search.
locals {
  cake_agents_pod_identity = var.enable_s3_object_storage || var.bedrock_web_search.enabled

  # A cross-region inference profile invokes its foundation model in every region the profile routes to.
  bedrock_web_search_foundation_model = replace(var.bedrock_web_search.model, "/^(us|us-gov|eu|apac|global)\\./", "")
}

data "aws_iam_policy_document" "cake_agents_pod_identity_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "cake_agents" {
  count = local.cake_agents_pod_identity ? 1 : 0

  name               = "${var.name}-cake-agents"
  assume_role_policy = data.aws_iam_policy_document.cake_agents_pod_identity_assume.json
}

resource "aws_eks_pod_identity_association" "cake_agents" {
  count = local.cake_agents_pod_identity ? 1 : 0

  cluster_name    = module.eks.cluster_name
  namespace       = kubernetes_namespace_v1.cake_agents.metadata[0].name
  service_account = "cake-agents"
  role_arn        = aws_iam_role.cake_agents[0].arn
}

data "aws_iam_policy_document" "cake_agents_bedrock_web_search" {
  count = var.bedrock_web_search.enabled ? 1 : 0

  statement {
    sid     = "BedrockWebSearchModel"
    actions = ["bedrock:InvokeModel"]
    resources = [
      "arn:aws:bedrock:*:${data.aws_caller_identity.current.account_id}:inference-profile/${var.bedrock_web_search.model}",
      "arn:aws:bedrock:*::foundation-model/${local.bedrock_web_search_foundation_model}",
    ]
  }

  statement {
    sid       = "BedrockWebSearchGrounding"
    actions   = ["bedrock:InvokeTool"]
    resources = ["arn:aws:bedrock::${data.aws_caller_identity.current.account_id}:system-tool/amazon.nova_grounding"]
  }
}

resource "aws_iam_role_policy" "cake_agents_bedrock_web_search" {
  count = var.bedrock_web_search.enabled ? 1 : 0

  name   = "bedrock-web-search"
  role   = aws_iam_role.cake_agents[0].id
  policy = data.aws_iam_policy_document.cake_agents_bedrock_web_search[0].json
}
