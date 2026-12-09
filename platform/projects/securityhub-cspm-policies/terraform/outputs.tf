output "baseline_policy_name" {
  description = "Name of the baseline policy. Null without a baseline."
  value       = one(module.baseline[*].name)
}

output "baseline_policy_id" {
  description = "ID of the baseline policy. Null without a baseline."
  value       = one(module.baseline[*].policy_id)
}

output "policy_names" {
  description = "Map of layer key to policy name. Holds the checks that need more than one policy."
  value       = { for k, m in module.policy : k => m.name }

  precondition {
    condition     = var.baseline != null || length(local.layers) > 0
    error_message = "Set baseline, policies or at least one file in policies_path."
  }

  precondition {
    condition     = length(local.bad_layer_keys) == 0
    error_message = "Layer keys (variable keys and file names without .yaml) must match ^[a-z0-9-]{1,40}$ and cannot be \"baseline\". Bad keys: ${join(", ", local.bad_layer_keys)}."
  }

  precondition {
    condition     = length(local.duplicate_layer_keys) == 0
    error_message = "A layer key is set in both policies and a file: ${join(", ", local.duplicate_layer_keys)}."
  }

  precondition {
    condition     = length(local.file_unknown_keys) == 0
    error_message = "Unknown top-level keys in layer files: ${jsonencode(local.file_unknown_keys)}."
  }

  precondition {
    condition     = length(local.unknown_targets) == 0
    error_message = "Targets not found in ou_ids or the account maps: ${join("; ", local.unknown_targets)}."
  }
}

output "policy_ids" {
  description = "Map of layer key to policy ID."
  value       = { for k, m in module.policy : k => m.policy_id }
}

output "policy_contents" {
  description = "Map of layer key (and 'baseline') to the rendered policy JSON."
  value = merge(
    { for m in module.baseline : "baseline" => m.content },
    { for k, m in module.policy : k => m.content },
  )
}
