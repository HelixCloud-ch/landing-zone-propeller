variable "region" {
  type        = string
  description = "AWS region for the management account provider."

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]$", var.region))
    error_message = "Region must be a valid AWS region code (e.g. eu-central-2)."
  }
}

# ── Pipeline inputs ──────────────────────────────────────────────────────────

variable "ou_ids" {
  type        = map(string)
  description = "Map of OU path to OU ID, from @landing-zone/workload-parameters.ou_ids. Resolves target_ou_paths."
  default     = {}
}

variable "workload_account_ids" {
  type        = map(string)
  description = "Account name to ID, from @landing-zone/workload-parameters.account_ids. Resolves target_accounts."
  default     = {}
}

variable "landing_zone_account_ids" {
  type        = map(string)
  description = "Account name to ID, from @landing-zone/accounts.account_ids. Resolves target_accounts."
  default     = {}

  validation {
    condition = length(setintersection(
      [for n in keys(var.workload_account_ids) : lower(replace(n, " ", "-"))],
      [for n in keys(var.landing_zone_account_ids) : lower(replace(n, " ", "-"))],
    )) == 0
    error_message = "An account name appears in both workload_account_ids and landing_zone_account_ids."
  }
}

# ── Targets ──────────────────────────────────────────────────────────────────

variable "target_ou_paths" {
  type        = list(string)
  description = "OU paths to attach to. Resolved through ou_ids."
  default     = []

  validation {
    condition     = alltrue([for p in var.target_ou_paths : contains(keys(var.ou_ids), p)])
    error_message = "OU paths not found in ou_ids: ${join(", ", [for p in var.target_ou_paths : p if !contains(keys(var.ou_ids), p)])}."
  }
}

variable "target_accounts" {
  type        = list(string)
  description = "Account names (lowercase, hyphens for spaces) to attach to. Resolved through the account maps."
  default     = []

  validation {
    condition = alltrue([
      for a in var.target_accounts : contains(concat(
        [for n in keys(var.workload_account_ids) : lower(replace(n, " ", "-"))],
        [for n in keys(var.landing_zone_account_ids) : lower(replace(n, " ", "-"))],
      ), a)
    ])
    error_message = "Account names not found in workload_account_ids or landing_zone_account_ids (names are lowercase, hyphens for spaces)."
  }
}

variable "target_ids" {
  type        = list(string)
  description = "Root, OU or account IDs to attach to, used as given. The pipeline passes the root ID here."
  default     = []

  validation {
    condition     = length(var.target_ids) + length(var.target_ou_paths) + length(var.target_accounts) > 0
    error_message = "Set at least one target: target_ids (for example the root ID), target_ou_paths or target_accounts."
  }
}

# ── Baseline content ─────────────────────────────────────────────────────────

variable "regions" {
  type        = list(string)
  description = "Regions where Security Hub CSPM is enabled. No child policy can change them."

  validation {
    condition     = length(var.regions) > 0
    error_message = "Set at least one Region in regions."
  }

  validation {
    condition     = alltrue([for r in var.regions : can(regex("^[a-z]{2}-[a-z]+-[0-9]$", r))])
    error_message = "Every Region must be a valid AWS Region code (e.g. eu-central-2)."
  }
}

variable "standards" {
  type        = list(string)
  description = "Standard IDs to enable, e.g. cis-aws-foundations-benchmark/v/5.0.0. Children can add, never remove."

  validation {
    condition     = length(var.standards) > 0
    error_message = "Set at least one entry in standards."
  }
}

variable "enabled_controls" {
  type        = list(string)
  description = "Control IDs to enable (allow-list), e.g. ACM.1. Children can add, never remove."

  validation {
    condition     = length(var.enabled_controls) > 0
    error_message = "Set at least one entry in enabled_controls."
  }
}

variable "parameters" {
  type = map(map(object({
    value  = optional(string)
    values = optional(list(string))
    locked = optional(bool)
  })))
  description = <<-EOT
    Control ID to parameter name to { value | values, locked }. locked
    defaults to true (layers cannot change it). See README.
  EOT
  default     = {}
}

variable "description" {
  type        = string
  description = "Description of the policy (1 to 512 characters)."
  default     = "Security Hub CSPM baseline managed by propeller."
}

# ── Naming ───────────────────────────────────────────────────────────────────

variable "name_prefix" {
  type        = string
  description = "Prefix of the policy name: <prefix>-baseline[-<suffix>]."
  default     = "securityhub-cspm"

  validation {
    condition     = can(regex("^[A-Za-z0-9-]+$", var.name_prefix))
    error_message = "name_prefix must match ^[A-Za-z0-9-]+$."
  }
}

variable "name_suffix" {
  type        = string
  description = "Optional suffix, set by the pipeline to make names unique across steps."
  default     = null

  validation {
    condition     = var.name_suffix == null ? true : can(regex("^[A-Za-z0-9-]+$", var.name_suffix))
    error_message = "name_suffix must match ^[A-Za-z0-9-]+$."
  }

  validation {
    condition     = length(join("-", compact([var.name_prefix, "baseline", var.name_suffix]))) <= 128
    error_message = "The policy name ${join("-", compact([var.name_prefix, "baseline", var.name_suffix]))} is ${length(join("-", compact([var.name_prefix, "baseline", var.name_suffix])))} characters. Organizations allows at most 128."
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
