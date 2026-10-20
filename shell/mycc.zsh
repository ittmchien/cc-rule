# mycc: run Claude Code with default model/effort + Remote Control on the work account (sourced from ~/.zshrc)

mycc() {
  # Remote Control (work account only); session name prefixed by repo (git toplevel,
  # else cwd name) so multiple chats in same repo stay unique
  local extra=() gw=() args=() force_update=0
  # --local / -l: route THIS run through the devtify gateway; default is the official Claude login
  # --update / -u: upgrade claude-code now, even if today's daily upgrade already ran
  for a in "$@"; do
    case "$a" in
      --local | -l) gw=(env ANTHROPIC_BASE_URL="https://j97.devtify.com/gw" ANTHROPIC_AUTH_TOKEN="$DEVTIFY_API_KEY") ;;
      --update | -u) force_update=1 ;;
      *) args+=("$a") ;;
    esac
  done
  # Upgrade claude-code at most once per day (or when forced); stamp only written on success so a failed run retries
  local stamp="$HOME/.cache/mycc-brew-upgrade" today=$(date +%F)
  if (( force_update )) || [[ ! -r "$stamp" || "$(<"$stamp")" != "$today" ]]; then
    brew upgrade --cask claude-code@latest && print -r -- "$today" > "$stamp"
  fi
  # Remote Control only for the work account (email read from Claude Code's login state), only inside
  # ~/company, never on a --local gateway run (not the work login)
  local rc_email="chien.tm@devtify.com" repo
  if (( ! ${#gw} )) && [[ "$PWD/" == "$HOME/company/"* ]] &&
     [[ "$(jq -r '.oauthAccount.emailAddress // empty' "$HOME/.claude.json" 2>/dev/null)" == "$rc_email" ]]; then
    repo=$(command git rev-parse --show-toplevel 2>/dev/null)
    extra+=(--remote-control --remote-control-session-name-prefix "${${repo:-$PWD}:t}")
  fi
  # Default to opus everywhere. User-passed --model always wins.
  if [[ "${args[*]}" != *"--model"* ]]; then
    extra+=(--model opus)
  fi
  # Default to high effort everywhere. User-passed --effort always wins.
  if [[ "${args[*]}" != *"--effort"* ]]; then
    extra+=(--effort high)
  fi
  # MXterm sets no TERM_PROGRAM, so Claude Code prints markdown links as "text (url)": force OSC 8 hyperlinks
  # there (claude-code honors FORCE_HYPERLINK; a user-set value, e.g. 0, wins).
  [[ -n "$MXTERM_SESSION" ]] && local -x FORCE_HYPERLINK="${FORCE_HYPERLINK:-1}"
  "${gw[@]}" claude --dangerously-skip-permissions "${extra[@]}" "${args[@]}"
}
