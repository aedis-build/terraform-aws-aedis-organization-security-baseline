output "organization_id" {
  description = "ID of the organization."
  value       = local.org.id
}

output "account_ids" {
  description = "ID of each member account created by the module, by name: what the provider of that account assumes its role in."
  value       = { for name, account in aws_organizations_account.this : name => account.id }
}

output "policy_ids" {
  description = "ID of each service control policy, by name."
  value       = { for name, policy in aws_organizations_policy.this : name => policy.id }
}

output "trail_arn" {
  description = "ARN of the organization trail."
  value       = aws_cloudtrail.organization.arn
}

output "trail_bucket" {
  description = "Name of the bucket that holds the trail logs."
  value       = aws_s3_bucket.trail.id
}
