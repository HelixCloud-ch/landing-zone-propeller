locals {
  # A registry input that is empty or missing arrives as "": no designation.
  securityhub_admin_account_id = var.securityhub_admin_account_id == null ? "" : var.securityhub_admin_account_id
  backup_admin_account_id      = var.backup_admin_account_id == null ? "" : var.backup_admin_account_id
}
