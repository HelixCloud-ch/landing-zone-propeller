# Security Hub has its own designation API, per Region. It also registers the
# account in Organizations, so no generic registration for securityhub.
resource "aws_securityhub_organization_admin_account" "this" {
  for_each = local.securityhub_admin_account_id == "" ? toset([]) : toset(var.securityhub_admin_regions)

  region           = each.value
  admin_account_id = local.securityhub_admin_account_id
}

# AWS Backup has no designation API of its own: generic Organizations registration.
resource "aws_organizations_delegated_administrator" "backup" {
  count = local.backup_admin_account_id == "" ? 0 : 1

  account_id        = local.backup_admin_account_id
  service_principal = "backup.amazonaws.com"
}
