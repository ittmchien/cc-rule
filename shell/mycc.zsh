# mycc: run Claude Code with default model/effort + Remote Control on the work account (sourced from ~/.zshrc)

mycc() {
  # Remote Control (work account only); session name prefixed by repo (git toplevel,
  # else cwd name) so multiple chats in same repo stay unique
  local extra=() gw=() args=() force_update=0 is_dev=0 is_local=0 ollama_model=qwen4:35b-a3b-q4_K_M
  # --dev / -dev: route THIS run through the devtify gateway (j97, Gemini)
  # --local / -l: route THIS run to the local Ollama model; default is the official Claude login
  # --update / -u: upgrade claude-code before launching (no automatic upgrade)
  for a in "$@"; do
    case "$a" in
      # Ollama's Anthropic-compatible API; every Claude alias maps to the one local model
      --local | -l) is_local=1; gw=(env ANTHROPIC_BASE_URL="http://localhost:11434" ANTHROPIC_AUTH_TOKEN=ollama ANTHROPIC_API_KEY=""
        ANTHROPIC_DEFAULT_FABLE_MODEL=$ollama_model ANTHROPIC_DEFAULT_OPUS_MODEL=$ollama_model
        ANTHROPIC_DEFAULT_SONNET_MODEL=$ollama_model ANTHROPIC_DEFAULT_HAIKU_MODEL=$ollama_model) ;;
      # Gateway serves Gemini only → Claude aliases remapped by role: fable/opus=Neon (≥ Carbon, far faster),
      # sonnet=Hydrogen, haiku=3.8 Flash (Flash-Lite too weak)
      --dev | -dev) is_dev=1; gw=(env ANTHROPIC_BASE_URL="https://j97.devtify.com/gw" ANTHROPIC_AUTH_TOKEN="$DEVTIFY_API_KEY"
        ANTHROPIC_DEFAULT_FABLE_MODEL=gemini-4-neon ANTHROPIC_DEFAULT_FABLE_MODEL_NAME="Gemini 4 Neon (fable)"
        ANTHROPIC_DEFAULT_FABLE_MODEL_DESCRIPTION="j97 · ≈ Claude Opus 5.5; scores ≥ Carbon, much faster"
        ANTHROPIC_DEFAULT_OPUS_MODEL=gemini-4-neon ANTHROPIC_DEFAULT_OPUS_MODEL_NAME="Gemini 4 Neon (opus)"
        ANTHROPIC_DEFAULT_OPUS_MODEL_DESCRIPTION="j97 · ≈ Claude Opus 5.5"
        ANTHROPIC_DEFAULT_SONNET_MODEL=gemini-4-hydrogen ANTHROPIC_DEFAULT_SONNET_MODEL_NAME="Gemini 4 Hydrogen (sonnet)"
        ANTHROPIC_DEFAULT_SONNET_MODEL_DESCRIPTION="j97 · ≈ Claude Sonnet 5.5"
        ANTHROPIC_DEFAULT_HAIKU_MODEL=gemini-3.8-flash ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME="Gemini 3.8 Flash (haiku)"
        ANTHROPIC_DEFAULT_HAIKU_MODEL_DESCRIPTION="j97 · ≈ Claude Haiku 5.5") ;;
      --update | -u) force_update=1 ;;
      *) args+=("$a") ;;
    esac
  done
  (( is_dev && is_local )) && { echo "mycc: --dev and --local are exclusive" >&2; return 1; }
  # --local: start ONE shared Ollama server only if none answers (every session reuses it; a racing second
  # `serve` exits on the busy port). Left running on exit because other sessions may still use it.
  if (( is_local )) && ! curl -sf -m 1 localhost:11434/api/version >/dev/null; then
    OLLAMA_CONTEXT_LENGTH="${OLLAMA_CONTEXT_LENGTH:-32768}" nohup ollama serve >>"$HOME/.ollama/mycc-serve.log" 2>&1 &!
    local tries=20
    until curl -sf -m 1 localhost:11434/api/version >/dev/null; do
      (( --tries )) || { echo "mycc: ollama serve not up, see ~/.ollama/mycc-serve.log" >&2; return 1; }
      sleep 0.5
    done
  fi
  # Gateway discovery keeps only claude/anthropic ids → list j97 chat models in /model (image-only skipped)
  if (( is_dev )); then
    extra+=(--settings '{"modelPicker":{"options":[
      {"model":"gemini-4-neon","label":"Gemini 4 Neon","description":"≈ Claude Opus 5.5 · strongest practical, gateway default"},
      {"model":"gemini-4-carbon","label":"Gemini 4 Carbon","description":"≈ Claude Fable 5.2 tier · fewer hallucinations, very slow"},
      {"model":"gemini-4-hydrogen","label":"Gemini 4 Hydrogen","description":"≈ Claude Sonnet 5.5"},
      {"model":"gemini-4-argon","label":"Gemini 4 Argon","description":"≈ Claude Sonnet 5 · older, superseded by Neon"},
      {"model":"gemini-3.8-flash","label":"Gemini 3.8 Flash","description":"≈ Claude Haiku 5.5 · fast"},
      {"model":"gemini-3.5-flash-lite","label":"Gemini 3.5 Flash-Lite","description":"Below Claude Haiku 5.5 · cheapest, weak at coding"},
      {"model":"gemini-3.1-pro-preview","label":"Gemini 3.1 Pro","description":"≈ Claude Opus 4.6 era (Feb 2026)"},
      {"model":"gemini-pro-latest","label":"Gemini Pro (latest)","description":"Alias: newest Gemini Pro"},
      {"model":"gemini-flash-latest","label":"Gemini Flash (latest)","description":"Alias: newest Gemini Flash"},
      {"model":"DeepSeek-V4-Pro","label":"DeepSeek V4 Pro","description":"j97 answers it with Gemini 4 Neon"}]}}')
  fi
  # Upgrade path picked from the resolved binary: brew cask lives under Caskroom, else native installer
  if (( force_update )); then
    if [[ "${$(command -v claude):A}" == */Caskroom/* ]]; then
      brew upgrade --cask claude-code@latest
    else
      claude update
    fi
  fi
  # Remote Control only for the work account (email read from Claude Code's login state), only inside
  # ~/company, never on a --dev/--local run (not the work login)
  local rc_email="chien.tm@devtify.com" repo
  if (( ! ${#gw} )) && [[ "$PWD/" == "$HOME/company/"* ]] &&
     [[ "$(jq -r '.oauthAccount.emailAddress // empty' "$HOME/.claude.json" 2>/dev/null)" == "$rc_email" ]]; then
    repo=$(command git rev-parse --show-toplevel 2>/dev/null)
    extra+=(--remote-control --remote-control-session-name-prefix "${${repo:-$PWD}:t}")
  fi
  # Default to sonnet everywhere (usage saver). User-passed --model always wins.
  if [[ "${args[*]}" != *"--model"* ]]; then
    extra+=(--model sonnet)
  fi
  # Default to medium effort everywhere (usage saver). User-passed --effort always wins.
  if [[ "${args[*]}" != *"--effort"* ]]; then
    extra+=(--effort medium)
  fi
  # MXterm sets no TERM_PROGRAM, so Claude Code prints markdown links as "text (url)": force OSC 8 hyperlinks
  # there (claude-code honors FORCE_HYPERLINK; a user-set value, e.g. 0, wins).
  [[ -n "$MXTERM_SESSION" ]] && local -x FORCE_HYPERLINK="${FORCE_HYPERLINK:-1}"
  "${gw[@]}" claude --dangerously-skip-permissions "${extra[@]}" "${args[@]}"
}
