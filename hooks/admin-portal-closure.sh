#!/bin/bash
# Hotfix Flow admin-portal auto-MR: print the workspace dep closure of @diaflow/admin-portal
# (dependencies + devDependencies, transitive over workspace names) as `loc|loc|...`.
# No admin-portal workspace -> prints nothing, exit 0. yarn/node failure -> stderr + non-zero.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

# Not a diaflow-style repo (e.g. yarn v1 has no `workspaces list`) -> nothing to resolve.
git grep -qE '"name"[[:space:]]*:[[:space:]]*"@diaflow/admin-portal"' -- '*package.json' || exit 0

yarn workspaces list --json | node -e '
const fs = require("fs");
const byName = new Map();
for (const line of fs.readFileSync(0, "utf8").split("\n").filter(Boolean)) {
  const { name, location } = JSON.parse(line);
  byName.set(name, location);
}
const root = "@diaflow/admin-portal";
if (!byName.has(root)) process.exit(0);
const seen = new Set([root]);
const queue = [root];
while (queue.length) {
  const pkg = JSON.parse(fs.readFileSync(byName.get(queue.shift()) + "/package.json", "utf8"));
  for (const dep of Object.keys({ ...pkg.dependencies, ...pkg.devDependencies })) {
    if (byName.has(dep) && !seen.has(dep)) { seen.add(dep); queue.push(dep); }
  }
}
console.log([...seen].map((n) => byName.get(n)).join("|"));
'
