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
    target_root                = optional(bool, true)
    target_ou_paths            = optional(list(string), [])
    target_accounts            = optional(list(string), [])
    target_ids                 = optional(list(string), [])
    regions                    = list(string)
    standards                  = list(string)
    enabled_controls           = list(string)
    delegated_admin_account_id = optional(string)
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
    condition = var.baseline == null ? true : (
      length(var.baseline.regions) > 0 &&
      alltrue([for r in var.baseline.regions : can(regex("^[a-z]{2}-[a-z]+-[0-9]$", r))])
    )
    error_message = "regions must hold at least one valid AWS region code (e.g. eu-central-2)."
  }

  validation {
    condition = var.baseline == null ? true : (
      length(var.baseline.standards) > 0 &&
      alltrue([for s in var.baseline.standards : can(regex("^[a-z0-9-]+/v/[0-9.]+$", s))])
    )
    error_message = "standards must hold at least one ID like cis-aws-foundations-benchmark/v/5.0.0."
  }

  validation {
    condition = var.baseline == null ? true : (
      length(var.baseline.enabled_controls) > 0 &&
      alltrue([for c in var.baseline.enabled_controls : can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))])
    )
    error_message = "enabled_controls must hold at least one control ID like ACM.1."
  }

  validation {
    condition = var.baseline == null ? true : (
      var.baseline.delegated_admin_account_id == null ? true : can(regex("^[0-9]{12}$", var.baseline.delegated_admin_account_id))
    )
    error_message = "delegated_admin_account_id must be null or a 12-digit account ID."
  }

  validation {
    condition = var.baseline == null ? true : alltrue([
      for path in var.baseline.target_ou_paths : contains(keys(var.ou_ids), path)
    ])
    error_message = "Every target_ou_paths entry must be a key of ou_ids."
  }

  validation {
    condition = var.baseline == null ? true : alltrue([
      for a in var.baseline.target_accounts : contains(keys(local.account_ids), a)
    ])
    error_message = "Every target_accounts entry must be an account name from workload_account_ids or landing_zone_account_ids (lowercase, spaces as hyphens)."
  }

  validation {
    condition = var.baseline == null ? true : alltrue([
      for t in var.baseline.target_ids : can(regex("^(r-[0-9a-z]{4,32}|ou-[0-9a-z]{4,32}-[0-9a-z]{8,32}|[0-9]{12})$", t))
    ])
    error_message = "Every target_ids entry must be a root (r-...), OU (ou-...) or 12-digit account ID."
  }

  validation {
    condition = var.baseline == null ? true : alltrue([
      for c, p in var.baseline.parameters : can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))
    ])
    error_message = "Every parameters key must be a control ID like ACM.1."
  }

  validation {
    condition = var.baseline == null ? true : alltrue([
      for c, p in var.baseline.parameters : can(keys(jsondecode(p.values_json))) && length(keys(jsondecode(p.values_json))) > 0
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
    condition     = var.baseline != null || length(var.policies) > 0
    error_message = "Set baseline, policies or both."
  }

  validation {
    condition     = alltrue([for k, p in var.policies : can(regex("^[a-z0-9-]{1,40}$", k)) && k != "baseline"])
    error_message = "Policy keys must match ^[a-z0-9-]{1,40}$ and cannot be \"baseline\"."
  }

  validation {
    condition = alltrue([
      for k, p in var.policies : length(p.target_ou_paths) + length(p.target_accounts) + length(p.target_ids) > 0
    ])
    error_message = "Every policy needs at least one of target_ou_paths, target_accounts or target_ids."
  }

  validation {
    condition = alltrue([
      for k, p in var.policies : length(p.standards) + length(p.enabled_controls) + length(p.parameters) > 0
    ])
    error_message = "Every policy needs at least one of standards, enabled_controls or parameters."
  }

  validation {
    condition = alltrue(flatten([
      for k, p in var.policies : [for path in p.target_ou_paths : contains(keys(var.ou_ids), path)]
    ]))
    error_message = "Every target_ou_paths entry must be a key of ou_ids."
  }

  validation {
    condition = alltrue(flatten([
      for k, p in var.policies : [for a in p.target_accounts : contains(keys(local.account_ids), a)]
    ]))
    error_message = "Every target_accounts entry must be an account name from workload_account_ids or landing_zone_account_ids (lowercase, spaces as hyphens)."
  }

  validation {
    condition = alltrue(flatten([
      for k, p in var.policies : [
        for t in p.target_ids : can(regex("^(r-[0-9a-z]{4,32}|ou-[0-9a-z]{4,32}-[0-9a-z]{8,32}|[0-9]{12})$", t))
      ]
    ]))
    error_message = "Every target_ids entry must be a root (r-...), OU (ou-...) or 12-digit account ID."
  }

  validation {
    condition = alltrue(flatten([
      for k, p in var.policies : [for s in p.standards : can(regex("^[a-z0-9-]+/v/[0-9.]+$", s))]
    ]))
    error_message = "Every standards entry must look like cis-aws-foundations-benchmark/v/5.0.0."
  }

  validation {
    condition = alltrue(flatten([
      for k, p in var.policies : [for c in p.enabled_controls : can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))]
    ]))
    error_message = "Every enabled_controls entry must be a control ID like ACM.1."
  }

  validation {
    condition = alltrue(flatten([
      for k, p in var.policies : [for c, v in p.parameters : can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))]
    ]))
    error_message = "Every parameters key must be a control ID like ACM.1."
  }

  validation {
    condition = alltrue(flatten([
      for k, p in var.policies : [
        for c, v in p.parameters : can(keys(jsondecode(v.values_json))) && length(keys(jsondecode(v.values_json))) > 0
      ]
    ]))
    error_message = "Every parameters values_json must be a JSON object with at least one parameter, e.g. {\"daysToExpiration\": 30}."
  }
}

variable "name_prefix" {
  type        = string
  description = "Prefix of the policy names: <prefix>-baseline and <prefix>-<policies key>."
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
