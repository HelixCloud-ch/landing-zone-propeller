variable "standards" {
  type        = list(string)
  description = "Security Hub CSPM standard IDs, e.g. cis-aws-foundations-benchmark/v/5.0.0."
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for s in var.standards : can(regex("^[a-z0-9-]+/v/[0-9.]+$", s))])
    error_message = "Every standard must look like <standard-name>/v/<version>. Bad: ${join(", ", [for s in var.standards : s if !can(regex("^[a-z0-9-]+/v/[0-9.]+$", s))])}."
  }
}

variable "enabled_controls" {
  type        = list(string)
  description = "Security control IDs to enable, e.g. ACM.1."
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for c in var.enabled_controls : can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))])
    error_message = "Every control ID must look like <Service>.<number>, e.g. ACM.1. Bad: ${join(", ", [for c in var.enabled_controls : c if !can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))])}."
  }
}

variable "parameters" {
  type = map(map(object({
    value  = optional(string)
    values = optional(list(string))
    locked = optional(bool)
  })))
  description = <<-EOT
    Control ID to parameter name to { value | values, locked }. value for Boolean,
    Enum and Integer parameters, values for list parameters. See README.
  EOT
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for c in keys(var.parameters) : can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))])
    error_message = "Every parameters key must be a control ID, e.g. ACM.1. Bad: ${join(", ", [for c in keys(var.parameters) : c if !can(regex("^[A-Za-z0-9]+\\.[0-9]+$", c))])}."
  }

  validation {
    condition     = alltrue([for c, ps in var.parameters : length(ps) > 0])
    error_message = "Every control in parameters needs at least one parameter. Empty: ${join(", ", [for c, ps in var.parameters : c if length(ps) == 0])}."
  }

  validation {
    condition = alltrue(flatten([
      for c, ps in var.parameters : [for n, p in ps : (p.value == null) != (p.values == null)]
    ]))
    error_message = "Every parameter sets exactly one of value and values (check the field names). Wrong: ${join(", ", flatten([for c, ps in var.parameters : [for n, p in ps : "${c}.${n}" if(p.value == null) == (p.values == null)]]))}."
  }
}
