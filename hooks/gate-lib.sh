# gate-lib: shared target-dir resolution + ~/company scoping for git gate hooks.
# Caller must set CMD and CWD before sourcing; defines resolve_dir and sets
# TARGET_DIR, REPO_ROOT, MAIN_ROOT, IN_SCOPE, CODE_FILE_RE.

# streamline: code-file extension list shared by the commit gates
CODE_FILE_RE='\.(ts|tsx|js|jsx|mjs|cjs|py|go|rs|css|scss|vue|svelte|java|kt|swift|rb|php|c|h|cpp|hpp|sql|ipynb)$'
#
# tool_input.cwd is the session's pinned project dir, NOT necessarily where
# the git command actually runs — `cd other-repo && git commit` (or
# `git -C other-repo commit`) targets a different repo entirely. Best-effort
# resolve the real target dir from the command string first.
# ponytail: regex extraction, not a real shell parser — handles the common
# single `cd`/`-C` case; multiple chained `cd`s resolve the last one relative
# to CWD. Upgrade path: `bash -n`-assisted parsing if that shows up in practice.
resolve_dir() {
  local raw="$1"
  raw="${raw%\"}"; raw="${raw#\"}"
  raw="${raw%\'}"; raw="${raw#\'}"
  # `cd ~/x` arrives unexpanded — resolve it, else the session cwd wins and a
  # repo outside ~/company gets the company git gates.
  case "$raw" in "~") raw="$HOME" ;; "~/"*) raw="$HOME/${raw#\~/}" ;; esac
  [ -z "$raw" ] && return 1
  if [[ "$raw" = /* ]]; then
    (cd "$raw" 2>/dev/null && pwd)
  else
    (cd "$CWD" 2>/dev/null && cd "$raw" 2>/dev/null && pwd)
  fi
}

# Windows: payload cwd → /c/… form (callers read it raw from the payload) so the scope test below matches $HOME.
[ "$CC_WIN" = 1 ] && CWD=$(norm_path "$CWD")

GITC_RAW=$(printf '%s' "$CMD" | grep -oE 'git[[:space:]]+-C[[:space:]]+[^[:space:]]+' | tail -1 | sed -E 's/^git[[:space:]]+-C[[:space:]]+//')
CD_RAW=$(printf '%s' "$CMD" | grep -oE '(^|&&|;)[[:space:]]*cd[[:space:]]+[^&;]+' | tail -1 | sed -E 's/^(&&|;)?[[:space:]]*cd[[:space:]]+//; s/[[:space:]]+$//')

TARGET_DIR=""
[ -n "$GITC_RAW" ] && TARGET_DIR=$(resolve_dir "$GITC_RAW")
[ -z "$TARGET_DIR" ] && [ -n "$CD_RAW" ] && TARGET_DIR=$(resolve_dir "$CD_RAW")
[ -z "$TARGET_DIR" ] && TARGET_DIR="$CWD"

REPO_ROOT=$(git_toplevel "$TARGET_DIR")
[ -z "$REPO_ROOT" ] && REPO_ROOT="$TARGET_DIR"

# A linked worktree can live anywhere, but its git-common-dir always points
# back at the MAIN checkout's .git — scope on that too.
MAIN_GIT_DIR=$(git -C "$TARGET_DIR" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
[ "$CC_WIN" = 1 ] && MAIN_GIT_DIR=$(norm_path "$MAIN_GIT_DIR") # Git for Windows prints C:/…
MAIN_ROOT="${MAIN_GIT_DIR%/.git}"

# Git rules scope: only repos under ~/company (see global CLAUDE.md)
IN_SCOPE=0
for p in "$REPO_ROOT" "$MAIN_ROOT"; do
  case "$p" in
    "$HOME/company"/*|"$HOME/company") IN_SCOPE=1 ;;
  esac
done

# review-snapshot: fingerprint of the pending CODE changes in repo $1 (tracked
# vs HEAD, staged, untracked) — shared by review-snapshot.sh (review start) and
# commit-gates.sh (commit) so both compute it identically. Code files only:
# the docs-sync step edits docs AFTER review by design.
# ponytail: newline-split paths (a filename containing \n hashes wrong) and
# working-tree content only (staged-then-reverted content not distinguished);
# upgrade to `git ls-files -s` blob ids if that ever matters.
pending_code_hash() {
  ( cd "$1" 2>/dev/null || exit 0
    pending_code_files . | while IFS= read -r f; do
      printf '%s %s\n' "$f" "$(git hash-object -- "$f" 2>/dev/null || echo deleted)"
    done
  ) | sha_hash 256 | cut -d' ' -f1
}

# DRY: sorted unique pending CODE paths in repo $1 (tracked vs HEAD, staged,
# untracked) — the one list behind pending_code_hash and pending_code_lines.
# Merge in progress: diff vs HEAD lists every incoming file → keep only paths that also
# differ from MERGE_HEAD (own resolutions/edits); theirs-only files equal MERGE_HEAD.
pending_code_files() {
  ( cd "$1" 2>/dev/null || exit 0
    if is_merging .; then
      { { git diff HEAD --name-only -z; git diff --cached --name-only -z; } | tr '\0' '\n' | sort -u
        git diff MERGE_HEAD --name-only -z | tr '\0' '\n' | sort -u; } | sort | uniq -d
    else
      { git diff HEAD --name-only -z; git diff --cached --name-only -z; } | tr '\0' '\n'
    fi
    git ls-files --others --exclude-standard -z | tr '\0' '\n'
  ) 2>/dev/null | grep -E "$CODE_FILE_RE" | sort -u
}

# Review-model gate: added+deleted lines over the pending code files of repo $1
# (tracked vs HEAD via numstat, untracked counted whole; binary "-" counts 0).
# Merge: only paths in BOTH parents' numstat (= pending_code_files), each at its smaller count
# ≈ own resolution lines, not the incoming hunks.
# ponytail: per-file min, not a true 3-way own-lines count; upgrade if the size gate misfires.
pending_code_lines() {
  ( cd "$1" 2>/dev/null || { echo 0; exit 0; }
    bases=HEAD; is_merging . && bases="HEAD MERGE_HEAD"
    { for b in $bases; do git diff "$b" --numstat --no-renames 2>/dev/null | grep -E "$CODE_FILE_RE"; done |
        awk -F'\t' -v need="$(wc -w <<< "$bases")" '{ n = $1 + $2; c[$3]++; if (!($3 in m) || n < m[$3]) m[$3] = n }
          END { for (f in m) if (c[f] == need) print m[f] }'
      git ls-files --others --exclude-standard -z 2>/dev/null | tr '\0' '\n' | grep -E "$CODE_FILE_RE" |
        while IFS= read -r f; do wc -l < "$f"; done
    } | awk '{ n += $1 } END { print n + 0 }' )
}
