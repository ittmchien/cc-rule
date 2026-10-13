# Sourced by husky v9 before every git hook (~/.config/husky → cc-rule husky/,
# linked by install.sh; also sourced by hooks/typecheck-queue.sh).
# Speed up diaflow-expo pre-commit typecheck: put the yarn shim first on PATH so
# `yarn typecheck` runs tsc with --incremental and honors the typecheck stamp.
# Remove the ~/.config/husky link to disable.
case "$PWD" in
  "$HOME"/company/diaflow-expo* | "$HOME"/company/deploy-diaflow-expo*)
    export PATH="$HOME/.config/husky/bin:$PATH"
    ;;
esac
