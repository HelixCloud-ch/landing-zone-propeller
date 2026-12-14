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

# ── Layers ───────────────────────────────────────────────────────────────────

variable "policies" {
  type = map(object({
    description      = optional(string)
    target_ou_paths  = optional(list(string), [])
    target_accounts  = optional(list(string), [])
    target_ids       = optional(list(string), [])
    standards        = optional(list(string), [])
    enabled_controls = optional(list(string), [])
    parameters = optional(map(map(object({
      value  = optional(string)
      values = optional(list(string))
      locked = optional(bool)
    }))), {})
  }))
  description = <<-EOT
    Map of layer key to layer, same fields as a file in policies_path. A layer
    adds standards, controls and parameter values; it never locks. See README.
  EOT
  default     = {}
}

variable "policies_path" {
  type        = string
  description = "Directory of layer files (one <key>.yaml per layer), relative to the terraform directory."
  default     = "policies"
}

# ── Naming ───────────────────────────────────────────────────────────────────

variable "name_prefix" {
  type        = string
  description = "Prefix of the policy names: <prefix>-<layer key>[-<suffix>]."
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
    condition = alltrue([
      for k in keys(var.policies) : length(join("-", compact([var.name_prefix, k, var.name_suffix]))) <= 128
    ])
    error_message = "Policy names longer than 128 characters: ${join(", ", [for k in keys(var.policies) : join("-", compact([var.name_prefix, k, var.name_suffix])) if length(join("-", compact([var.name_prefix, k, var.name_suffix]))) > 128])}. Shorten name_prefix, name_suffix or the layer key. Keys from files are checked by the output policy_names."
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
