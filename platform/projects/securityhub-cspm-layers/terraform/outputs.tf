output "policy_names" {
  description = "Map of layer key to policy name. Holds the checks of the layer inputs."
  value       = { for k, m in module.layer : k => m.name }

  precondition {
    condition     = length(local.layers) > 0
    error_message = "Set at least one layer in policies or one <key>.yaml file in policies_path."
  }

  precondition {
    condition     = length(local.bad_keys) == 0
    error_message = "Layer keys (variable keys and file names without .yaml) must match ^[a-z0-9-]+$ and cannot be \"baseline\". Bad keys: ${join(", ", local.bad_keys)}."
  }

  precondition {
    condition     = length(local.duplicate_keys) == 0
    error_message = "A layer key is set in both policies and a file: ${join(", ", local.duplicate_keys)}."
  }

  precondition {
    condition     = length(local.unknown_fields) == 0
    error_message = "Unknown fields in layer files: ${jsonencode(local.unknown_fields)}. Known fields: ${join(", ", local.known_fields)}."
  }

  precondition {
    condition     = length(local.bad_types) == 0
    error_message = "These layer file fields have the wrong type: ${join("; ", local.bad_types)}."
  }

  precondition {
    condition     = length(local.locked_in_layers) == 0
    error_message = "Only the baseline locks parameters. Remove locked from: ${join(", ", local.locked_in_layers)}."
  }

  precondition {
    condition     = length(local.unknown_targets) == 0
    error_message = "Targets not found in ou_ids or the account maps: ${join("; ", local.unknown_targets)}."
  }

  precondition {
    condition     = length(local.layers_without_target) == 0
    error_message = "Every layer needs at least one of target_ou_paths, target_accounts, target_ids. Missing in: ${join(", ", local.layers_without_target)}."
  }

  precondition {
    condition     = length(local.layers_without_content) == 0
    error_message = "Every layer needs at least one of standards, enabled_controls, parameters. Missing in: ${join(", ", local.layers_without_content)}."
  }

  precondition {
    condition     = length(local.long_file_names) == 0
    error_message = "Policy names longer than 128 characters: ${join(", ", local.long_file_names)}. Shorten name_prefix, name_suffix or the file name."
  }
}

output "policy_ids" {
  description = "Map of layer key to policy ID."
  value       = { for k, m in module.layer : k => m.policy_id }
}

output "policy_contents" {
  description = "Map of layer key to the rendered policy JSON, for review."
  value       = { for k, l in local.layers : k => local.contents[k] if local.checks_ok }
}
