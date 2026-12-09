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

# ── Policies ─────────────────────────────────────────────────────────────────

variable "baseline" {
  type = object({
    target_root      = optional(bool, true)
    target_ou_paths  = optional(list(string), [])
    target_accounts  = optional(list(string), [])
    target_ids       = optional(list(string), [])
    regions          = list(string)
    standards        = list(string)
    enabled_controls = list(string)
    parameters = optional(map(object({
      values_json = string
      locked      = optional(bool, true)
    })), {})
  })
  description = <<-EOT
    Mandatory policy for every account under its targets. Null creates no
    baseline. Parameter values are JSON strings. See README for the fields.
  EOT
  default     = null

  validation {
    condition = var.baseline == null ? true : (
      var.baseline.target_root ||
      length(var.baseline.target_ou_paths) + length(var.baseline.target_accounts) + length(var.baseline.target_ids) > 0
    )
    error_message = "The baseline needs a target: target_root = true or at least one of target_ou_paths, target_accounts, target_ids."
  }

  validation {
    condition = var.baseline == null ? true : (
      !var.baseline.target_root ||
      length(var.baseline.target_ou_paths) + length(var.baseline.target_accounts) + length(var.baseline.target_ids) == 0
    )
    error_message = "With target_root = true, leave target_ou_paths, target_accounts and target_ids empty."
  }

  validation {
    condition = var.baseline == null ? true : alltrue([
      for c, p in var.baseline.parameters : can(keys(jsondecode(p.values_json)))
    ])
    error_message = "Every parameters values_json must be a JSON object with at least one parameter, e.g. {\"daysToExpiration\": 30}."
  }
}

variable "policies" {
  type = map(object({
    description      = optional(string)
    target_ou_paths  = optional(list(string), [])
    target_accounts  = optional(list(string), [])
    target_ids       = optional(list(string), [])
    standards        = optional(list(string), [])
    enabled_controls = optional(list(string), [])
    parameters = optional(map(object({
      values_json = string
    })), {})
  }))
  description = <<-EOT
    Layer policies keyed by name (part of the policy name). A layer adds
    standards, controls and parameter values; it never removes any.
  EOT
  default     = {}

  validation {
    condition = alltrue(flatten([
      for k, p in var.policies : [
        for c, v in p.parameters : can(keys(jsondecode(v.values_json)))
      ]
    ]))
    error_message = "Every parameters values_json must be a JSON object with at least one parameter, e.g. {\"daysToExpiration\": 30}."
  }
}

variable "policies_path" {
  type        = string
  description = "Directory of layer files (one <key>.yaml per layer), relative to the terraform directory."
  default     = "policies"
}

variable "name_prefix" {
  type        = string
  description = "Prefix of the policy names: <prefix>-baseline and <prefix>-<layer key>."
  default     = "securityhub-cspm"

  validation {
    condition     = can(regex("^[A-Za-z0-9-]{1,40}$", var.name_prefix))
    error_message = "name_prefix must match ^[A-Za-z0-9-]{1,40}$."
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
