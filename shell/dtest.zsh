# dtest: run unit tests only in workspaces changed vs a base ref (sourced from ~/.zshrc, stored in cc-rule)
# Usage: dtest [base-ref]   (default origin/release; includes uncommitted + untracked changes)
# ponytail: changed workspaces only, no dependents and no cache; a turbo `test` task in turbo.json adds both.
dtest() {
  local base="${1:-origin/release}"
  git rev-parse --verify --quiet "$base" >/dev/null || { echo "dtest: unknown ref $base" >&2; return 1; }
  # --since selects the workspaces itself (yarn rejects it combined with -A)
  yarn workspaces foreach --since="$base" -p run test
}
