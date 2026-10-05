#!/bin/bash
# Codex reviewer entry point (Code Review rule) — the command review-snapshot.sh
# detects. Runs codex-companion.mjs from the newest installed openai-codex plugin.
# Usage: codex-review.sh review|adversarial-review [companion args...] | --check
# Exit:  0 ok / Codex available, 3 Codex unavailable → Claude reviewer, 2 bad usage,
#        other = review failed → report, Claude fallback.
# Model: no caller --model/-m → newest gpt-*codex from the provider's /models; detect
#        fail → none (config.toml `model`). Effort = config.toml `model_reasoning_effort`.
# ponytail: args pass through as separate argv so focus text like "user's" survives.
set -u
unavailable() { echo "codex-review: $1 → Codex unavailable, use the Claude reviewer" >&2; exit 3; }

command -v codex >/dev/null 2>&1 || unavailable "codex CLI not on PATH"
command -v node >/dev/null 2>&1 || unavailable "node not on PATH"
SCRIPT=$(printf '%s\n' "$HOME"/.claude/plugins/cache/openai-codex/codex/*/scripts/codex-companion.mjs | sort -V | tail -1)
[ -f "$SCRIPT" ] || unavailable "openai-codex plugin (codex-companion.mjs) not installed"

MODE="${1:-}"
case "$MODE" in
  --check) exit 0 ;;
  review|adversarial-review) shift ;;
  *) echo "usage: codex-review.sh review|adversarial-review [args...] | --check" >&2; exit 2 ;;
esac

# ponytail: line-based TOML read (no inline tables/multiline values); real parser if a config needs it.
toml_field() { # <section, "" = top level> <key> → first string value
  awk -v sec="$1" -v key="$2" '
    /^\[/ { in_sec = ($0 == "[" sec "]"); seen_sec = 1; next }
    (sec == "" ? !seen_sec : in_sec) && $1 == key && $2 == "=" {
      sub(/^[^=]*=[[:space:]]*"/, ""); sub(/".*$/, ""); print; exit }' "$CODEX_CONFIG"
}

# Sets MODEL, else FAIL_REASON; never aborts the review.
# ponytail: "newest" = highest `sort -V` gpt-*codex id; provider-specific ranking if that misorders.
detect_model() {
  MODEL="" FAIL_REASON=""
  CODEX_CONFIG="${CODEX_HOME:-$HOME/.codex}/config.toml"
  [ -f "$CODEX_CONFIG" ] || { FAIL_REASON="no $CODEX_CONFIG"; return; }
  command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || { FAIL_REASON="curl/jq missing"; return; }
  local provider base_url env_key key body
  provider=$(toml_field "" model_provider)
  [ -n "$provider" ] || { FAIL_REASON="no model_provider"; return; }
  base_url=$(toml_field "model_providers.$provider" base_url)
  [ -n "$base_url" ] || { FAIL_REASON="provider '$provider' has no base_url"; return; }
  env_key=$(toml_field "model_providers.$provider" env_key)
  key=${env_key:+${!env_key:-}}
  [ -n "$key" ] || { FAIL_REASON="API key env var '${env_key:-<none>}' not set"; return; }
  # Key via stdin config (-K -), never argv: argv is visible to `ps` while curl runs.
  body=$(printf 'header = "Authorization: Bearer %s"\n' "$key" | curl -sf -m 5 -K - "${base_url%/}/models") || { FAIL_REASON="models request failed"; return; }
  MODEL=$(printf '%s' "$body" | jq -r '.data[]?.id // empty' 2>/dev/null | grep -iE '^gpt-.*codex' | sort -V | tail -1)
  [ -n "$MODEL" ] || FAIL_REASON="no gpt-*codex model listed"
}

for arg in "$@"; do
  case "$arg" in --model|--model=*|-m) exec node "$SCRIPT" "$MODE" "$@" ;; esac
done
detect_model
if [ -n "$MODEL" ]; then
  echo "codex-review: model $MODEL" >&2
  set -- --model "$MODEL" "$@"
else
  echo "codex-review: model auto-detect failed ($FAIL_REASON) → config model" >&2
fi
exec node "$SCRIPT" "$MODE" "$@"
