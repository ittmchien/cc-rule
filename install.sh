#!/usr/bin/env bash
# install: symlink repo's CLAUDE.md/rules/hooks/commands into ~/.claude
# Existing real files/dirs are backed up to <name>.bak-<timestamp>, never deleted.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="$HOME/.claude"
ITEMS=(CLAUDE.md rules hooks commands)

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

echo "done. Hooks fire only if referenced in ~/.claude/settings.json — this repo ships settings.example.json as a reference, it does NOT link it."
