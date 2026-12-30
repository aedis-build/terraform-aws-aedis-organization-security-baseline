# What to import when the baseline already exists. Replace every ID with the real one, run `terraform plan`, read the
# whole plan (nothing should be destroyed or replaced), apply, and then delete this file.
#
# IDs here are placeholders: 111111111111 is the management account, 222222222222 the member account.
#   aws organizations list-roots --query 'Roots[0].Id'
#   aws organizations list-policies --filter SERVICE_CONTROL_POLICY --query 'Policies[].[Name,Id]'
#
# A policy with another name (for example region-allowlist-us-east-1) is imported under the module's name and
# renamed in place by the apply. A policy that does not exist yet (deny-root-user, usually) needs no import.
#
# For a region other than the provider's, append it to the ID: id = "default@sa-east-1".
# aws_ec2_instance_metadata_defaults cannot be imported; the apply just sets it again.

# Organization

import {
  to = module.baseline.aws_iam_organizations_features.this
  id = "o-example123"
}

import {
  to = module.baseline.aws_organizations_policy.this["baseline-protection"]
  id = "p-11111111"
}

import {
  to = module.baseline.aws_organizations_policy_attachment.root["baseline-protection"]
  id = "r-abcd:p-11111111"
}

import {
  to = module.baseline.aws_organizations_policy.this["region-allowlist"]
  id = "p-22222222"
}

import {
  to = module.baseline.aws_organizations_policy_attachment.root["region-allowlist"]
  id = "r-abcd:p-22222222"
}

import {
  to = module.baseline.aws_s3_bucket.trail
  id = "cloudtrail-logs-org-111111111111"
}

import {
  to = module.baseline.aws_s3_bucket_public_access_block.trail
  id = "cloudtrail-logs-org-111111111111"
}

import {
  to = module.baseline.aws_s3_bucket_policy.trail
  id = "cloudtrail-logs-org-111111111111"
}

import {
  to = module.baseline.aws_s3_bucket_lifecycle_configuration.trail
  id = "cloudtrail-logs-org-111111111111"
}

import {
  to = module.baseline.aws_cloudtrail.organization
  id = "arn:aws:cloudtrail:us-east-1:111111111111:trail/organization-trail"
}

import {
  to = module.baseline.aws_budgets_budget.organization[0]
  id = "111111111111:organization-monthly"
}

import {
  to = module.baseline.aws_organizations_account.this["aedis"]
  id = "222222222222"
}

# Management account

import {
  to = module.baseline.module.management.aws_ebs_encryption_by_default.this["us-east-1"]
  id = "default"
}

import {
  to = module.baseline.module.management.aws_ebs_snapshot_block_public_access.this["us-east-1"]
  id = "default"
}

import {
  to = module.baseline.module.management.aws_accessanalyzer_analyzer.external_access["us-east-1"]
  id = "external-access"
}

import {
  to = module.baseline.module.management.aws_s3_account_public_access_block.this
  id = "111111111111"
}

import {
  to = module.baseline.module.management.aws_account_alternate_contact.security
  id = "SECURITY"
}

# Member account

import {
  to = module.aedis.aws_ebs_encryption_by_default.this["us-east-1"]
  id = "default"
}

import {
  to = module.aedis.aws_ebs_snapshot_block_public_access.this["us-east-1"]
  id = "default"
}

import {
  to = module.aedis.aws_accessanalyzer_analyzer.external_access["us-east-1"]
  id = "external-access"
}

import {
  to = module.aedis.aws_s3_account_public_access_block.this
  id = "222222222222"
}

import {
  to = module.aedis.aws_account_alternate_contact.security
  id = "SECURITY"
}
