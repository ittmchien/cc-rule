# Sourced by husky v9 before every git hook (~/.config/husky → cc-rule husky/,
# linked by install.sh; also sourced by hooks/typecheck-queue.sh).
# Speed up diaflow-expo pre-commit typecheck: put the yarn shim first on PATH so
# `yarn typecheck` runs tsc with --incremental and honors the typecheck stamp.
# Remove the ~/.config/husky link to disable.
case "$PWD" in
  "$HOME"/company/diaflow-expo* | "$HOME"/company/deploy-diaflow-expo*)
    export PATH="$HOME/.config/husky/bin:$PATH"
    # GUI/IDE git clients skip ~/.zshrc → set the shared turbo cache + tsc preload here too (no-op when already set)
    export TURBO_CACHE_DIR="${TURBO_CACHE_DIR:-$HOME/.cache/turbo-diaflow}"
    TSC_PRELOAD="$HOME/.config/tsc-incremental/preload.cjs"
    case " ${NODE_OPTIONS:-} " in
      *"$TSC_PRELOAD"*) ;;
      *) [ -f "$TSC_PRELOAD" ] && export NODE_OPTIONS="${NODE_OPTIONS:-} --require $TSC_PRELOAD" ;;
    esac
    ;;
esac
