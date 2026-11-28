# ADR 0125: Faults, one way to report them, and reporters to choose

Status: accepted. The maintainer chose on 28 November 2026, after a
review of the log and a comparison of error trackers: a fault store of
Rescord's own, and a sender in the Sentry envelope format, behind a
behaviour of reporters that an installation turns on and off. Issue 42
holds the design. F0 to F3 are built.

## Context

ADR 0077 made the lines that Rescord writes safe: no `inspect`, the safe
reason of `Rescord.Log.reason/1`, ids and never names. A review on 28
November 2026 found three gaps.

1. About 15 failure paths wrote no line. A secret of the notifications
   that did not open, a notification that gave up, a store that failed
   behind a page of a photo, a file that did not reach the store, a fault
   of libvips, a calendar feed that the database did not read, and the
   usage counts, whose failed send was a line at `info` that did not say
   it failed.
2. A few lines had a level against L6 of ADR 0077.
3. Each place called `Logger` with a sentence of its own. No line carried
   the kind of the error or where it was, so nothing could group faults,
   count them, or tell an operator that a new one appeared.

The trackers that were compared, with their versions of that day:

| Option | Why not |
| --- | --- |
| `error_tracker` 0.9.0 | It stores raw request params, headers, the client address, the params of a LiveView event, the args of a job and the raw message of an exception. Its filter changes the context only, and it never deletes a fault that is not resolved. |
| `sentry` 14.1.0 | It sends request bodies, addresses, params, job args and the arguments of each frame; its scrubbing is a list of the names of secrets. It sends metrics always, and reads its settings at the start. |
| AppSignal | It builds a NIF and downloads its agent at compile time, which a Nix build refuses. |
| Honeybadger | Hosted only. |

No hosted tracker offers a region outside the US and the EU, so a rescue
that keeps the data of its people in its own country cannot send them
there.

## Decision

**F0. Each failure writes a line, at its level.** The paths of the
review write a warning, or an error when work is lost or the operator
must act. A file of a transfer that the store of the sender lost is an
error, and so is the last failed try of a copy. A reply of Ruby that does
not start because its member lost the power is not a fault: it is a line
at `info`.

**F1. One call.** `Rescord.Log.failure(level, words, error, opts)` is the
one way to write a warning or an error. It writes `words: reason`, with
the safe reason, and the stack trace with no arguments when it gets one.
It puts a `Rescord.Log.Fault` in the metadata `rescord_fault`, which the
text of the log does not show. A fault holds the level, the words, the
kind of the error (the module of an exception, an atom, the tag of a
tuple), the safe reason, the frames as module, function, arity, file and
line, and the place in the code. Its fingerprint is the place and the
kind, never the words, which may hold an id or a count.

`Rescord.LogRulesTest` refuses a `Logger.warning`, `Logger.error` or
`Logger.log` in `lib/` outside `Rescord.Log`, and a `raise` whose message
inspects a value, but for an `ArgumentError` or a `CompileError`, which
name an argument of the code. The status of an HTTP answer is a reason
that `Rescord.Log.reason/1` shows whole, as `{:status, 503}`.

**F2. One handler.** A `:logger` handler takes each line with a fault,
and builds the same fault from the `crash_reason` of a crash report. It
adds the ids of the organisation and the request, and the route template
of the request or the page, never its path or its query string: a link
can carry a token.

**F3. Reporters.** A behaviour, a list of the reporters that the code
knows, and settings of a root page that turn each one on. Each reporter
gets the same fault and nothing else. Two ship: the fault store, on by
default, with a page at `/root/faults` and an alert to the root users;
and the sender in the Sentry envelope format, off by default, whose DSN
is encrypted with AshCloak.

## Consequences

- A line of a warning or an error reads `words: reason`. Some lines have
  new words: a job that returns an error writes the shape of its reason,
  not `Oban.PerformError`, and Ruby writes `Ruby: a reply failed: :reason`.
- A new warning or error in the code takes the one call, or a test fails.
- `require Rescord.Log` is needed in a module that calls `failure/4`,
  which is a macro, so that it knows its place in the code.
- No new dependency, and nothing in the environment.
- `Rescord.Faults.Handler` is a handler of `:logger` at `warning`, added
  at the start. It reads only `rescord_fault`, `crash_reason`,
  `organisation`, `request_id` and `route` of the metadata, and drops a
  route that is no template. `RescordWeb.LogRoute` sets `route` from the
  events of the router and of the pages, and clears it at the start of
  each request, as a process of Bandit serves the requests of a
  connection in turn. The text of the log shows `route` too.
- `Rescord.Faults.Collector` drops a fault when 1,000 wait, and gives a
  fingerprint 10 reports a minute: the rest is counted, and goes in the
  next report as its `count`. Each reporter runs in a task under
  `Rescord.Faults.Tasks` (50 at most), with the metadata `rescord_faults:
  :internal`, so that a reporter that fails makes no fault of its own.
- The store keeps one row for each fingerprint with its last 5 samples,
  and a job deletes a fault that did not come for the days of the
  settings (30 at the start) each night. A new fault, or a resolved one
  that comes back, alerts the root users who watch the server through
  `Rescord.Health.alert_watchers/1`, at most once an hour for each person
  and channel. A muted fault counts, and alerts nobody.
- The sender writes the envelope by hand: `exception` with the kind, the
  words and the reason, and the frames with no argument; `transaction`
  and the tag `route` with the template; the tags `site`, `source`,
  `organisation` and `request_id`; and the level, the fingerprint and the
  release. No `request`, `user`, `server_name`, `contexts` or `extra`.
  `Rescord.Faults.Reporters.SentryTest` holds it from a request with a
  token in its query to the body that leaves.
- A test starts a collector of its own: `config :rescord,
  Rescord.Faults.Collector, start?: false` in `config/test.exs`. It is
  no setting of a server.
