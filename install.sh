#!/usr/bin/env bash
# install: link this repo into picked AI tools. claude → ~/.claude items + skills, settings hooks, MCP, shell;
# codex → ~/.codex/AGENTS.md (= rules/core.md, portable rules only) + CODEX_SKILLS. Real dst backed up to <name>.bak-<timestamp>.
# Links are absolute → repo moved / home renamed: re-run to re-point. Bash 3.2 safe (macOS).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="$HOME/.claude"
CODEX_DIR="${CODEX_HOME:-$HOME/.codex}"
SUPPORTED=(claude codex)
# Reported when found, never installed (no adapter).
UNSUPPORTED=(cursor gemini)
# Skills with no Claude-only deps (Skill/Agent tools, hooks, markers).
CODEX_SKILLS=(seo)
# bin: agents reach repo scripts (ui-audit.js) via ~/.claude/bin, no repo path
ITEMS=(CLAUDE.md rules hooks commands agents shell bin)

usage() { echo "usage: $0 [--target claude,codex|all] [--no-settings]" >&2; exit 1; }

TARGET_ARG="" NO_SETTINGS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --no-settings) NO_SETTINGS=1 ;;
    --target) [ $# -ge 2 ] || usage; TARGET_ARG=$2; shift ;;
    --target=*) TARGET_ARG=${1#--target=} ;;
    *) usage ;;
  esac
  shift
done

# DRY: one symlink step for every linked item. $1 = repo src, $2 = dst,
# $3 = label; existing real dst backed up to <dst>.bak-<timestamp>.
link_path() {
  local src=$1 dst=$2 label=$3 bak
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    echo "ok   $label: already linked"
    return
  fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    bak="$dst.bak-$(date +%Y%m%d%H%M%S)"
    mv "$dst" "$bak"
    echo "back $label -> $bak"
  fi
  ln -s "$src" "$dst"
  echo "link $label -> $src"
}

# Tool found = its CLI on PATH or its config dir exists.
is_detected() {
  case "$1" in
    claude) command -v claude >/dev/null 2>&1 || [ -d "$CLAUDE_DIR" ] ;;
    codex) command -v codex >/dev/null 2>&1 || [ -d "$CODEX_DIR" ] ;;
    *) command -v "$1" >/dev/null 2>&1 || [ -d "$HOME/.$1" ] ;;
  esac
}

DETECTED=()
for t in "${SUPPORTED[@]}"; do is_detected "$t" && DETECTED+=("$t"); done
for t in "${UNSUPPORTED[@]}"; do is_detected "$t" && echo "info $t found, not supported yet"; done

# --target list → TARGETS; unknown name fails fast. `all` = every detected tool.
TARGETS=()
targets_from_arg() {
  local t picks
  if [ "$1" = all ]; then TARGETS=(${DETECTED[@]+"${DETECTED[@]}"}); return; fi
  IFS=, read -r -a picks <<< "$1"
  for t in ${picks[@]+"${picks[@]}"}; do
    case " ${SUPPORTED[*]} " in
      *" $t "*) TARGETS+=("$t") ;;
      *) echo "unknown target: $t (supported: ${SUPPORTED[*]})" >&2; exit 1 ;;
    esac
  done
}

# Interactive pick from detected tools; Enter = cancel (nothing installed), bad input asks again.
targets_from_menu() {
  local i reply n picks ok
  echo "Supported tools found:"
  for i in "${!DETECTED[@]}"; do echo "  $((i + 1))) ${DETECTED[$i]}"; done
  while :; do
    read -r -p "Install into (numbers, comma-separated; a = all; Enter = cancel): " reply
    if [ -z "$reply" ]; then echo "cancelled — nothing installed"; exit 0; fi
    if [ "$reply" = a ]; then TARGETS=("${DETECTED[@]}"); return; fi
    TARGETS=() ok=1
    IFS=, read -r -a picks <<< "${reply// /}"
    for n in ${picks[@]+"${picks[@]}"}; do
      if [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le ${#DETECTED[@]} ]; then
        TARGETS+=("${DETECTED[$((n - 1))]}")
      else
        echo "invalid choice: $n"; ok=0
      fi
    done
    [ "$ok" -eq 1 ] && [ ${#TARGETS[@]} -gt 0 ] && return
  done
}

if [ -n "$TARGET_ARG" ]; then
  targets_from_arg "$TARGET_ARG"
elif [ -t 0 ]; then
  [ ${#DETECTED[@]} -gt 0 ] || { echo "no supported tool found (${SUPPORTED[*]}) — nothing to install" >&2; exit 1; }
  targets_from_menu
else
  # compat: unattended runs (no TTY, no --target) keep the old Claude-only install
  TARGETS=(claude)
  echo "no TTY and no --target → installing claude only"
fi
[ ${#TARGETS[@]} -gt 0 ] || { echo "no target selected — nothing installed"; exit 0; }
# Repeated picks (`1,1`, `claude,claude`) install once.
UNIQUE=()
for t in "${TARGETS[@]}"; do
  case " ${UNIQUE[*]-} " in *" $t "*) ;; *) UNIQUE+=("$t") ;; esac
done
TARGETS=("${UNIQUE[@]}")
echo "installing into: ${TARGETS[*]}"

mkdir -p "$REPO_DIR/hooks/state" # runtime state, gitignored, hooks expect it
# Hook scripts arrive without the exec bit on a fresh clone on some setups.
chmod +x "$REPO_DIR"/hooks/*.sh "$REPO_DIR"/husky/bin/* 2>/dev/null || true

# settings.json is NOT symlinked: it holds machine-local keys (plugins, theme,
# model) this repo has no business owning. Only `.hooks` is installed from the
# example. Hook commands use literal `$HOME` (shell expands per run) → survives a
# home rename; leftover /Users/<someone> paths are rewritten for this machine.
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

  # statusLine runs the sibling cc-statusline repo through the stable link
  # ~/.claude/cc-statusline (re-pointed here, so moving both repos only needs a
  # re-run); wire it only when the link resolves and node is on PATH, else
  # leave the key out so Claude does not error.
  local node_bin; node_bin=$(command -v node 2>/dev/null || true)
  local sl_repo sl_link="$CLAUDE_DIR/cc-statusline"
  sl_repo="$(dirname "$REPO_DIR")/cc-statusline"
  if [ -f "$sl_repo/index.js" ]; then
    if [ -e "$sl_link" ] && [ ! -L "$sl_link" ]; then
      local bak; bak="$sl_link.bak-$(date +%Y%m%d%H%M%S)"
      mv "$sl_link" "$bak"
      echo "back cc-statusline -> $bak"
    fi
    ln -sfn "$sl_repo" "$sl_link"
  fi
  if [ -n "$node_bin" ] && [ -f "$sl_link/index.js" ]; then
    # Portable statusLine: home prefix → literal $HOME
    local sl_cmd="${node_bin/#$HOME/\$HOME} \$HOME/.claude/cc-statusline/index.js"
    printf '%s' "$(jq --arg c "$sl_cmd" \
      '.statusLine = {type:"command", command:$c, refreshInterval:1}' "$dst")" > "$dst"
    echo "wire statusLine -> $sl_link/index.js"
  else
    echo "skip statusLine: clone cc-statusline next to this repo (or run its install.sh) to enable it"
  fi
}

# Browser MCP rule: one chrome-devtools MCP through bin/browser-mcp.sh (profile
# per repo, documented there); drop the retired guest/playwright servers.
install_mcp() {
  command -v claude >/dev/null 2>&1 || { echo "skip mcp: claude CLI not found"; return; }
  chmod +x "$REPO_DIR/bin/browser-mcp.sh"
  # MCP runs Chrome Beta (own app bundle, never the user's Chrome); failed install never aborts setup
  [ -d "/Applications/Google Chrome Beta.app" ] || brew install --cask google-chrome@beta || echo "mcp: install Chrome Beta manually"
  claude plugin uninstall playwright@claude-plugins-official >/dev/null 2>&1 || true
  for name in chrome-devtools chrome-devtools-guest playwright; do
    claude mcp remove "$name" -s user >/dev/null 2>&1 || true
  done
  claude mcp add -s user chrome-devtools -- "$REPO_DIR/bin/browser-mcp.sh" >/dev/null
  echo "mcp: chrome-devtools registered"
}

# Shell functions (clearjs, mycc) live in shell/*.zsh; ~/.zshrc sources them all
# through the ~/.claude/shell link with one loop line, appended once. An older
# line pointing at an absolute repo path is rewritten in place, not duplicated.
# Secrets stay in ~/.zshrc, never in this repo.
install_shell() {
  local rc="$HOME/.zshrc" marker="# cc-rule shell functions (clearjs, mycc)"
  local line='for f in $HOME/.claude/shell/*.zsh(N); do source "$f"; done'
  local old_re='^for f in .*cc-rule/shell/\*\.zsh(N); do source'
  if [ -f "$rc" ] && grep -qxF "$line" "$rc"; then
    echo "ok   shell: ~/.zshrc already sources ~/.claude/shell"
    return
  fi
  if [ -f "$rc" ] && { grep -qxF "$marker" "$rc" || grep -q "$old_re" "$rc"; }; then
    sed -i '' -e "/^$marker\$/{n;s#.*#$line#;}" -e "s#$old_re.*#$line#" "$rc"
    echo "fix  shell: ~/.zshrc cc-rule line now sources ~/.claude/shell/*.zsh"
    return
  fi
  printf '\n%s\n%s\n' "$marker" "$line" >> "$rc"
  echo "add  shell: ~/.zshrc now sources ~/.claude/shell/*.zsh"
}

install_claude() {
  mkdir -p "$CLAUDE_DIR"
  local item src
  for item in "${ITEMS[@]}"; do
    [ -e "$REPO_DIR/$item" ] || { echo "skip $item: missing in repo"; continue; }
    link_path "$REPO_DIR/$item" "$CLAUDE_DIR/$item" "$item"
  done

  # Skills link one dir at a time: ~/.claude/skills also holds plugin-installed
  # skills this repo must not touch.
  if [ -d "$REPO_DIR/skills" ]; then
    mkdir -p "$CLAUDE_DIR/skills"
    for src in "$REPO_DIR"/skills/*/; do
      src="${src%/}"
      link_path "$src" "$CLAUDE_DIR/skills/$(basename "$src")" "skills/$(basename "$src")"
    done
  fi

  # Husky v9 sources <config>/husky/init.sh before every git hook: yarn shim
  # (incremental + stamped typecheck, CLAUDE.md Heavy Run Queue) for diaflow-expo.
  local husky_dir="${XDG_CONFIG_HOME:-$HOME/.config}/husky"
  mkdir -p "$(dirname "$husky_dir")"
  link_path "$REPO_DIR/husky" "$husky_dir" husky

  if [ "$NO_SETTINGS" -eq 1 ]; then echo "skip settings (--no-settings)"; else install_settings; fi
  install_mcp

  # Plugins, marketplaces, other MCP servers, npx skills: bin/stack.sh restores
  # whatever the snapshot lists and this machine lacks (after install_mcp, so the
  # repo-owned chrome-devtools entry wins). A failed restore never aborts install.
  "$REPO_DIR/bin/stack.sh" restore || echo "warn stack restore failed — rerun bin/stack.sh restore"

  install_shell
}

# Codex reads $CODEX_HOME/AGENTS.md + skills through symlinks; hooks/agents stay Claude-only.
install_codex() {
  mkdir -p "$CODEX_DIR/skills"
  link_path "$REPO_DIR/rules/core.md" "$CODEX_DIR/AGENTS.md" "codex AGENTS.md"
  local s
  for s in "${CODEX_SKILLS[@]}"; do
    [ -d "$REPO_DIR/skills/$s" ] || { echo "skip codex skills/$s: missing in repo"; continue; }
    link_path "$REPO_DIR/skills/$s" "$CODEX_DIR/skills/$s" "codex skills/$s"
  done
  echo "note codex: AGENTS.md = rules/core.md only (no Claude workflow rules/persona); hooks not ported"
}

for t in "${TARGETS[@]}"; do "install_$t"; done

# Tools the hooks/rules shell out to. Missing ones are a warning, not a failure —
# a hook that cannot find jq exits 0 and the session still works.
MISSING=""
for t in jq git node rg; do command -v "$t" >/dev/null 2>&1 || MISSING="$MISSING $t"; done
[ -n "$MISSING" ] && echo "warn missing tools:$MISSING — hooks using them will no-op"

# CLAUDE.md Doc Input reads Office/ebook files via markitdown; failed install never aborts setup
command -v markitdown >/dev/null 2>&1 || uv tool install 'markitdown[all]' || echo "skip markitdown: uv tool install 'markitdown[all]'"

for t in "${TARGETS[@]}"; do
  case "$t" in
    claude) echo "done claude: restart Claude Code so it reloads ~/.claude/settings.json." ;;
    codex) echo "done codex: start a new Codex session to load AGENTS.md + skills." ;;
  esac
done
