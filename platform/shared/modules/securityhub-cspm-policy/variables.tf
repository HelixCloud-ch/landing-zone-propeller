variable "name" {
  type        = string
  description = "Policy name (1 to 128 characters). Looked up by name, so it is the identity of the policy."

  validation {
    condition     = length(var.name) >= 1 && length(var.name) <= 128
    error_message = "name must be 1 to 128 characters."
  }
}

variable "description" {
  type        = string
  description = "Policy description (1 to 512 characters)."
  default     = "Security Hub CSPM policy managed by propeller."

  validation {
    condition     = length(var.description) >= 1 && length(var.description) <= 512
    error_message = "description must be 1 to 512 characters."
  }
}

variable "role" {
  type        = string
  description = <<-EOT
    "baseline" locks the settings that child policies cannot change. "layer"
    only adds standards, controls and parameter values. See README.
  EOT

  validation {
    condition     = contains(["baseline", "layer"], var.role)
    error_message = "role must be \"baseline\" or \"layer\"."
  }

  validation {
    condition     = var.role != "baseline" || length(var.regions) > 0
    error_message = "A baseline needs at least one Region in regions."
  }

  validation {
    condition     = var.role != "baseline" || length(var.standards) > 0
    error_message = "A baseline needs at least one entry in standards."
  }

  validation {
    condition     = var.role != "baseline" || length(var.enabled_controls) > 0
    error_message = "A baseline needs at least one entry in enabled_controls."
  }

  validation {
    condition     = var.role != "layer" || length(var.regions) == 0
    error_message = "A layer cannot set regions. Only the baseline controls the Regions."
  }

  validation {
    condition     = var.role != "layer" || length(var.standards) + length(var.enabled_controls) + try(length(var.parameters), 0) > 0
    error_message = "A layer needs at least one of standards, enabled_controls or parameters."
  }
}

variable "target_ids" {
  type        = list(string)
  description = "Root, OU or account IDs that the policy is attached to."

  validation {
    condition     = length(var.target_ids) > 0
    error_message = "Set at least one target ID."
  }

  validation {
    condition = alltrue([
      for t in var.target_ids : can(regex("^(r-[0-9a-z]{4,32}|ou-[0-9a-z]{4,32}-[0-9a-z]{8,32}|[0-9]{12})$", t))
    ])
    error_message = "Every target ID must be a root (r-...), OU (ou-...) or 12-digit account ID."
  }
}

variable "regions" {
  type        = list(string)
  description = "Regions where Security Hub CSPM is enabled. Baseline only."
  default     = []

  validation {
    condition     = alltrue([for r in var.regions : can(regex("^[a-z]{2}-[a-z]+-[0-9]$", r))])
    error_message = "Every Region must be a valid AWS Region code (e.g. eu-central-2)."
  }
}

variable "standards" {
  type        = list(string)
  description = "Standard IDs to enable, e.g. cis-aws-foundations-benchmark/v/5.0.0."
  default     = []

  validation {
    condition     = alltrue([for s in var.standards : can(regex("^[a-z0-9-]+/v/[0-9.]+$", s))])
    error_message = "Every standard must look like <standard-name>/v/<version>."
  }
}

variable "enabled_controls" {
  type        = list(string)
  description = "Control IDs to enable (allow-list), e.g. ACM.1."
  default     = []

  validation {
    condition     = alltrue([for c in var.enabled_controls : can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))])
    error_message = "Every control ID must look like <Service>.<number>, e.g. ACM.1."
  }
}

variable "parameters" {
  type        = any
  description = <<-EOT
    Custom control parameters: map of control ID to { values = map of
    parameter name to typed value, locked = bool }. See README.
  EOT
  default     = {}

  validation {
    condition = can(keys(var.parameters)) && alltrue([
      for c, p in var.parameters : can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))
    ])
    error_message = "parameters must be a map keyed by control ID (e.g. ACM.1)."
  }

  validation {
    condition = can(keys(var.parameters)) && alltrue([
      for c, p in var.parameters : can(length(keys(p.values))) && length(keys(p.values)) > 0
    ])
    error_message = "Every parameters entry needs a non-empty values map."
  }

  validation {
    condition = can(keys(var.parameters)) && alltrue([
      for c, p in var.parameters : contains([true, false], try(p.locked, true))
    ])
    error_message = "locked must be true or false."
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags on the policy. Changes are reconciled on every apply."
  default     = {}
}
