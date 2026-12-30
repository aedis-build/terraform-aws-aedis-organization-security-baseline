data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}
data "aws_organizations_organization" "this" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  org        = data.aws_organizations_organization.this
  root_id    = local.org.roots[0].id

  # The role Organizations creates in every member account, assumed only from the management account: the one
  # principal that may change the account baseline, because it is how this module applies it.
  access_role     = "OrganizationAccountAccessRole"
  access_role_arn = "arn:${local.partition}:iam::*:role/${local.access_role}"

  trail_name  = "organization-trail"
  trail_arn   = "arn:${local.partition}:cloudtrail:${data.aws_region.current.region}:${local.account_id}:trail/${local.trail_name}"
  bucket_name = "cloudtrail-logs-org-${local.account_id}"
  bucket_arn  = "arn:${local.partition}:s3:::${local.bucket_name}"

  # Service control policies. They bind every member account and never the management account.
  policies = {
    baseline-protection = {
      description = "Keeps the security baseline from being undone inside a member account."
      statements = [
        {
          Sid      = "DenyLeaveOrganization"
          Effect   = "Deny"
          Action   = "organizations:LeaveOrganization"
          Resource = "*"
        },
        {
          Sid    = "ProtectCloudTrail"
          Effect = "Deny"
          Action = [
            "cloudtrail:CreateTrail",
            "cloudtrail:DeleteTrail",
            "cloudtrail:PutEventSelectors",
            "cloudtrail:StopLogging",
            "cloudtrail:UpdateTrail",
          ]
          Resource = "*"
        },
        {
          Sid    = "ProtectBaseline"
          Effect = "Deny"
          Action = [
            "access-analyzer:ApplyArchiveRule",
            "access-analyzer:CreateArchiveRule",
            "access-analyzer:DeleteAnalyzer",
            "access-analyzer:UpdateArchiveRule",
            "access-analyzer:UpdateFindings",
            "account:EnableRegion",
            "ec2:CreateDefaultSubnet",
            "ec2:CreateDefaultVpc",
            "ec2:DisableEbsEncryptionByDefault",
            "ec2:DisableSnapshotBlockPublicAccess",
          ]
          Resource = "*"
        },
        {
          # Settings the account baseline sets and an account administrator could otherwise weaken in one call.
          Sid    = "ProtectAccountSettings"
          Effect = "Deny"
          Action = [
            "account:DeleteAlternateContact",
            "account:PutAlternateContact",
            "ec2:EnableSnapshotBlockPublicAccess",
            "ec2:ModifyInstanceMetadataDefaults",
            "s3:PutAccountPublicAccessBlock",
          ]
          Resource  = "*"
          Condition = { ArnNotLike = { "aws:PrincipalArn" = local.access_role_arn } }
        },
        {
          # Without this, an administrator rewrites the trust of the role, or creates it where it does not exist,
          # and uses the exception above.
          Sid    = "ProtectAccessRole"
          Effect = "Deny"
          Action = [
            "iam:AttachRolePolicy",
            "iam:CreateRole",
            "iam:DeleteRole",
            "iam:DeleteRolePolicy",
            "iam:DetachRolePolicy",
            "iam:PutRolePermissionsBoundary",
            "iam:PutRolePolicy",
            "iam:UpdateAssumeRolePolicy",
            "iam:UpdateRole",
          ]
          Resource  = local.access_role_arn
          Condition = { ArnNotLike = { "aws:PrincipalArn" = local.access_role_arn } }
        },
        {
          Sid       = "RequireImdsV2"
          Effect    = "Deny"
          Action    = "ec2:RunInstances"
          Resource  = "arn:${local.partition}:ec2:*:*:instance/*"
          Condition = { StringNotEquals = { "ec2:MetadataHttpTokens" = "required" } }
        },
        {
          # The AWS example policy: an existing instance cannot be moved back to IMDSv1.
          Sid      = "KeepImdsV2"
          Effect   = "Deny"
          Action   = "ec2:ModifyInstanceMetadataOptions"
          Resource = "arn:${local.partition}:ec2:*:*:instance/*"
          Condition = {
            StringNotEquals = { "ec2:Attribute/HttpTokens" = "required" }
            Null            = { "ec2:Attribute/HttpTokens" = "false" }
          }
        },
        {
          # Credentials an instance got through IMDSv1 are refused, whoever launched the instance.
          Sid       = "RequireImdsV2Credentials"
          Effect    = "Deny"
          Action    = "*"
          Resource  = "*"
          Condition = { NumericLessThan = { "ec2:RoleDelivery" = "2.0" } }
        },
        {
          Sid    = "DenyIamUsersAndKeys"
          Effect = "Deny"
          Action = [
            "iam:CreateAccessKey",
            "iam:CreateLoginProfile",
            "iam:CreateServiceSpecificCredential",
            "iam:CreateUser",
          ]
          Resource = "*"
          # A root session started from the management account may still recover the root password of a member.
          Condition = { Null = { "aws:AssumedRoot" = "true" } }
        },
      ]
    }

    # The exempt list is the one of the AWS example "Deny access to AWS based on the requested AWS Region"
    # (aws-samples/service-control-policy-examples), plus the account and billing consoles, which are global.
    region-allowlist = {
      description = "Denies every regional service outside the allowed regions."
      statements = [
        {
          Sid    = "DenyOutsideAllowedRegions"
          Effect = "Deny"
          NotAction = [
            "a4b:*",
            "account:*",
            "acm:*",
            "aws-marketplace-management:*",
            "aws-marketplace:*",
            "aws-portal:*",
            "billing:*",
            "budgets:*",
            "ce:*",
            "chime:*",
            "cloudfront:*",
            "config:*",
            "cur:*",
            "directconnect:*",
            "ec2:DescribeRegions",
            "ec2:DescribeTransitGateways",
            "ec2:DescribeVpnGateways",
            "fms:*",
            "freetier:*",
            "globalaccelerator:*",
            "health:*",
            "iam:*",
            "importexport:*",
            "invoicing:*",
            "kms:*",
            "mobileanalytics:*",
            "networkmanager:*",
            "organizations:*",
            "payments:*",
            "pricing:*",
            "route53-recovery-cluster:*",
            "route53-recovery-control-config:*",
            "route53-recovery-readiness:*",
            "route53:*",
            "route53domains:*",
            "s3:GetAccountPublic*",
            "s3:ListAllMyBuckets",
            "s3:ListMultiRegionAccessPoints",
            "s3:PutAccountPublic*",
            "shield:*",
            "sts:*",
            "support:*",
            "tax:*",
            "trustedadvisor:*",
            "waf-regional:*",
            "waf:*",
            "wafv2:*",
            "wellarchitected:*",
          ]
          Resource  = "*"
          Condition = { StringNotEquals = { "aws:RequestedRegion" = sort(var.allowed_regions) } }
        },
      ]
    }

    # The AWS example "Prevent root credentials management in member accounts": the root user is denied everything,
    # and a root session started from the management account (aws:AssumedRoot present) is left alone.
    deny-root-user = {
      description = "Denies every action of the root user of a member account, except in a root session started from the management account."
      statements = [
        {
          Sid      = "DenyRootUser"
          Effect   = "Deny"
          Action   = "*"
          Resource = "*"
          Condition = {
            ArnLike = { "aws:PrincipalArn" = "arn:${local.partition}:iam::*:root" }
            Null    = { "aws:AssumedRoot" = "true" }
          }
        },
      ]
    }
  }

  budget_alerts = var.budget == null ? {} : {
    actual-50      = { type = "ACTUAL", threshold = 50 }
    actual-80      = { type = "ACTUAL", threshold = 80 }
    actual-100     = { type = "ACTUAL", threshold = 100 }
    forecasted-100 = { type = "FORECASTED", threshold = 100 }
  }
}

# Root access of the member accounts: managed from here, so they hold no root password, key or MFA device.
resource "aws_iam_organizations_features" "this" {
  enabled_features = ["RootCredentialsManagement", "RootSessions"]

  lifecycle {
    precondition {
      condition     = local.org.master_account_id == local.account_id
      error_message = "Apply this module with credentials of the management account of the organization."
    }
    precondition {
      condition     = contains(local.org.aws_service_access_principals, "iam.amazonaws.com")
      error_message = "Enable trusted access for IAM first: aws organizations enable-aws-service-access --service-principal iam.amazonaws.com"
    }
  }
}

resource "aws_organizations_policy" "this" {
  for_each = local.policies

  name        = each.key
  description = each.value.description
  type        = "SERVICE_CONTROL_POLICY"
  content     = jsonencode({ Version = "2012-10-17", Statement = each.value.statements })

  lifecycle {
    precondition {
      condition     = contains(local.org.enabled_policy_types, "SERVICE_CONTROL_POLICY")
      error_message = "Enable service control policies first: aws organizations enable-policy-type --root-id <root id> --policy-type SERVICE_CONTROL_POLICY"
    }
  }
}

resource "aws_organizations_policy_attachment" "root" {
  for_each = aws_organizations_policy.this

  policy_id = each.value.id
  target_id = local.root_id
}

# Trail bucket: private, TLS only, written only by the organization trail.
resource "aws_s3_bucket" "trail" {
  bucket = local.bucket_name
}

resource "aws_s3_bucket_public_access_block" "trail" {
  bucket                  = aws_s3_bucket.trail.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "trail" {
  bucket = aws_s3_bucket.trail.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "trail" {
  bucket = aws_s3_bucket.trail.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Versioning keeps a deleted or overwritten log recoverable for the retention period.
resource "aws_s3_bucket_versioning" "trail" {
  bucket = aws_s3_bucket.trail.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "trail" {
  bucket = aws_s3_bucket.trail.id

  rule {
    id     = "expire"
    status = "Enabled"
    filter {}

    expiration {
      days = var.logs_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = var.logs_retention_days
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.trail]
}

resource "aws_s3_bucket_policy" "trail" {
  bucket = aws_s3_bucket.trail.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "TlsOnly"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [local.bucket_arn, "${local.bucket_arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Sid       = "TrailAclCheck"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:GetBucketAcl"
        Resource  = local.bucket_arn
        Condition = { StringEquals = { "aws:SourceArn" = local.trail_arn } }
      },
      {
        Sid       = "TrailWrite"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource = [
          "${local.bucket_arn}/AWSLogs/${local.account_id}/*",
          "${local.bucket_arn}/AWSLogs/${local.org.id}/*",
        ]
        Condition = {
          StringEquals = {
            "aws:SourceArn" = local.trail_arn
            "s3:x-amz-acl"  = "bucket-owner-full-control"
          }
        }
      },
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.trail]
}

resource "aws_cloudtrail" "organization" {
  name           = local.trail_name
  s3_bucket_name = aws_s3_bucket.trail.id

  is_organization_trail         = true
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true

  lifecycle {
    precondition {
      condition     = contains(local.org.aws_service_access_principals, "cloudtrail.amazonaws.com")
      error_message = "Enable trusted access for CloudTrail first: aws organizations enable-aws-service-access --service-principal cloudtrail.amazonaws.com"
    }
  }

  depends_on = [aws_s3_bucket_policy.trail]
}

# One budget for the whole organization. It warns; it stops nothing.
resource "aws_budgets_budget" "organization" {
  count = var.budget == null ? 0 : 1

  name         = "organization-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.budget.monthly_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = local.budget_alerts

    content {
      comparison_operator        = "GREATER_THAN"
      notification_type          = notification.value.type
      threshold                  = notification.value.threshold
      threshold_type             = "PERCENTAGE"
      subscriber_email_addresses = var.budget.alert_emails
    }
  }
}

resource "aws_organizations_account" "this" {
  for_each = var.accounts

  name      = each.key
  email     = each.value.email
  role_name = local.access_role
  tags      = each.value.tags

  close_on_deletion = false

  lifecycle {
    # Organizations has no API to read the role name back, so an imported account would always show a change.
    ignore_changes = [role_name]
    # Removing or renaming an entry would take the account out of the organization, and out of the policies and the
    # trail with it. To let an account go on purpose, remove it from the state first.
    prevent_destroy = true
  }

  # An account must be born under the centralized root access and the policies, never before them.
  depends_on = [aws_iam_organizations_features.this, aws_organizations_policy_attachment.root]
}

# The management account gets the same account baseline as the members.
module "management" {
  source = "./modules/account"

  regions          = var.allowed_regions
  security_contact = var.security_contact
}
