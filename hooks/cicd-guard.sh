#!/bin/bash
# PreToolUse (Edit|Write|MultiEdit|NotebookEdit|Bash): core.md "CI/CD & DevOps Files" — denies writes to
# pipeline/container/server/infra files until the user OKs the change (one-shot cicd-ok marker).
# ponytail: textual Bash extractor — rm/mv/cp and git checkout/restore pass; parse them if that matters.
set -u
. "$(dirname "$0")/hook-lib.sh"
. "$(dirname "$0")/bash-write-targets-lib.sh"
IN=$(cat)
norm_payload # Windows: payload paths C:\… → /c/… (hook-lib)
IFS=$'\x1f' read -r TOOL CWD SID < <(jq -r '[.tool_name // "", .cwd // "", .session_id // "nosession"] | join("\u001f")' <<< "$IN" 2>/dev/null)
MARK="/tmp/claude-cicd-ok-$SID"

# Pipelines, container/server config, deploy/build-service config, infra-as-code (path segment or file name).
CICD_RE='(^|/)(\.gitlab-ci[^/]*|\.gitlab/.*|\.github/(workflows|actions)/.*|\.circleci/.*|Jenkinsfile[^/]*|azure-pipelines[^/]*|bitbucket-pipelines[^/]*|\.travis\.ya?ml|Dockerfile[^/]*|[^/]*\.dockerignore|docker-compose[^/]*|compose\.ya?ml|docker/.*|nginx/.*|nginx[^/]*\.conf|k8s/.*|kubernetes/.*|helm/.*|Chart\.ya?ml|terraform/.*|[^/]+\.tf(vars)?|ansible/.*|infra/.*|eas\.json|vercel\.json|netlify\.toml|fly\.toml|serverless\.ya?ml|skaffold\.ya?ml|Procfile|ecosystem\.config\.[cm]?js|(amplify|buildspec|cloudbuild|appspec)\.ya?ml)$'

case "$TOOL" in
  Edit|Write|MultiEdit) TARGETS=$(jq -r '.tool_input.file_path // empty' <<< "$IN") ;;
  Bash) TARGETS=$(bash_write_targets "$(jq -r '.tool_input.command // empty' <<< "$IN")" "$CWD") ;;
  *) exit 0 ;;
esac

# Repo-relative match: a checkout under e.g. ~/infra/ isn't blocked wholesale.
HIT=""
while read -r t; do
  [ -n "$t" ] || continue
  case "$t" in /*) ;; *) t="$CWD/$t" ;; esac
  top=$(git_toplevel "$(dirname "$t")") || top="" # same form as $t (hook-lib)
  rel=${t#"${top:+$top/}"}
  printf '%s\n' "$rel" | grep -qE "$CICD_RE" && { HIT=$t; break; }
done <<< "$TARGETS"
[ -n "$HIT" ] || exit 0
# User-approved: marker covers one write, then is spent.
if marker_fresh "$MARK"; then
  rm -f "$MARK"
  exit 0
fi
pretool_decision deny "core.md CI/CD & DevOps Files: '$HIT' is CI/CD/DevOps config. STOP, ASK the user (what + why). User OK → \`touch $MARK\` (own Bash call, main loop), retry; one marker = one write."
exit 0
