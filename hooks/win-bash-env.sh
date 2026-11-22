# Git Bash on Windows only: install.sh points settings `env.BASH_ENV` here, so every non-interactive bash
# (hooks, statusline, Bash tool) sources it first. Never used on macOS/Linux.

# Git's coreutils before C:\Windows\System32 (its find.exe / sort.exe shadow GNU find / sort).
case "$PATH" in /usr/bin:*) ;; *) PATH="/usr/bin:$PATH" ;; esac

# Native jq.exe writes CRLF unless -b: a trailing \r breaks every `[ "$x" = … ]` in the gates.
jq() { command jq -b "$@"; }
