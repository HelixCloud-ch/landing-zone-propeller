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
  default     = "Organizations policy managed by propeller."

  validation {
    condition     = length(var.description) >= 1 && length(var.description) <= 512
    error_message = "description must be 1 to 512 characters."
  }
}

variable "type" {
  type        = string
  description = "Organizations policy type, e.g. SECURITYHUB_CSPM_POLICY."

  validation {
    condition     = can(regex("^[A-Z][A-Z0-9_]*$", var.type))
    error_message = "type must be an upper-case policy type such as SECURITYHUB_CSPM_POLICY."
  }
}

variable "content" {
  type        = string
  description = "Policy document as a JSON string, as in aws_organizations_policy."

  validation {
    condition     = can(jsondecode(var.content))
    error_message = "content must be valid JSON."
  }

  validation {
    condition     = var.max_content_length == null ? true : length(var.content) <= var.max_content_length
    error_message = "content is ${length(var.content)} characters. The limit for this policy type is ${coalesce(var.max_content_length, 0)}. Split the policy."
  }
}

variable "max_content_length" {
  type        = number
  description = "Maximum characters of content. Null skips the check. The limit differs per policy type."
  default     = null

  validation {
    condition     = var.max_content_length == null ? true : var.max_content_length > 0
    error_message = "max_content_length must be positive."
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

variable "tags" {
  type        = map(string)
  description = "Tags on the policy. Changes are reconciled on every apply."
  default     = {}
}
