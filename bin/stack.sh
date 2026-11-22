#!/usr/bin/env bash
# stack: snapshot / restore the toolchain this machine runs on top of the rules.
#   snapshot → settings.example.json  .enabledPlugins + .extraKnownMarketplaces
#              stack.json              user-scope MCP servers + npx-installed skills
#   restore  → install what those files list and this machine lacks (idempotent;
#              present items are skipped, nothing is removed or overwritten)
# Secrets never leave the machine: MCP header/env values that are not ${VAR}
# references become "<secret>"; restore skips those servers and prints the
# add-json command to finish by hand. Home paths are stored as literal $HOME.
# Not covered: claude.ai synced skills and cc-switch skills — each app restores
# its own.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXAMPLE="$REPO_DIR/settings.example.json"
STACK="$REPO_DIR/stack.json"
SETTINGS="$HOME/.claude/settings.json"
CLAUDE_JSON="$HOME/.claude.json"
INSTALLED="$HOME/.claude/plugins/installed_plugins.json"
SKILL_LOCK="$HOME/.agents/.skill-lock.json"
SECRET="<secret>"

die() { echo "stack: $*" >&2; exit 1; }
# Missing source file = nothing installed from it, not an error.
json_or_empty() { if [ -f "$1" ]; then cat "$1"; else echo '{}'; fi; }

snapshot() {
  # The macOS machine is the source of truth: a Windows/Linux snapshot would rewrite its plugin/MCP lists.
  [[ $OSTYPE == darwin* ]] || die "snapshot runs on macOS only (restore works everywhere)"
  [ -f "$EXAMPLE" ] || die "missing $EXAMPLE"

  local tmp
  tmp=$(mktemp)
  # enabledPlugins keeps stale `false` keys of uninstalled plugins → keep only
  # installed ones, or restore would reinstall what was removed.
  jq --slurpfile s <(json_or_empty "$SETTINGS") \
    --slurpfile i <(json_or_empty "$INSTALLED") '
    .enabledPlugins = (($s[0].enabledPlugins // {})
      | with_entries(select(.key as $k | ($i[0].plugins // {}) | has($k))))
    | .extraKnownMarketplaces = ($s[0].extraKnownMarketplaces // {})' \
    "$EXAMPLE" > "$tmp"
  mv "$tmp" "$EXAMPLE"

  jq -n --slurpfile c <(json_or_empty "$CLAUDE_JSON") \
    --slurpfile l <(json_or_empty "$SKILL_LOCK") \
    --arg home "$HOME" --arg secret "$SECRET" '
    def mask: map_values(if test("^\\$\\{") then . else $secret end);
    {
      mcpServers: (($c[0].mcpServers // {}) | map_values(
        (if .headers then .headers |= mask else . end)
        | (if .env then .env |= mask else . end))),
      agentSkills: {
        agents: ($l[0].lastSelectedAgents // []),
        sources: (($l[0].skills // {}) | to_entries
          | group_by(.value.source)
          | map({key: .[0].value.source, value: (map(.key) | sort)})
          | from_entries)
      }
    }
    | walk(if type == "string" then gsub($home; "$HOME") else . end)' \
    > "$STACK"

  echo "snapshot: plugins → $(basename "$EXAMPLE"), MCP + skills → $(basename "$STACK")"
}

restore_marketplaces() {
  local name source repo
  while IFS=$'\t' read -r name source repo; do
    if jq -e --arg n "$name" '.extraKnownMarketplaces[$n]' "$SETTINGS" >/dev/null 2>&1; then
      continue
    fi
    if [ "$source" != github ]; then
      echo "warn marketplace $name: source '$source' not supported, add by hand"
      continue
    fi
    claude plugin marketplace add "$repo" || echo "warn marketplace $name: add failed"
  done < <(jq -r '.extraKnownMarketplaces // {} | to_entries[]
    | [.key, .value.source.source, (.value.source.repo // "")] | @tsv' "$EXAMPLE")
}

# enabledPlugins false = installed but disabled → mirror both states.
restore_plugins() {
  local id enabled
  while IFS=$'\t' read -r id enabled; do
    if ! jq -e --arg id "$id" '.plugins[$id]' "$INSTALLED" >/dev/null 2>&1; then
      claude plugin install "$id" || { echo "warn plugin $id: install failed"; continue; }
    fi
    [ "$enabled" = false ] || continue
    # Already disabled here → skip the CLI round-trip on every re-run.
    if ! jq -e --arg id "$id" '.enabledPlugins[$id] == false' "$SETTINGS" >/dev/null 2>&1; then
      claude plugin disable "$id" >/dev/null 2>&1 || echo "warn plugin $id: disable failed"
    fi
  done < <(jq -r '.enabledPlugins // {} | to_entries[] | [.key, (.value | tostring)] | @tsv' "$EXAMPLE")
}

restore_mcp() {
  local name json
  while IFS=$'\t' read -r name json; do
    if jq -e --arg n "$name" '.mcpServers[$n]' "$CLAUDE_JSON" >/dev/null 2>&1; then
      continue
    fi
    json=${json//\$HOME/$HOME}
    if [[ "$json" == *"$SECRET"* ]]; then
      echo "todo mcp $name needs secrets — fill <secret> and run:"
      echo "     claude mcp add-json -s user $name '$json'"
      continue
    fi
    claude mcp add-json -s user "$name" "$json" || echo "warn mcp $name: add failed"
  done < <(jq -r '.mcpServers // {} | to_entries[] | [.key, (.value | tojson)] | @tsv' "$STACK")
}

# One `skills add` per source repo, only for skills the lock does not list yet.
restore_skills() {
  local agents=() source missing
  while IFS= read -r a; do agents+=("$a"); done < <(jq -r '.agentSkills.agents[]' "$STACK")
  while IFS=$'\t' read -r source missing; do
    [ -n "$missing" ] || continue
    # shellcheck disable=SC2086 # missing = space-separated skill names
    npx -y skills add "$source" -g -y -s $missing ${agents[@]+-a "${agents[@]}"} \
      || echo "warn skills $source: add failed"
  # Lock passed as --argjson, not --slurpfile <(…): native Windows jq.exe can't open the /proc/<pid>/fd path.
  done < <(jq -r --argjson lock "$(json_or_empty "$SKILL_LOCK")" '
    .agentSkills.sources | to_entries[]
    | [.key, (.value - (($lock.skills // {}) | keys) | join(" "))] | @tsv' "$STACK")
}

restore() {
  [ -f "$STACK" ] || die "missing $STACK — run '$0 snapshot' on a set-up machine first"
  command -v claude >/dev/null 2>&1 || die "claude CLI not installed"
  restore_marketplaces
  restore_plugins
  restore_mcp
  if command -v npx >/dev/null 2>&1; then
    restore_skills
  else
    echo "warn npx missing — skills not restored"
  fi
  echo "restore: done (restart Claude Code to load new plugins/skills)"
}

command -v jq >/dev/null 2>&1 || die "jq not installed"
case "${1:-}" in
  snapshot) snapshot ;;
  restore) restore ;;
  *) die "usage: $0 snapshot|restore" ;;
esac
