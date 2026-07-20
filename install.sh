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

echo "done. Note: hooks fire only if referenced in ~/.claude/settings.json (not managed by this repo)."
