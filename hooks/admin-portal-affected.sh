#!/bin/bash
# Hotfix Flow admin-portal auto-MR: which changed files does @diaflow/admin-portal actually use?
#   admin-portal-affected.sh <base-ref> <file>...   (repo-relative paths, e.g. own commits' files)
# Prints each affected file, then its import chain back to apps/admin-portal (`  <- importer`).
# Nothing printed = admin-portal unaffected. No admin-portal workspace -> nothing, exit 0.
# yarn/node/tsc failure or an unresolvable internal import -> stderr + non-zero (never a silent "no").
#
# DP-4339 fix: the old check matched whole workspace packages, so any builder-web edit flagged
# admin-portal. Now symbol-level: each imported name is followed through barrels to the file that
# declares it (TypeScript checker), so `import { X } from "@diaflow/builder-web/screens"` reaches
# X's file only. Type-only imports skipped; namespace / dynamic / require / side-effect imports take
# the whole module. Files only evaluated through a barrel count when they have top-level side
# effects. Locale JSON whose change only ADDS keys doesn't count (nothing shipped reads a new key).
# Files outside a package's src/ (configs, package.json, tsconfig, index.html) and non-script
# assets (css, svg…) in admin-portal's dep packages always count; tests/stories/docs never do.
# ponytail: static reachability — UI gated off by props at runtime (e.g. builder toolbar hidden by
# customTopRight) still counts, so the caller reads the chain; template-literal import() and
# import.meta.glob aren't followed (none in admin-portal's runtime graph today).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
[ $# -ge 1 ] || { echo "usage: $0 <base-ref> <file>..." >&2; exit 2; }
[ $# -ge 2 ] || exit 0 # no changed files -> nothing affected

# Not a diaflow-style repo (e.g. yarn v1 has no `workspaces list`) -> nothing to resolve.
# git grep: 1 = no match (skip), >1 = real error (fail).
rc=0
git grep -qE '"name"[[:space:]]*:[[:space:]]*"@diaflow/admin-portal"' -- '*package.json' || rc=$?
[ "$rc" -eq 0 ] || { [ "$rc" -eq 1 ] && exit 0; exit "$rc"; }

BASE=$(git merge-base "$1" HEAD) || { echo "admin-portal-affected: no merge-base of $1 and HEAD" >&2; exit 1; }
shift
WS=$(yarn workspaces list --json)
WS="$WS" BASE="$BASE" node - "$@" <<'NODE'
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");
const root = process.cwd();
const ROOT_PKG = "@diaflow/admin-portal";
const isIgnored = (f) =>
  /\.(test|spec|stories)\.[cm]?[jt]sx?$|\/__(tests|mocks)__\/|\/test-setup\.[cm]?[jt]sx?$|\/vitest\.config\.|\.(md|mdx|snap)$/.test(f);
const isScript = (f) => /\.[cm]?[jt]sx?$/.test(f);
// Traced through the import graph: script/JSON inside a src/ dir; everything else counts outright.
const isTraceable = (f) => f.includes("/src/") && (isScript(f) || f.endsWith(".json")) && !/\.config\.[cm]?[jt]s$/.test(f);

// Workspace dep closure of admin-portal (deps + devDeps) = cheap pre-filter.
const byName = new Map();
for (const line of process.env.WS.split("\n").filter(Boolean)) {
  const { name, location } = JSON.parse(line);
  byName.set(name, location);
}
if (!byName.has(ROOT_PKG)) process.exit(0);
const seen = new Set([ROOT_PKG]);
const pending = [ROOT_PKG];
while (pending.length) {
  const pkg = JSON.parse(fs.readFileSync(byName.get(pending.shift()) + "/package.json", "utf8"));
  for (const dep of Object.keys({ ...pkg.dependencies, ...pkg.devDependencies })) {
    if (byName.has(dep) && !seen.has(dep)) { seen.add(dep); pending.push(dep); }
  }
}
const closureDirs = [...seen].map((n) => byName.get(n) + "/");
const changed = process.argv.slice(2).filter((f) => !isIgnored(f) && closureDirs.some((d) => f.startsWith(d)));
if (!changed.length) process.exit(0);

const affected = new Map(); // file -> chain lines
for (const f of changed.filter((f) => !isTraceable(f))) affected.set(f, ["  <- (config/asset in admin-portal dep package)"]);
const traceable = changed.filter(isTraceable);

if (traceable.length) {
  const ts = require(path.join(root, "node_modules/typescript"));
  const host = { ...ts.sys, onUnRecoverableConfigFileDiagnostic(d) { throw new Error(ts.flattenDiagnosticMessageText(d.messageText, "\n")); } };
  const cfg = ts.getParsedCommandLineOfConfigFile(byName.get(ROOT_PKG) + "/tsconfig.json", {}, host);
  const entries = cfg.fileNames.filter((f) => !isIgnored(f));
  if (!entries.length) throw new Error("admin-portal tsconfig yields no source files");
  const options = { ...cfg.options, noEmit: true };
  const program = ts.createProgram({ rootNames: entries, options });
  const checker = program.getTypeChecker();

  // BFS over files; parent = first importer, for the printed chain.
  const parent = new Map();
  const queue = [];
  let importer = null;
  const inRepo = (f) => f.startsWith(root + "/") && !f.includes("/node_modules/");
  const addFile = (f) => {
    if (!f || !inRepo(f) || parent.has(f)) return;
    parent.set(f, importer);
    const sf = program.getSourceFile(f);
    if (sf) queue.push(sf);
  };
  // Module specifier -> file. Internal (relative / @diaflow) code that can't be resolved fails
  // loudly: a silently dropped edge would read as "admin-portal unaffected".
  const ASSET = /\.(css|scss|sass|less|svg|png|jpe?g|gif|webp|avif|ico|woff2?|ttf|otf|mp4|webm|lottie)$/;
  const resolveFile = (spec, sf) => {
    const text = spec.text.replace(/\?.*$/, "");
    const hit = ts.resolveModuleName(text, sf.fileName, options, ts.sys).resolvedModule;
    if (hit) return hit.resolvedFileName;
    const local = path.resolve(path.dirname(sf.fileName), text);
    if (/^\.\.?\//.test(text) && fs.existsSync(local)) return local;
    if (/^(\.\.?\/|@diaflow\/)/.test(text) && !ASSET.test(text)) {
      throw new Error(`unresolved import "${spec.text}" in ${path.relative(root, sf.fileName)}`);
    }
    return null; // external package or package-exported asset
  };
  const expanded = new Set(); // module symbols already expanded (namespace re-export cycles)
  const addExports = (mod) => {
    if (expanded.has(mod)) return;
    expanded.add(mod);
    for (const e of checker.getExportsOfModule(mod)) addSymbol(e);
  };
  // Symbol -> its declaring files; a namespace (`export * as ns`) expands to all its exports.
  const addSymbol = (sym) => {
    const target = sym && sym.flags & ts.SymbolFlags.Alias ? checker.getAliasedSymbol(sym) : sym;
    for (const d of target?.declarations ?? []) addFile(d.getSourceFile().fileName);
    if (target && target.flags & ts.SymbolFlags.ValueModule) addExports(target);
  };
  // Whole module (namespace / dynamic / require / side-effect import).
  const addModule = (spec, sf) => {
    addFile(resolveFile(spec, sf));
    const mod = checker.getSymbolAtLocation(spec);
    if (mod) addExports(mod);
  };

  for (const f of entries) addFile(f);
  while (queue.length) {
    const sf = queue.shift();
    importer = sf.fileName;
    const visit = (node) => {
      if (ts.isImportDeclaration(node)) {
        const clause = node.importClause;
        if (!clause) return addModule(node.moduleSpecifier, sf);
        if (clause.isTypeOnly) return;
        resolveFile(node.moduleSpecifier, sf); // fail-fast on a broken internal edge
        if (clause.name) addSymbol(checker.getSymbolAtLocation(clause.name));
        const nb = clause.namedBindings;
        if (nb && ts.isNamespaceImport(nb)) addModule(node.moduleSpecifier, sf);
        else if (nb) for (const el of nb.elements) if (!el.isTypeOnly) addSymbol(checker.getSymbolAtLocation(el.name));
        return;
      }
      if (ts.isImportEqualsDeclaration(node) && !node.isTypeOnly && ts.isExternalModuleReference(node.moduleReference)) {
        const ref = node.moduleReference.expression;
        if (ts.isStringLiteralLike(ref)) addModule(ref, sf);
        return;
      }
      if (ts.isCallExpression(node)) {
        const isImport = node.expression.kind === ts.SyntaxKind.ImportKeyword;
        const isRequire = ts.isIdentifier(node.expression) && node.expression.text === "require";
        const arg = node.arguments[0];
        if ((isImport || isRequire) && arg && ts.isStringLiteralLike(arg)) addModule(arg, sf);
      }
      ts.forEachChild(node, visit);
    };
    visit(sf);
  }

  // Evaluated only via a barrel (`export … from`) or bare import yet never symbol-reached: matters
  // only when the module runs code at load (top-level expression statements, e.g. registration).
  const hasTopLevelSideEffects = (sf) =>
    sf.statements.some((s) => ts.isExpressionStatement(s) && !ts.isStringLiteral(s.expression));

  // Locale JSON change that only adds keys: nothing already shipped reads them.
  const flatten = (v, pre = "", out = new Map()) => {
    const isObject = v && typeof v === "object" && !Array.isArray(v);
    if (isObject && Object.keys(v).length) for (const [k, x] of Object.entries(v)) flatten(x, pre + "\u0000" + k, out);
    else out.set(pre, JSON.stringify(v));
    return out;
  };
  const existsAtBase = (f) => {
    try { execFileSync("git", ["cat-file", "-e", `${process.env.BASE}:${f}`], { stdio: "ignore" }); return true; }
    catch { return false; } // cat-file -e: non-zero = path absent at base (BASE itself is validated)
  };
  const onlyAddsLocaleKeys = (f) => {
    if (!/\/(locales?|i18n)\//.test(f)) return false;
    if (!existsAtBase(f)) return true; // new locale file: only code that imports it can ship it
    const before = flatten(JSON.parse(execFileSync("git", ["show", `${process.env.BASE}:${f}`], { encoding: "utf8" })));
    const now = flatten(JSON.parse(fs.readFileSync(f, "utf8")));
    return [...before].every(([k, v]) => now.get(k) === v);
  };

  for (const f of traceable) {
    const abs = path.resolve(root, f);
    if (f.endsWith(".json") && onlyAddsLocaleKeys(f)) continue;
    if (parent.has(abs)) {
      const chain = [];
      for (let p = parent.get(abs); p; p = parent.get(p)) chain.push("  <- " + path.relative(root, p));
      affected.set(f, chain);
      continue;
    }
    const sf = program.getSourceFile(abs);
    if (sf && isScript(f) && hasTopLevelSideEffects(sf)) affected.set(f, ["  <- (loaded via barrel/bare import; top-level side effects)"]);
  }
}

for (const [f, chain] of affected) console.log([f, ...chain].join("\n"));
NODE
