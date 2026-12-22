resource "aws_s3_bucket" "cake_agents" {
  count = var.enable_s3_object_storage ? 1 : 0

  bucket_prefix    = local.s3_bucket_name_prefix
  bucket_namespace = "account-regional"
  force_destroy    = var.s3_force_destroy

  lifecycle {
    precondition {
      condition     = length(local.s3_bucket_name_prefix) <= local.s3_bucket_name_prefix_max_length
      error_message = "s3_bucket_name_prefix must be ${local.s3_bucket_name_prefix_max_length} characters or fewer in ${data.aws_region.current.region} when using bucket_namespace = \"account-regional\"."
    }
  }
}

data "aws_iam_policy_document" "cake_agents_s3" {
  count = var.enable_s3_object_storage ? 1 : 0

  statement {
    sid = "ListBucket"
    actions = [
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
    ]
    resources = [aws_s3_bucket.cake_agents[0].arn]
  }

  statement {
    sid = "ReadWriteObjects"
    actions = [
      "s3:AbortMultipartUpload",
      "s3:GetObject",
      "s3:ListMultipartUploadParts",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = ["${aws_s3_bucket.cake_agents[0].arn}/*"]
  }
}

resource "aws_iam_role_policy" "cake_agents_s3" {
  count = var.enable_s3_object_storage ? 1 : 0

  name   = "s3-object-storage"
  role   = aws_iam_role.cake_agents[0].id
  policy = data.aws_iam_policy_document.cake_agents_s3[0].json
}
