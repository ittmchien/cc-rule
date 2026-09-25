#!/usr/bin/env bash
# install: symlink repo's CLAUDE.md/rules/hooks/commands/agents into ~/.claude
# Existing real files/dirs are backed up to <name>.bak-<timestamp>, never deleted.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="$HOME/.claude"
ITEMS=(CLAUDE.md rules hooks commands agents)

mkdir -p "$CLAUDE_DIR"
mkdir -p "$REPO_DIR/hooks/state" # runtime state, gitignored, hooks expect it

for item in "${ITEMS[@]}"; do
  src="$REPO_DIR/$item"
  dst="$CLAUDE_DIR/$item"

  [ -e "$src" ] || { echo "skip $item: missing in repo"; continue; }

  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    echo "ok   $item: already linked"
    continue
  fi

  if [ -e "$dst" ] || [ -L "$dst" ]; then
    bak="$dst.bak-$(date +%Y%m%d%H%M%S)"
    mv "$dst" "$bak"
    echo "back $item -> $bak"
  fi

  ln -s "$src" "$dst"
  echo "link $item -> $src"
done

# Skills link one dir at a time: ~/.claude/skills also holds plugin-installed
# skills this repo must not touch.
if [ -d "$REPO_DIR/skills" ]; then
  mkdir -p "$CLAUDE_DIR/skills"
  for src in "$REPO_DIR"/skills/*/; do
    src="${src%/}"
    dst="$CLAUDE_DIR/skills/$(basename "$src")"
    if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
      echo "ok   skills/$(basename "$src"): already linked"
      continue
    fi
    if [ -e "$dst" ] || [ -L "$dst" ]; then
      bak="$dst.bak-$(date +%Y%m%d%H%M%S)"
      mv "$dst" "$bak"
      echo "back skills/$(basename "$src") -> $bak"
    fi
    ln -s "$src" "$dst"
    echo "link skills/$(basename "$src") -> $src"
  done
fi

# Hook scripts arrive without the exec bit on a fresh clone on some setups.
chmod +x "$REPO_DIR"/hooks/*.sh "$REPO_DIR"/hooks/cbm-* 2>/dev/null || true

# Tools the hooks shell out to. Missing ones are a warning, not a failure —
# a hook that cannot find jq exits 0 and the session still works.
MISSING=""
for t in jq git node; do command -v "$t" >/dev/null 2>&1 || MISSING="$MISSING $t"; done
[ -n "$MISSING" ] && echo "warn missing tools:$MISSING — hooks using them will no-op"

# settings.json is NOT symlinked: it holds machine-local keys (plugins, theme,
# model) this repo has no business owning. Only `.hooks` is installed from the
# example, and the example's absolute paths are rewritten for this machine —
# it was dumped on another account, so /Users/<someone> and the nvm node path
# do not exist here.
# ponytail: sed over the JSON text, not a jq walk — one line, same result.
install_settings() {
  local src="$REPO_DIR/settings.example.json" dst="$CLAUDE_DIR/settings.json"
  [ -f "$src" ] || { echo "skip settings: no settings.example.json"; return; }
  command -v jq >/dev/null 2>&1 || { echo "skip settings: jq not installed"; return; }

  local portable hooks
  portable=$(sed -E "s#/Users/[^/\"]+#$HOME#g" "$src")
  hooks=$(printf '%s' "$portable" | jq '.hooks')

  if [ -f "$dst" ]; then
    cp "$dst" "$dst.bak-$(date +%Y%m%d%H%M%S)"
    printf '%s' "$(jq --argjson h "$hooks" '.hooks = $h' "$dst")" > "$dst"
    echo "merge settings: .hooks replaced (previous file backed up)"
  else
    printf '%s' "$portable" | jq '{hooks, permissions, model, effortLevel}' > "$dst"
    echo "write settings: $dst (hooks + permissions from example)"
  fi

  # statusLine points at a sibling repo; wire it only when that repo is cloned
  # and node is on PATH, else leave the key out so Claude does not error.
  local node_bin; node_bin=$(command -v node 2>/dev/null || true)
  if [ -n "$node_bin" ] && [ -f "$HOME/cc-statusline/index.js" ]; then
    printf '%s' "$(jq --arg c "$node_bin $HOME/cc-statusline/index.js" \
      '.statusLine = {type:"command", command:$c, refreshInterval:1}' "$dst")" > "$dst"
    echo "wire statusLine -> $HOME/cc-statusline/index.js"
  else
    echo "skip statusLine: clone cc-statusline next to this repo to enable it"
  fi
}

case "${1:-}" in
  --no-settings) echo "skip settings (--no-settings)" ;;
  *) install_settings ;;
esac

# Browser MCP rule: register the browser MCPs through bin/browser-mcp.sh (modes
# documented there). Once per machine: enable chrome://inspect/#remote-debugging.
install_mcp() {
  command -v claude >/dev/null 2>&1 || { echo "skip mcp: claude CLI not found"; return; }
  chmod +x "$REPO_DIR/bin/browser-mcp.sh"
  claude plugin disable playwright@claude-plugins-official >/dev/null 2>&1 || true
  for pair in chrome-devtools:devtools chrome-devtools-guest:devtools-guest playwright:playwright; do
    claude mcp remove "${pair%%:*}" -s user >/dev/null 2>&1 || true
    claude mcp add -s user "${pair%%:*}" -- "$REPO_DIR/bin/browser-mcp.sh" "${pair#*:}" >/dev/null
  done
  echo "mcp: chrome-devtools + chrome-devtools-guest + playwright registered"
}
install_mcp


# Shell functions (clearjs, mycc) live in shell/*.zsh; ~/.zshrc sources them all
# with one loop line, appended once. Secrets stay in ~/.zshrc, never in this repo.
install_shell() {
  local rc="$HOME/.zshrc"
  local line="for f in $REPO_DIR/shell/*.zsh(N); do source \"\$f\"; done"
  if [ -f "$rc" ] && grep -qF "$REPO_DIR/shell/" "$rc"; then
    echo "ok   shell: ~/.zshrc already sources $REPO_DIR/shell"
    return
  fi
  printf '\n# cc-rule shell functions (clearjs, mycc)\n%s\n' "$line" >> "$rc"
  echo "add  shell: ~/.zshrc now sources $REPO_DIR/shell/*.zsh"
}
install_shell

echo "done. Restart Claude Code so it reloads ~/.claude/settings.json."
