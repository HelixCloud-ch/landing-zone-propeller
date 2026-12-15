output "securityhub_admin_account_id" {
  description = "Security Hub delegated administrator account ID. Null without a designation."
  value       = one(distinct([for r in aws_securityhub_organization_admin_account.this : r.admin_account_id]))
}

output "securityhub_admin_regions" {
  description = "Regions with a Security Hub administrator designation."
  value       = sort(keys(aws_securityhub_organization_admin_account.this))
}

output "backup_admin_account_id" {
  description = "AWS Backup delegated administrator account ID. Null without a designation."
  value       = one(aws_organizations_delegated_administrator.backup[*].account_id)
}
