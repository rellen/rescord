#!/usr/bin/env bash
# Installs the hooks of Git of Rescord in this clone, each as a link to its
# script:
#
#   commit-msg  scripts/check-commit-message.sh  Conventional Commits (ADR 0060)
#   pre-commit  scripts/check-secrets.sh         secrets in the commit (ADR 0064)
#   pre-push    scripts/check-before-push.sh     the quick checks of a push (ADR 0144)
#
# The devenv shell runs it each time it starts. Without the shell, as in a
# cloud thread, run it once after the clone. A hook that is there stays.
set -euo pipefail

root=$(git rev-parse --show-toplevel)
hooks=$(git rev-parse --path-format=absolute --git-path hooks)
mkdir -p "$hooks"

link() {
  local hook=$1 script=$2
  if [ -e "$hooks/$hook" ] || [ -L "$hooks/$hook" ]; then
    echo "$hook: there already, kept"
  else
    ln -s "$root/scripts/$script" "$hooks/$hook"
    echo "$hook: installed"
  fi
}

link commit-msg check-commit-message.sh
link pre-commit check-secrets.sh
link pre-push check-before-push.sh
