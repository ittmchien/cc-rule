# Windows verification (agent-run)

Phase 1 Windows support (branch `feat/windows-support`) was built and tested on macOS only; every Windows branch is untested. An agent on a Windows machine runs this list top to bottom, fixes failures, and reports.

## Rules for the agent

- Shell: Git Bash (Git for Windows). Repo = this clone, branch `feat/windows-support`.
- Run each check, compare with **Expect**. FAIL → fix in the named file, re-run that check, continue.
- Fixes must keep macOS byte-identical in behavior: put Windows logic behind `CC_WIN` (hooks, from `$OSTYPE` in `hooks/hook-lib.sh`) or `OS=win` (`install.sh`). Never change a mac branch.
- Hooks must fail OPEN on unexpected Windows input (never deny/block work because of a path or tool quirk).
- Known degraded on Windows (phase 2, do NOT fix here): macOS dialogs/notifications/idle detection, process/port gates (`pgrep`/`lsof`/`ps -o`: dev-server ownership, Next pause, Chrome close on Stop, typecheck-queue pgrep), zsh shell functions.
- Commit fixes on `feat/windows-support` per repo rules (rule-repo trim before commit), push when the user asks.

## Checks

| # | Check | Command | Expect | FAIL → look at |
|---|---|---|---|---|
| 1 | Shell + tools | `echo "$OSTYPE"; command -v git jq rg perl node bash` | `msys`; all found | install missing via `winget` (jqlang.jq, BurntSushi.ripgrep.MSVC, OpenJS.NodeJS) |
| 2 | Home matches | `[ "$HOME" = "$(cygpath -u "$USERPROFILE")" ] && echo ok` | `ok` | `install.sh` `win_preflight`; set `HOME` in Git Bash |
| 3 | LF checkout | `git ls-files --eol hooks/hook-lib.sh install.sh` | `i/lf w/lf` both | `.gitattributes`; re-clone (renormalize fixes index only) |
| 4 | Install | `bash install.sh --target claude` | `(junction)` lines, exit 0 | `install.sh` `link_path_win` (PowerShell `New-Item -ItemType Junction`) |
| 5 | Idempotent | run 4 again; `ls ~/.claude \| grep -c 'bak-'` before/after | all `ok`; no new `.bak-*` (besides `settings.json.bak`) | `link_path_win` `-ef` / `cmp -s` checks |
| 6 | Junctions | `powershell -NoProfile -Command "(Get-Item $env:USERPROFILE\.claude\hooks).LinkType"` | `Junction` | `link_path_win` |
| 7 | CLAUDE.md stub | `cat ~/.claude/CLAUDE.md` | one line `@~/<repo path>/CLAUDE.md` (spaces as `\ `) or `@C:/…/CLAUDE.md` | `install.sh` `import_ref` |
| 8 | Settings env | `jq '.env \| {CLAUDE_CODE_USE_POWERSHELL_TOOL, BASH_ENV}' ~/.claude/settings.json` | `"0"` and path to `hooks/win-bash-env.sh` | `install.sh` settings merge |
| 9 | Hook commands quoted | `jq -r '[.hooks[][].hooks[].command] \| map(select(startswith("$HOME/"))) \| length' ~/.claude/settings.json` | `0` (all start with `"$HOME"/`) | `install.sh` jq `walk` transform |

Restart Claude Code now (settings `env` is read at start). Remaining checks run inside a Claude session, via the Bash tool unless noted.

| # | Check | Command | Expect | FAIL → look at |
|---|---|---|---|---|
| 10 | BASH_ENV active | `echo "$BASH_ENV"; type jq \| head -1` | path set; `jq is a function` | settings `env`; `hooks/win-bash-env.sh` |
| 11 | jq no CRLF | `jq -n '"x"' \| od -c` | `x  \n`, no `\r` | `win-bash-env.sh` (`jq -b`; older jq lacks `-b` → upgrade jq) |
| 12 | PATH order | `type -a find sort \| head -2` | `/usr/bin/find`, `/usr/bin/sort` | `win-bash-env.sh` PATH line |
| 13 | Hash tools | `command -v shasum sha1sum sha256sum` | at least `sha1sum` + `sha256sum` | `hook-lib.sh` `sha_hash`; `deps-install.sh` `SHA1` |
| 14 | mtime + markers | `. ~/.claude/hooks/hook-lib.sh; f=/tmp/cc-mt-test; touch "$f"; mtime "$f"; marker_fresh "$f" && echo fresh; rm -f "$f"` | integer, then `fresh` | `hook-lib.sh` `mtime` (GNU `stat -c %Y` branch) |
| 15 | Payload format | add temp hook to `~/.claude/settings.json` `.hooks.PreToolUse`: `{"matcher":"Write","hooks":[{"type":"command","command":"cat > \"$TEMP/cc-payload.json\""}]}`, restart, Write any scratch file, then `jq '{cwd, scratchpad_dir, fp: .tool_input.file_path}' "$TEMP/cc-payload.json"`. REMOVE the temp hook after. | paths like `C:\\…`; `scratchpad_dir` present | record actual format; adjust `hook-lib.sh` `norm_path` if different |
| 16 | Payload normalize | `IN=$(cat "$TEMP/cc-payload.json"); . ~/.claude/hooks/hook-lib.sh; norm_payload; jq -r '.cwd, .tool_input.file_path' <<< "$IN"` | `/c/…` forms | `hook-lib.sh` `norm_payload` |
| 17 | Git toplevel | in a `~/company/<repo>`: `git rev-parse --show-toplevel; . ~/.claude/hooks/hook-lib.sh; git_toplevel` | `C:/…` then `/c/…` | `hook-lib.sh` `git_toplevel` |
| 18 | Edit-routing cycle (main loop) | Edit a `.ts` file in a `~/company` repo | denied `EDIT ROUTING`; `touch` the marker from the msg; retry → allowed | `edit-routing-gate.sh`, `is_project_path`, check 14 |
| 19 | Scratchpad exempt | main-loop Write to the session scratchpad | allowed, no edit-routing deny | `hook-lib.sh` `is_project_path` / `is_win_tmp` |
| 20 | Git scope gate | in a `~/company` repo: `git add -A` | denied by `git-rules-guard.sh` | `gate-lib.sh` CWD/REPO_ROOT normalization |
| 21 | Machine-wide gate | in any repo: `git rebase main` | denied (Merge Never Rebase) | `git-rules-guard.sh` |
| 22 | Codex test gate | `~/.claude/hooks/codex-exec.sh --check; echo $?`, then main-loop Edit of `*.test.ts` in `~/company` with no Codex run | `3` (no Codex) → edit allowed; `0` → denied, msg names `codex exec` | `hook-lib.sh` `codex_available`; `codex-test-gate.sh` (`gated_test_path`, `norm_payload`) |
| 23 | Codex background stamp (only if check 22 printed `0`) | run the tdd-tester step-2 `codex exec` with `run_in_background`, wait, then edit the test | allowed | `codex-test-gate.sh` `task_output_path` (`scratchpad_dir` → `../tasks/<id>.output`) |
| 24 | Statusline | look at the status bar | renders | settings `statusLine` (quoted node path) |
| 25 | Browser MCP | `claude mcp list` (terminal) | `chrome-devtools` connected, command = absolute `bash.exe` | `install.sh` MCP registration; `bin/browser-mcp.sh` (Chrome Beta path, `cygpath -w` args) |
| 26 | Skills via junction | `/skills` (or ask the agent to list skills) | repo skills listed (`commit-flow`, `read-task`…) | junction issue (#41177) → fall back to copy for `skills/*` in `link_path_win` |
| 27 | Rules loaded | ask the agent whether `rules/core.md` "Core Rules" is in context | yes | rules junction; check 26 |
| 28 | Codex install (if codex present) | `bash install.sh --target codex; head -1 ~/.codex/AGENTS.md; ls ~/.codex/skills` | `# Rules for Codex (generated …`; every repo skill listed | `install.sh` `install_codex` → `hooks/codex-agents.sh` |

## Report

Table: `# | PASS/FAIL | actual output (short) | fix (file:line) or —`. Then: payload format seen (check 15), anything still failing, and the commit hashes of fixes.
