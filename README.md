# Rescord

Rescord keeps the records of an animal rescue or an animal refuge: the
animals in its care, what happens to each of them, and the work of the
people who look after them. A rescue runs it on a server of its own, and
one server can hold several rescues. See [`docs/domain.md`](docs/domain.md)
for the words that it uses.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/sample-refuge-dark.png">
  <img src="docs/images/sample-refuge-light.png" alt="The first page of the sample refuge, Wattle Creek Animal Rescue: the menu of the organisation, and the tasks and the stock that need attention now." width="1280">
</picture>

The picture is the first page of the sample refuge, which
[`bin/seed`](docs/self-hosting.md#try-rescord-with-a-sample-refuge) plants
with made-up records.

## What it does

- **Residents and their history**: each animal, its species, markings,
  group and family, its arrival and departure, and what it was on any past
  day.
- **The journal and conditions**: notes, measures such as weight with a
  chart, photos and files, and the episodes of a condition from the
  diagnosis to its end.
- **Prescriptions and doses**: what was prescribed, each dose given, and a
  dose calculator.
- **Tasks and routines**: the work of each day, routines that plan it,
  plans of care such as the vaccines of a kitten, and who did it when.
- **A roster of the volunteers**: shifts on the days of a pattern, and
  who signs up for each.
- **Housing**: the places of a refuge, their capacity, and who lives where.
- **Stock**: supplies, what came in and what was used.
- **Expenses**: receipts, approval, and an optional tax in the amount.
- **Photos** of a resident, with their place and camera data taken out.
- **Reports** as PDF, on A4 or US Letter, and charts of the care.
- **An export** of the records as CSV.
- **Transfers** of residents between refuges, on one server or between
  servers.
- **Calendar feeds** of the tasks, the residents that are expected back and
  the expiry dates of the stock, for a calendar app.
- **Comments and notifications**, in the browser, with Web Push and with
  ntfy.
- **Privacy**: a notice for each organisation, the erasure of a former
  member on request, and the deletion of an organisation with all its
  data.
- **An optional assistant**, Ruby, that answers questions from the records
  with a model of a provider that the operator chooses, or a model on a
  machine of their own. It is off until the operator and the rescue turn
  it on.
- **Sanity checks** that look for records that do not add up, and checks
  of the server.
- **Backups** of the database and the files, and how to restore them.
- **Three ways to install**: Docker Compose, NixOS, or a tarball with
  systemd.

## What it does not do yet

- Adoption and foster care.
- Search across the records.
- Reminders by email.
- A language other than English.

**What nobody has checked.** The tests run in Chromium only, so nobody has
checked Rescord in Safari or Firefox, with a screen reader, or the emails in
the common mail programs. [`docs/known-faults.md`](docs/known-faults.md)
lists these and the known faults of each version.

## Who is responsible

The operator of a server and each rescue on it are responsible for the law
on data protection where they work, for the people in their records and for
what they keep. Rescord gives them tools for it, such as the privacy notice,
the export and the erasure, but it gives no legal advice. Rescord is at
version 0.x: a release can change a lot, and each one says how to upgrade
in [`CHANGELOG.md`](CHANGELOG.md).

## Development

The Phoenix and Ash application (`:rescord`) lives in [`platform/`](platform/).
The dev environment is defined with [devenv](https://devenv.sh) (2.x):
Elixir 1.20.5 on Erlang/OTP 29, PostgreSQL 18, and the Playwright driver with
Chromium for the browser tests, pinned by `devenv.lock`.

```bash
devenv up -d   # start PostgreSQL 18 in the background (127.0.0.1:5432, role postgres/postgres)
devenv shell   # enter the environment
devenv test    # check Elixir and PostgreSQL versions
```

Then, inside the shell:

```bash
cd platform
mix setup                 # deps, database (ash.setup), assets, and the sample refuge
iex -S mix phx.server     # http://localhost:4000
```

Sign in as `admin@example.org`: the email with the link is at
`http://localhost:4000/dev/mailbox`. `mix test --only pictures` makes the
picture above again from the sample refuge.

Conventions are in [`AGENTS.md`](AGENTS.md), the design in
[`docs/architecture.md`](docs/architecture.md), and each decision in
[`docs/adr/`](docs/adr/).

## Self-hosting

[`docs/self-hosting.md`](docs/self-hosting.md) says what the server needs,
how to install, each setting, what leaves the server, and how to back up
and upgrade. Others host Rescord, so a change to the database follows
[`docs/migrations.md`](docs/migrations.md), and each migration has an
upgrade note in [`CHANGELOG.md`](CHANGELOG.md).

## Security

Report a hole in private, through "Report a vulnerability" on the Security
tab of the repository, never in an issue. [`SECURITY.md`](SECURITY.md) says
what to send and what happens next.

## Licence

Rescord is under the MIT licence: see [`LICENSE`](LICENSE). The typeface
Atkinson Hyperlegible, in `platform/priv/static/fonts/`, keeps its own
licence, which is next to it.
