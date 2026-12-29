# Plan of the module with no credentials and no network: the provider is mocked.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111111111111" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
  mock_data "aws_organizations_organization" {
    defaults = {
      id                            = "o-example123"
      master_account_id             = "111111111111"
      aws_service_access_principals = ["cloudtrail.amazonaws.com", "iam.amazonaws.com", "sso.amazonaws.com"]
      enabled_policy_types          = ["SERVICE_CONTROL_POLICY"]
      roots                         = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-example123/r-abcd", name = "Root", policy_types = [] }]
    }
  }
}

variables {
  allowed_regions  = ["us-east-1"]
  security_contact = { name = "Security", title = "Security", email = "security@example.com", phone = "+1 555 0100" }
}

run "organization_defaults" {
  command = plan

  assert {
    condition     = toset(keys(aws_organizations_policy.this)) == toset(["baseline-protection", "deny-root-user", "region-allowlist"])
    error_message = "the three service control policies exist"
  }
  assert {
    condition     = alltrue([for p in aws_organizations_policy.this : p.type == "SERVICE_CONTROL_POLICY" && length(p.content) <= 5120])
    error_message = "every policy is an SCP within the 5120 character limit"
  }
  assert {
    condition     = length(aws_organizations_policy_attachment.root) == 3 && alltrue([for a in aws_organizations_policy_attachment.root : a.target_id == "r-abcd"])
    error_message = "every policy is attached to the organization root"
  }
  assert {
    condition     = jsondecode(aws_organizations_policy.this["region-allowlist"].content).Statement[0].Condition.StringNotEquals["aws:RequestedRegion"] == ["us-east-1"]
    error_message = "the region allowlist denies everything outside allowed_regions"
  }
  assert {
    condition     = contains(jsondecode(aws_organizations_policy.this["region-allowlist"].content).Statement[0].NotAction, "iam:*")
    error_message = "global services stay exempt from the region allowlist"
  }
  assert {
    condition     = jsondecode(aws_organizations_policy.this["deny-root-user"].content).Statement[0].Condition.Null["aws:AssumedRoot"] == "true"
    error_message = "root sessions started from the management account are not denied"
  }
  assert {
    condition = alltrue([
      for action in [
        "organizations:LeaveOrganization", "cloudtrail:StopLogging", "ec2:DisableEbsEncryptionByDefault", "ec2:DisableSnapshotBlockPublicAccess",
        "access-analyzer:DeleteAnalyzer", "access-analyzer:CreateArchiveRule", "ec2:CreateDefaultVpc", "iam:CreateUser", "iam:CreateAccessKey",
        "ec2:RunInstances", "ec2:ModifyInstanceMetadataOptions",
      ] :
      contains(flatten([for s in jsondecode(aws_organizations_policy.this["baseline-protection"].content).Statement : s.Action]), action)
    ])
    error_message = "baseline-protection denies leaving, touching the trail, turning off EBS encryption or the snapshot block, silencing the analyzer, IAM users and instances without IMDSv2"
  }
  assert {
    condition = alltrue([
      for s in jsondecode(aws_organizations_policy.this["baseline-protection"].content).Statement :
      s.Condition.ArnNotLike["aws:PrincipalArn"] == "arn:aws:iam::*:role/OrganizationAccountAccessRole"
      if contains(["ProtectAccountSettings", "ProtectAccessRole"], s.Sid)
    ])
    error_message = "only the organization access role may change the account settings and the role itself"
  }
  assert {
    condition = alltrue([
      for action in ["s3:PutAccountPublicAccessBlock", "ec2:EnableSnapshotBlockPublicAccess", "ec2:ModifyInstanceMetadataDefaults", "account:PutAlternateContact"] :
      contains([for s in jsondecode(aws_organizations_policy.this["baseline-protection"].content).Statement : s.Action if s.Sid == "ProtectAccountSettings"][0], action)
    ])
    error_message = "an account administrator cannot weaken S3 Block Public Access, the snapshot block, the IMDS default or the security contact"
  }
  assert {
    condition = alltrue([
      for action in ["iam:UpdateAssumeRolePolicy", "iam:DeleteRole", "iam:PutRolePolicy", "iam:AttachRolePolicy"] :
      contains([for s in jsondecode(aws_organizations_policy.this["baseline-protection"].content).Statement : s.Action if s.Sid == "ProtectAccessRole"][0], action)
    ]) && [for s in jsondecode(aws_organizations_policy.this["baseline-protection"].content).Statement : s.Resource if s.Sid == "ProtectAccessRole"][0] == "arn:aws:iam::*:role/OrganizationAccountAccessRole"
    error_message = "the organization access role cannot be deleted, re-trusted or given other permissions from inside the account"
  }
  assert {
    condition     = [for s in jsondecode(aws_organizations_policy.this["baseline-protection"].content).Statement : s.Condition.NumericLessThan["ec2:RoleDelivery"] if s.Sid == "RequireImdsV2Credentials"][0] == "2.0"
    error_message = "credentials obtained through IMDSv1 are refused"
  }
  assert {
    condition     = toset(aws_iam_organizations_features.this.enabled_features) == toset(["RootCredentialsManagement", "RootSessions"])
    error_message = "centralized root access: credentials management and root sessions"
  }
  assert {
    condition     = aws_cloudtrail.organization.is_organization_trail && aws_cloudtrail.organization.is_multi_region_trail && aws_cloudtrail.organization.enable_log_file_validation && aws_cloudtrail.organization.include_global_service_events
    error_message = "one organization trail, all regions, with log file validation"
  }
  assert {
    condition     = aws_s3_bucket.trail.bucket == "cloudtrail-logs-org-111111111111"
    error_message = "the trail bucket carries the management account ID"
  }
  assert {
    condition     = aws_s3_bucket_public_access_block.trail.block_public_acls && aws_s3_bucket_public_access_block.trail.block_public_policy && aws_s3_bucket_public_access_block.trail.ignore_public_acls && aws_s3_bucket_public_access_block.trail.restrict_public_buckets
    error_message = "the trail bucket blocks public access"
  }
  assert {
    condition     = aws_s3_bucket_lifecycle_configuration.trail.rule[0].expiration[0].days == 90 && aws_s3_bucket_lifecycle_configuration.trail.rule[0].noncurrent_version_expiration[0].noncurrent_days == 90
    error_message = "logs expire at 90 days by default, old versions included"
  }
  assert {
    condition = alltrue([
      for s in jsondecode(aws_s3_bucket_policy.trail.policy).Statement :
      s.Effect == "Deny" || s.Condition.StringEquals["aws:SourceArn"] == "arn:aws:cloudtrail:us-east-1:111111111111:trail/organization-trail"
    ])
    error_message = "only the organization trail may write to the bucket"
  }
  assert {
    condition     = length(aws_budgets_budget.organization) == 0 && length(aws_organizations_account.this) == 0
    error_message = "no budget and no account unless asked for"
  }
}

run "account_baseline_in_every_allowed_region" {
  command = plan

  # The account baseline is the submodule the management account and every member account share.
  module {
    source = "./modules/account"
  }

  variables {
    regions = ["us-east-1", "sa-east-1"]
  }

  assert {
    condition     = toset(keys(aws_ebs_encryption_by_default.this)) == toset(["us-east-1", "sa-east-1"]) && alltrue([for r in aws_ebs_encryption_by_default.this : r.enabled])
    error_message = "EBS encryption by default in each allowed region"
  }
  assert {
    condition     = length(aws_ebs_snapshot_block_public_access.this) == 2 && alltrue([for r in aws_ebs_snapshot_block_public_access.this : r.state == "block-all-sharing"])
    error_message = "snapshot sharing blocked in each allowed region"
  }
  assert {
    condition     = length(aws_ec2_instance_metadata_defaults.this) == 2 && alltrue([for r in aws_ec2_instance_metadata_defaults.this : r.http_tokens == "required"])
    error_message = "IMDSv2 required in each allowed region"
  }
  assert {
    condition     = length(aws_accessanalyzer_analyzer.external_access) == 2 && alltrue([for r in aws_accessanalyzer_analyzer.external_access : r.type == "ACCOUNT"])
    error_message = "an external access analyzer in each allowed region"
  }
  assert {
    condition     = aws_s3_account_public_access_block.this.block_public_acls && aws_s3_account_public_access_block.this.block_public_policy && aws_s3_account_public_access_block.this.ignore_public_acls && aws_s3_account_public_access_block.this.restrict_public_buckets
    error_message = "account-level S3 Block Public Access, all four settings"
  }
  assert {
    condition     = aws_account_alternate_contact.security.alternate_contact_type == "SECURITY" && aws_account_alternate_contact.security.email_address == "security@example.com"
    error_message = "the security alternate contact"
  }
}

run "region_allowlist_follows_allowed_regions" {
  command = plan

  variables {
    allowed_regions = ["us-east-1", "sa-east-1"]
  }

  assert {
    condition     = jsondecode(aws_organizations_policy.this["region-allowlist"].content).Statement[0].Condition.StringNotEquals["aws:RequestedRegion"] == ["sa-east-1", "us-east-1"]
    error_message = "the region allowlist follows allowed_regions"
  }
}

run "budget_and_accounts" {
  command = plan

  variables {
    budget = { monthly_usd = 200, alert_emails = ["finance@example.com"] }
    accounts = {
      aedis = { email = "aws-aedis@example.com", tags = { product-line = "aedis" } }
    }
  }

  assert {
    condition     = aws_budgets_budget.organization[0].limit_amount == "200" && aws_budgets_budget.organization[0].limit_unit == "USD" && aws_budgets_budget.organization[0].time_unit == "MONTHLY"
    error_message = "a monthly budget of USD 200"
  }
  assert {
    condition = toset([for n in aws_budgets_budget.organization[0].notification : "${n.notification_type}-${n.threshold}"]) == toset(["ACTUAL-50", "ACTUAL-80", "ACTUAL-100", "FORECASTED-100"]) && alltrue([
      for n in aws_budgets_budget.organization[0].notification : toset(n.subscriber_email_addresses) == toset(["finance@example.com"])
    ])
    error_message = "alerts at 50, 80 and 100% actual and 100% forecast, to the alert e-mails"
  }
  assert {
    condition     = aws_organizations_account.this["aedis"].email == "aws-aedis@example.com" && aws_organizations_account.this["aedis"].role_name == "OrganizationAccountAccessRole" && !aws_organizations_account.this["aedis"].close_on_deletion && aws_organizations_account.this["aedis"].tags["product-line"] == "aedis"
    error_message = "the account is created with its tags and the access role, and is never closed by Terraform"
  }
}

run "refuses_a_member_account" {
  command = plan

  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "222222222222" }
  }

  expect_failures = [aws_iam_organizations_features.this]
}

run "refuses_without_service_control_policies" {
  command = plan

  override_data {
    target = data.aws_organizations_organization.this
    values = {
      id                            = "o-example123"
      master_account_id             = "111111111111"
      aws_service_access_principals = ["cloudtrail.amazonaws.com", "iam.amazonaws.com"]
      enabled_policy_types          = []
      roots                         = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-example123/r-abcd", name = "Root", policy_types = [] }]
    }
  }

  expect_failures = [aws_organizations_policy.this]
}

run "refuses_without_trusted_access" {
  command = plan

  override_data {
    target = data.aws_organizations_organization.this
    values = {
      id                            = "o-example123"
      master_account_id             = "111111111111"
      aws_service_access_principals = ["sso.amazonaws.com"]
      enabled_policy_types          = ["SERVICE_CONTROL_POLICY"]
      roots                         = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-example123/r-abcd", name = "Root", policy_types = [] }]
    }
  }

  expect_failures = [aws_iam_organizations_features.this, aws_cloudtrail.organization]
}

run "refuses_an_empty_budget" {
  command = plan

  variables {
    budget = { monthly_usd = 200, alert_emails = [] }
  }

  expect_failures = [var.budget]
}
