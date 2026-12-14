# ── Repository creation templates ─────────────────────────────────────────────

variable "repository_creation_templates" {
  type = map(object({
    description          = optional(string, "")
    image_tag_mutability = optional(string, "IMMUTABLE_WITH_EXCLUSION")
    image_tag_mutability_exclusion_filters = optional(list(object({
      filter      = string
      filter_type = optional(string, "WILDCARD")
    })), [{ filter = "latest", filter_type = "WILDCARD" }])
    applied_for       = optional(list(string), ["CREATE_ON_PUSH"])
    encryption_type   = optional(string, "AES256")
    kms_key           = optional(string, null)
    repository_policy = optional(string, null)
    lifecycle_policy  = optional(string, null)
    resource_tags     = optional(map(string), {})
  }))
  description = <<-EOT
    Map of repository creation templates keyed by namespace prefix.
    Use "ROOT" as key for a catch-all template that applies to any repository
    not matching a more specific prefix.

    Example:
      repository_creation_templates = {
        "ROOT" = {}  # catch-all with defaults
        "prod" = { image_tag_mutability = "IMMUTABLE" }
      }
  EOT
  default = {
    "ROOT" = {}
  }
}

variable "default_repository_tags" {
  type        = map(string)
  description = "Tags applied to all repositories created via templates. Merged with per-template resource_tags."
  default     = {}
}

variable "template_role_name" {
  type        = string
  description = "Name of the IAM role ECR assumes to apply tags/KMS during repository auto-creation."
  default     = "ecr-repository-creation-role"
}

variable "enable_kms_permissions" {
  type        = bool
  description = "Whether to include KMS permissions in the template role (required if any template uses KMS encryption)."
  default     = false
}

# ── Cross-account pull access ─────────────────────────────────────────────────

variable "pull_access_org_paths" {
  type        = list(string)
  description = <<-EOT
    Organization paths to grant pull access. Applied as a repository policy
    to all templates. Format:
    "o-<org-id>/r-<root-id>/ou-<ou-id-1>/ou-<ou-id-2>/..."

    Grant to entire org: ["o-abc123/*"]
    Grant to specific OU: ["o-abc123/r-root1/ou-workloads/*"]

    See: https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_condition-keys.html#condition-keys-principalorgpaths
  EOT
  default     = []
}

# ── Registry scanning ─────────────────────────────────────────────────────────

variable "registry_scanning" {
  type = object({
    scan_type = optional(string, "BASIC")
    rules = optional(list(object({
      scan_frequency = string
      filters        = list(string)
    })), [{ scan_frequency = "SCAN_ON_PUSH", filters = ["*"] }])
  })
  description = <<-EOT
    Registry-level image scanning for all repositories. null leaves the
    registry setting unmanaged.
    scan_type: BASIC or ENHANCED (Amazon Inspector).
    rules: scan_frequency SCAN_ON_PUSH, or CONTINUOUS_SCAN (ENHANCED only).
    filters are WILDCARD repository name filters.
  EOT
  default     = null

  validation {
    condition     = var.registry_scanning == null ? true : contains(["BASIC", "ENHANCED"], var.registry_scanning.scan_type)
    error_message = "registry_scanning.scan_type must be BASIC or ENHANCED."
  }

  validation {
    condition = var.registry_scanning == null ? true : alltrue([
      for r in var.registry_scanning.rules : contains(
        var.registry_scanning.scan_type == "BASIC" ? ["SCAN_ON_PUSH"] : ["SCAN_ON_PUSH", "CONTINUOUS_SCAN"],
        r.scan_frequency
      )
    ])
    error_message = "registry_scanning.rules: BASIC supports SCAN_ON_PUSH only. ENHANCED supports SCAN_ON_PUSH and CONTINUOUS_SCAN."
  }

  validation {
    condition = var.registry_scanning == null ? true : (
      alltrue([for r in var.registry_scanning.rules : length(r.filters) > 0]) &&
      length(distinct([for r in var.registry_scanning.rules : r.scan_frequency])) == length(var.registry_scanning.rules)
    )
    error_message = "registry_scanning.rules: each rule needs at least one filter, and each scan_frequency can appear only once."
  }
}
