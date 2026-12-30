# The baseline of one account: the same set in the management account and in every member account. It uses the
# provider it is given, so the caller points an aliased provider at each member account.

resource "aws_ebs_encryption_by_default" "this" {
  for_each = var.regions

  region  = each.key
  enabled = true
}

resource "aws_ebs_snapshot_block_public_access" "this" {
  for_each = var.regions

  region = each.key
  state  = "block-all-sharing"
}

resource "aws_ec2_instance_metadata_defaults" "this" {
  for_each = var.regions

  region      = each.key
  http_tokens = "required"
}

resource "aws_accessanalyzer_analyzer" "external_access" {
  for_each = var.regions

  region        = each.key
  analyzer_name = "external-access"
  type          = "ACCOUNT"
}

resource "aws_s3_account_public_access_block" "this" {
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_account_alternate_contact" "security" {
  alternate_contact_type = "SECURITY"

  name          = var.security_contact.name
  title         = var.security_contact.title
  email_address = var.security_contact.email
  phone_number  = var.security_contact.phone
}
