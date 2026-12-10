locals {
  # Shared by every provisioner. Destroy-time provisioners may only read self,
  # so the text also travels in the resource input.
  org_lib = <<-EOT
    policy_id() {
      aws organizations list-policies --filter "$TYPE" --output json |
        jq -r --arg n "$NAME" '.Policies[] | select(.Name == $n) | .Id'
    }

    org_call() {
      local benign="$1"
      shift
      local out i
      for i in $(seq 1 10); do
        if out="$("$@" 2>&1)"; then
          return 0
        fi
        if [[ -n "$benign" && "$out" == *"$benign"* ]]; then
          echo "skipped: $benign"
          return 0
        fi
        if [[ "$out" == *ConcurrentModificationException* || "$out" == *TooManyRequestsException* ]]; then
          sleep 5
          continue
        fi
        echo "$out" >&2
        return 1
      done
      echo "giving up after retries: $out" >&2
      return 1
    }
  EOT
}

# Stand-in for aws_organizations_policy: the provider rejects the policy type
# SECURITYHUB_CSPM_POLICY until it ships a newer Organizations SDK.
resource "terraform_data" "policy" {
  input            = { name = var.name, type = var.type, lib = local.org_lib }
  triggers_replace = [var.name, var.type]

  lifecycle {
    ignore_changes = [input]
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      NAME        = var.name
      TYPE        = var.type
      DESCRIPTION = var.description
      CONTENT     = var.content
      TAGS        = jsonencode(var.tags)
      ORG_LIB     = local.org_lib
    }
    command = <<-EOT
      set -euo pipefail
      eval "$ORG_LIB"
      id="$(policy_id)"
      if [[ -z "$id" ]]; then
        args=(--type "$TYPE" --name "$NAME" --description "$DESCRIPTION" --content "$CONTENT")
        if [[ "$TAGS" != "{}" ]]; then
          args+=(--tags "$(jq -c 'to_entries | map({Key: .key, Value: .value})' <<<"$TAGS")")
        fi
        org_call "" aws organizations create-policy "$${args[@]}" >/dev/null
        echo "created $NAME"
      fi
    EOT
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["bash", "-c"]
    environment = {
      NAME    = self.input.name
      TYPE    = self.input.type
      ORG_LIB = self.input.lib
    }
    command = <<-EOT
      set -euo pipefail
      eval "$ORG_LIB"
      id="$(policy_id)"
      if [[ -z "$id" ]]; then
        echo "$NAME not found"
        exit 0
      fi
      org_call PolicyNotFoundException aws organizations delete-policy --policy-id "$id"
      echo "deleted $NAME"
    EOT
  }
}

# Stand-in for the content update of aws_organizations_policy: runs in place
# on the existing policy, so attachments stay in place.
resource "terraform_data" "policy_content" {
  input            = { name = var.name, description = var.description, content = var.content }
  triggers_replace = [var.content, var.description, var.tags]

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      NAME        = var.name
      TYPE        = var.type
      DESCRIPTION = var.description
      CONTENT     = var.content
      TAGS        = jsonencode(var.tags)
      ORG_LIB     = local.org_lib
    }
    command = <<-EOT
      set -euo pipefail
      eval "$ORG_LIB"
      id="$(policy_id)"
      if [[ -z "$id" ]]; then
        echo "policy $NAME not found" >&2
        exit 1
      fi
      stale="$(aws organizations list-tags-for-resource --resource-id "$id" --output json |
        jq -c --argjson want "$TAGS" '[.Tags[].Key | select(. as $k | $want | has($k) | not)]')"
      if [[ "$stale" != "[]" ]]; then
        readarray -t keys < <(jq -r '.[]' <<<"$stale")
        org_call "" aws organizations untag-resource --resource-id "$id" --tag-keys "$${keys[@]}"
      fi
      if [[ "$TAGS" != "{}" ]]; then
        org_call "" aws organizations tag-resource --resource-id "$id" \
          --tags "$(jq -c 'to_entries | map({Key: .key, Value: .value})' <<<"$TAGS")"
      fi
      same="$(aws organizations describe-policy --policy-id "$id" --output json |
        jq -r --arg c "$CONTENT" --arg d "$DESCRIPTION" \
          '((.Policy.Content | fromjson) == ($c | fromjson)) and (.Policy.PolicySummary.Description == $d)')"
      if [[ "$same" == "true" ]]; then
        echo "$NAME is up to date"
        exit 0
      fi
      org_call "" aws organizations update-policy --policy-id "$id" --content "$CONTENT" --description "$DESCRIPTION" >/dev/null
      echo "updated $NAME"
    EOT
  }

  depends_on = [terraform_data.policy]
}

# Stand-in for aws_organizations_policy.this.id. It depends on the policy
# only, not on the content update: a content change must not defer the read,
# or the policy ID would be unknown and every attachment would be replaced.
data "external" "policy" {
  program = ["bash", "-c", <<-EOT
    set -euo pipefail
    query="$(cat)"
    name="$(jq -r .name <<<"$query")"
    type="$(jq -r .type <<<"$query")"
    id="$(aws organizations list-policies --filter "$type" --output json |
      jq -r --arg n "$name" '[.Policies[] | select(.Name == $n) | .Id][0] // empty')"
    if [[ -z "$id" ]]; then
      echo "policy $name of type $type not found" >&2
      exit 1
    fi
    jq -n --arg id "$id" '{id: $id}'
  EOT
  ]
  query = { name = var.name, type = var.type }

  depends_on = [terraform_data.policy]
}

locals {
  policy_id = data.external.policy.result.id
}

resource "aws_organizations_policy_attachment" "this" {
  for_each = toset(var.target_ids)

  policy_id = local.policy_id
  target_id = each.value
}
