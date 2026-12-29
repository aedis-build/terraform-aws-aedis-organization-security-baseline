# An organization that already has this baseline, set up by hand: the same configuration as examples/complete, plus
# imports.tf, which adopts what exists instead of creating it again.
terraform {
  required_version = ">= 1.7"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.73.0"
    }
  }
}

locals {
  allowed_regions  = ["us-east-1"]
  security_contact = { name = "Security", title = "Security", email = "security@example.com", phone = "+1 555 0100" }
}

# The management account. Credentials from the environment (AWS_PROFILE or SSO); never a profile in code.
provider "aws" {
  region = "us-east-1"
}

# One provider per member account: the role Organizations creates in it, assumed from the management account.
provider "aws" {
  alias  = "aedis"
  region = "us-east-1"

  assume_role {
    role_arn = "arn:aws:iam::${module.baseline.account_ids["aedis"]}:role/OrganizationAccountAccessRole"
  }
}

module "baseline" {
  # Outside this repository: source = "aedis-build/aedis-organization-security-baseline/aws" and
  # version = "<exact release, e.g. 1.0.0>".
  source = "../.."

  allowed_regions  = local.allowed_regions
  security_contact = local.security_contact
  budget           = { monthly_usd = 200, alert_emails = ["finance@example.com"] }

  logs_retention_days = 90

  accounts = {
    aedis = {
      email = "cloud+aws-aedis@example.com"
      tags  = { product-line = "aedis", purpose = "workloads", owner = "technology" }
    }
  }
}

# The account baseline of each member account. For a new account, apply the entry in `accounts` first and add this
# block (and its provider) in a second apply: the provider needs the account ID.
module "aedis" {
  # Outside this repository: source = "aedis-build/aedis-organization-security-baseline/aws//modules/account".
  source    = "../../modules/account"
  providers = { aws = aws.aedis }

  regions          = local.allowed_regions
  security_contact = local.security_contact
}

output "baseline" {
  value = module.baseline
}
