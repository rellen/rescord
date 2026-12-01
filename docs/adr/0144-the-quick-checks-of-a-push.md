# ADR 0144: The quick checks of a push

Status: accepted (the maintainer chose the script, the hook and the rule
on 30 November 2026). It changes the rule of AGENTS.md that asked for
`mix precommit` before each commit.

## Context

Work lands on `main` with no pull request, and several sessions push on
the same day. CI answers a quarter of an hour after a push.

`main` failed the check of the format two times in two days, and each
time other pushes landed on top of the fault before anybody fixed it:

- 28 November 2026: a992329 (the icons) was not formatted, and c846aeb
  and a4d4263 came on top of it in the next 15 minutes.
- 29 November 2026: 359e733 (the block Now) was not formatted. A later
  push cancelled its own run, so the fault showed first on db81e44 and
  7cb9b3f, which came on top of it. `main` stayed red for five hours,
  with each test green, until 2bfa8f9 formatted the files.

Three things let that happen:

- AGENTS.md asked for `mix precommit` before each commit. It runs the
  whole test suite, about 20 minutes in a session in the cloud, so a
  session ran only the tests of its change, and the format step of
  `mix precommit` did not run either.
- The hooks of Git are installed by the devenv shell. A session in the
  cloud cannot start that shell, so it had no hook.
- Nothing asked a session to look at the result of CI on `main` before it
  pushed on top of it.

## Decision

- **`mix check.push`** runs what the first jobs of CI check, with no
  test: `format --check-formatted`, `deps.unlock --check-unused`,
  `compile --warnings-as-errors` in the environment `test` (so
  `test/support` too), and `ash.codegen --check`.
- **`scripts/check-before-push.sh`** runs `mix check.push`, the check of
  the messages of the commits that the push sends, the upgrade notes,
  the scan for secrets, and, for a push to `main`, the newest result of
  CI on `main` that is not cancelled. It fails when that result is a
  failure, unless `RESCORD_PUSH_ON_RED=1`. With no `gh` or no answer from
  GitHub, it says so and lets the push go.
- **The hook `pre-push` runs it.** `scripts/install-hooks.sh` installs the
  three hooks of Git, and the devenv shell runs it. A clone outside the
  shell runs it once.
- **AGENTS.md asks for the check before each push**, and says never to
  push on top of a red `main`, and to read the CI run of a push to its end.

## Consequences

- A fault of format, a warning, an unused dependency, a migration that a
  resource needs, a message of a commit, an upgrade note or a secret stops
  the push in about a minute, before it reaches `main`.
- A push to `main` stops while `main` is red. The session that broke it
  fixes it, and another one waits or says why its push can go. A failure
  that is a flaky test stops pushes too, until somebody looks.
- The tests stay out of the check. A session still runs the tests of its
  change, and CI runs them all.
- A session on an environment with no access to Hex cannot run `mix`, so
  the hook stops its push. Such a session should not push code that
  nothing checked.

## Later: the advisories have a job of their own (1 December 2026)

After the hook came, no push failed the format check. But on 1 December
2026 the job "Format, Credo and the dependencies" failed two times, at its
step `mix hex.audit`: Hex published ten advisories of `mdex` that night.
The notice of GitHub names the job, not the step, so it read as a fault
of the format. `mix hex.audit` is now the job "Advisories of the
dependencies", and the other job is "Format, Credo, the lock and the
migrations". The audit stays out of `mix check.push`: an advisory comes
from Hex, not from the push.
