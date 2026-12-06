#!/usr/bin/env bash
# The quick checks of a push (ADR 0144): what the first jobs of CI check,
# with no test, so that a push does not make main red for a reason that a
# minute here finds. Several threads push main one after another, and CI
# answers after the push, so a fault of format reached main twice in two
# days and other pushes landed on top of it.
#
#   scripts/check-before-push.sh   each check, with the commits of origin/main..HEAD
#
# As the hook pre-push of Git (a link in the hooks, see
# scripts/install-hooks.sh), it checks the commits that the push sends, and
# the result of CI on main when the push goes to main.
#
# The checks:
#
# - `mix check.push` in platform/: the format, the locked dependencies that
#   nothing uses, the compile with test/support and no warning, Credo
#   (ADR 0147), and the migrations that the resources need. It stops at its
#   first fault.
# - The message of each commit (scripts/check-commit-message.sh, ADR 0060).
# - The upgrade note of each new migration (scripts/check-upgrade-notes.sh,
#   ADR 0073).
# - Secrets in the history (scripts/check-secrets.sh, ADR 0064).
# - For a push to main: the newest result of CI on main. When it is a
#   failure, a push on top of it hides who broke main, so the check stops
#   the push. Fix main first. To push anyway (a fix of main, or a fault of
#   another thread that you have told the coordinator of), run the push
#   with RESCORD_PUSH_ON_RED=1. With no `gh` on the PATH, or no answer from
#   GitHub, the check says so and lets the push go.
#
# It needs mix, as the devenv shell or the environment of a cloud thread
# gives it. The tests are not part of it: run the tests of the change, or
# `mix precommit` for all of them.
set -euo pipefail

zero=0000000000000000000000000000000000000000

root=$(git rev-parse --show-toplevel)
cd "$root"

# The ranges of commits to check, and whether the push goes to main. Git
# gives a hook pre-push one line for each ref:
# `<local ref> <local sha> <remote ref> <remote sha>`.
ranges=()
to_main=false

if [ "$(basename "$0")" = pre-push ]; then
  while read -r _local_ref local_sha remote_ref remote_sha; do
    # A deleted ref sends no commit.
    if [ "${local_sha:-$zero}" = "$zero" ]; then
      continue
    fi

    if [ "$remote_ref" = refs/heads/main ]; then
      to_main=true
    fi

    if [ "${remote_sha:-$zero}" = "$zero" ]; then
      ranges+=("origin/main..$local_sha")
    else
      ranges+=("$remote_sha..$local_sha")
    fi
  done
elif [ "$#" -eq 0 ]; then
  ranges+=("origin/main..HEAD")
else
  echo "Give no argument." >&2
  exit 2
fi

if [ "${#ranges[@]}" -eq 0 ]; then
  exit 0
fi

failed=()

check() {
  local name=$1
  shift
  echo "==> $name"
  if ! "$@"; then
    failed+=("$name")
  fi
}

elixir_checks() {
  if ! command -v mix >/dev/null; then
    cat >&2 <<'EOF'
mix is not on the PATH. Run the push in the devenv shell, or in the
environment of a cloud thread (AGENTS.md, "Commands").
EOF
    return 1
  fi

  (cd platform && env MIX_ENV=test mix check.push)
}

messages() {
  local range
  for range in "${ranges[@]}"; do
    scripts/check-commit-message.sh --range "$range" || return 1
  done
}

secrets() {
  if command -v gitleaks >/dev/null; then
    scripts/check-secrets.sh
  else
    nix shell --inputs-from . nixpkgs#gitleaks -c scripts/check-secrets.sh
  fi
}

# owner/name of the repository on GitHub, from the URL of origin: GitHub
# itself, or the proxy of a cloud thread, whose path ends the same.
github_repo() {
  local url
  url=$(git remote get-url origin)
  url=${url//:/\/}
  url=${url%.git}
  url=${url%/}
  echo "${url#"${url%/*/*}/"}"
}

main_ci() {
  if ! command -v gh >/dev/null; then
    echo "gh is not on the PATH, so the result of CI on main is not checked."
    return 0
  fi

  local repo newest
  repo=${RESCORD_GITHUB_REPO:-$(github_repo)}

  # The newest run of CI on main that has a result: a cancelled run has none.
  if ! newest=$(gh run list --repo "$repo" --workflow ci.yml --branch main \
    --status completed --limit 20 --json conclusion,headSha,url \
    --jq '[.[] | select(.conclusion != "cancelled" and .conclusion != "skipped")][0]
          | select(. != null) | "\(.conclusion) \(.headSha[0:7]) \(.url)"'); then
    echo "GitHub gave no answer, so the result of CI on main is not checked."
    return 0
  fi

  if [ -z "$newest" ]; then
    echo "CI on main has no result yet."
    return 0
  fi

  local conclusion sha url
  read -r conclusion sha url <<<"$newest"

  if [ "$conclusion" = success ]; then
    echo "CI on main passed at $sha."
    return 0
  fi

  if [ "${RESCORD_PUSH_ON_RED:-}" = 1 ]; then
    echo "CI on main failed at $sha ($url). RESCORD_PUSH_ON_RED=1, so the push goes."
    return 0
  fi

  cat >&2 <<EOF
CI on main failed at $sha:

  $url

A push on top of a red main hides who broke it. Fix main first. If this
push is the fix, or the fault belongs to another thread that you have
told the coordinator of, push again with RESCORD_PUSH_ON_RED=1.
EOF

  # A fix can be on main already, with its run still going.
  local running
  if running=$(gh run list --repo "$repo" --workflow ci.yml --branch main \
    --limit 5 --json status,headSha,url \
    --jq '[.[] | select(.status != "completed")][0] | select(. != null)
          | "\(.headSha[0:7]) \(.url)"') && [ -n "$running" ]; then
    echo "A run of CI on main is still going, at ${running% *}: wait for its result." >&2
  fi
  return 1
}

check "Format, unused dependencies, compile and migrations" elixir_checks
check "The messages of the commits" messages
check "The upgrade notes of the migrations" scripts/check-upgrade-notes.sh
check "Secrets" secrets

if [ "$to_main" = true ]; then
  check "The result of CI on main" main_ci
fi

if [ "${#failed[@]}" -gt 0 ]; then
  echo >&2
  echo "These checks failed, so the push stops:" >&2
  printf '  - %s\n' "${failed[@]}" >&2
  exit 1
fi

echo "Each check passed."
