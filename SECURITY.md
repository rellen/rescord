# Security policy

Rescord keeps personal data: the people who work at a refuge, and the
people who bring and adopt animals. Thank you for helping to keep it safe.

## Versions with fixes

Only the newest release gets fixes (ADR 0060). An upgrade from each older
release of the same major version is supported, so the fix for an older
version is the upgrade. The footer of each page shows the version to a
person who is signed in, and `bin/rescord version` prints it on the server.

## How to report a hole

Report it in private, with **"Report a vulnerability"** on the
[Security tab](https://github.com/rellen/rescord/security) of the
repository. Never report a hole in a public issue, a pull request or a
discussion: everybody can read those, and a server that has not upgraded
is then open to attack.

Send:

- the version of Rescord;
- how it is installed: Docker Compose, NixOS, a tarball, or a checkout for
  development;
- the steps that show the hole, on the sample refuge or on records that
  you made up;
- what an attacker gets.

**Never send the data of a real refuge, a real person or a real animal**:
no name, email address, record, photo, log of a live server or copy of a
database. Make the records up.

## What happens next

One maintainer reads the reports, in their own time. There is no promise
of a time for a reply or for a fix.

When the report is a hole:

1. A draft security advisory on GitHub holds the talk about it, in
   private.
2. The fix is a commit `fix(security): ...` (ADR 0060), with an entry under
   "Security" in [`CHANGELOG.md`](CHANGELOG.md).
3. A release has the fix.
4. The advisory is published after the release, so that an operator can
   upgrade.

## Out of scope

- **A server that somebody else runs.** Rescord is open source, and a
  refuge or a host of its own runs each server. Write to the operator of
  that server: the privacy notice at `/privacy` of the server names them.
- **The providers that a root user adds**, such as the provider of the
  assistant or of the mail. Report a hole of a provider to that provider.
- A hole that needs a root user of the server, or a person who can change
  its settings or its files already.
