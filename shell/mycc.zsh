# mycc: chạy Claude Code với default model/effort + Remote Control trong ~/company (được source từ ~/.zshrc)

mycc() {
  # Upgrade claude-code at most once per day; stamp only written on success so a failed run retries
  local stamp="$HOME/.cache/mycc-brew-upgrade" today=$(date +%F)
  if [[ ! -r "$stamp" || "$(<"$stamp")" != "$today" ]]; then
    brew upgrade --cask claude-code@latest && print -r -- "$today" > "$stamp"
  fi
  # Auto-enable Remote Control when launched inside ~/company;
  # session name prefixed by repo (git toplevel) so multiple chats in same repo stay unique
  local extra=() gw=() args=()
  # --local / -l: route THIS run through the devtify gateway; default is the official Claude login
  for a in "$@"; do
    if [[ "$a" == "--local" || "$a" == "-l" ]]; then
      gw=(env ANTHROPIC_BASE_URL="https://j97.devtify.com/gw" ANTHROPIC_AUTH_TOKEN="$DEVTIFY_API_KEY")
    else
      args+=("$a")
    fi
  done
  if [[ "$PWD/" == "$HOME/company/"* ]]; then
    local repo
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
  "${gw[@]}" claude --dangerously-skip-permissions "${extra[@]}" "${args[@]}"
}
