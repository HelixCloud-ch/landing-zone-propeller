variable "region" {
  type        = string
  description = "AWS region for the management account provider."

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]$", var.region))
    error_message = "Region must be a valid AWS region code (e.g. eu-central-2)."
  }
}

# ── Security Hub ─────────────────────────────────────────────────────────────

variable "securityhub_admin_account_id" {
  type        = string
  description = "Security Hub delegated administrator account ID. Null or empty: no designation."
  default     = null

  validation {
    condition     = var.securityhub_admin_account_id == null ? true : can(regex("^([0-9]{12})?$", var.securityhub_admin_account_id))
    error_message = "securityhub_admin_account_id must be a 12-digit account ID, empty or null."
  }
}

variable "securityhub_admin_regions" {
  type        = list(string)
  description = "Regions where the Security Hub administrator is designated. Required with the account ID."
  default     = []

  validation {
    condition     = alltrue([for r in var.securityhub_admin_regions : can(regex("^[a-z]{2}-[a-z]+-[0-9]$", r))])
    error_message = "Every Region must be a valid AWS Region code (e.g. eu-central-2)."
  }

  validation {
    condition     = length(distinct(var.securityhub_admin_regions)) == length(var.securityhub_admin_regions)
    error_message = "securityhub_admin_regions has duplicates."
  }

  validation {
    condition     = (var.securityhub_admin_account_id == null || var.securityhub_admin_account_id == "") == (length(var.securityhub_admin_regions) == 0)
    error_message = "Set securityhub_admin_regions together with securityhub_admin_account_id, and leave both empty for no designation."
  }
}

# ── AWS Backup ───────────────────────────────────────────────────────────────

variable "backup_admin_account_id" {
  type        = string
  description = "AWS Backup delegated administrator account ID. Null or empty: no designation."
  default     = null

  validation {
    condition     = var.backup_admin_account_id == null ? true : can(regex("^([0-9]{12})?$", var.backup_admin_account_id))
    error_message = "backup_admin_account_id must be a 12-digit account ID, empty or null."
  }
}

# ── Tags ─────────────────────────────────────────────────────────────────────

variable "tags" {
  type        = map(string)
  description = "Per-project tags applied to all resources via provider default_tags."
  default     = {}
}

variable "consumer_tags" {
  type        = map(string)
  description = "Pipeline-wide tags applied to all resources via provider default_tags."
  default     = {}
}

variable "propeller_tags" {
  type        = map(string)
  description = "Framework-managed tags applied to all resources via provider default_tags."
  default     = {}
}
