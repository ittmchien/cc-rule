#!/bin/bash
# Prints the base a branch was cut from (dev | release | unknown): first commit of <branch> on only one base's
# first-parent line wins. First-parent only, since a merged -test MR puts the branch tip in dev as a 2nd parent.
set -u
DEV=${1:-origin/dev}; REL=${2:-origin/release}; BR=${3:-HEAD}
awk 'FILENAME == ARGV[1] { d[$1] = 1; next }
     FILENAME == ARGV[2] { r[$1] = 1; next }
     ($1 in d) || ($1 in r) { print (($1 in d) && ($1 in r)) ? "unknown" : ($1 in d) ? "dev" : "release"; found = 1; exit }
     END { if (!found) print "unknown" }' \
  <(git rev-list --first-parent "$DEV") <(git rev-list --first-parent "$REL") <(git rev-list --first-parent "$BR")
