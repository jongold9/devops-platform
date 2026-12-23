# Run once with local state: creates the state bucket and the CI role.
terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "eu-central-1"
}

variable "state_bucket" {
  description = "Globally unique name for the Terraform state bucket"
  type        = string
}

variable "github_subject" {
  description = "OIDC subject allowed to assume the CI role, e.g. repo:OWNER/REPO:pull_request"
  type        = string

  validation {
    condition     = startswith(var.github_subject, "repo:") && !strcontains(var.github_subject, "*")
    error_message = "github_subject must name one repository, without wildcards."
  }
}

resource "aws_s3_bucket" "state" {
  bucket = var.state_bucket

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "ci_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [var.github_subject]
    }
  }
}

resource "aws_iam_role" "ci_plan" {
  name               = "devops-platform-ci-plan"
  assume_role_policy = data.aws_iam_policy_document.ci_trust.json
}

# CI can only plan. Apply stays a deliberate manual step.
# The managed ReadOnlyAccess policy would expose every bucket and parameter in the account.
data "aws_iam_policy_document" "ci_plan" {
  statement {
    sid       = "ReadState"
    actions   = ["s3:ListBucket", "s3:GetObject"]
    resources = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"]
  }

  statement {
    sid       = "ReadUbuntuAmiId"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:eu-central-1::parameter/aws/service/canonical/ubuntu/*"]
  }

  statement {
    sid       = "RefreshNetworkAndNode"
    actions   = ["ec2:Describe*"]
    resources = ["*"] # Describe actions do not support resource-level permissions
  }
}

resource "aws_iam_role_policy" "ci_plan" {
  name   = "terraform-plan"
  role   = aws_iam_role.ci_plan.id
  policy = data.aws_iam_policy_document.ci_plan.json
}

output "ci_role_arn" {
  description = "Set as the AWS_ROLE_ARN repository variable"
  value       = aws_iam_role.ci_plan.arn
}
