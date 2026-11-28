# Faults and their reporters

This guide is for a person, or an agent, who adds a place that the faults
of Rescord go to, such as a webhook, the logs of OpenTelemetry, or
another error tracker. ADR 0125 holds the decision, and issue 42 the
design. An operator reads "The faults" in `docs/self-hosting.md`.

## The road of a fault

1. The code reports a failure with `Rescord.Log.failure/4`, the one way to
   write a warning or an error (`Rescord.LogRulesTest` holds it). The line
   carries a `Rescord.Log.Fault` in the metadata `rescord_fault`. A process
   that crashes writes a crash report with `crash_reason`.
2. `Rescord.Faults.Handler`, a handler of `:logger`, takes either one, and
   adds the ids of the organisation and of the request, and the route
   template (`RescordWeb.LogRoute`).
3. `Rescord.Faults.Collector` gives the fault to each reporter that a root
   user turned on at `/root/faults`, each in a task of its own.

A reporter sees the `Rescord.Log.Fault` and the settings
(`Rescord.Faults.Settings`), and nothing else: not the line, not the
metadata, not the process, not the request.

## What a fault holds

| Field | What it is |
| --- | --- |
| `level` | `:warning` or `:error` |
| `fingerprint` | A hash of the place and the kind: the same fault has the same one |
| `site` | The place in the code, such as `Rescord.Tasks.generate/2` |
| `kind` | The module of the exception, the atom, or the tag of a tuple, such as `":status"` |
| `reason` | The safe reason of `Rescord.Log.reason/1`, such as `{:status, 503}` |
| `words` | The words of the line, which hold an id or a count and never a name |
| `frames` | Module, `function/arity`, file and line: no argument of a call |
| `route` | The route template, such as `/o/:organisation/residents/:id`, or `nil` |
| `organisation`, `request_id` | Ids, as the log writes them |
| `source` | `:code` for a failure that the code reported, `:crash` for a crash |
| `count` | How many times it came since its last report: more than 1 when the collector held some back |
| `at` | When |

A fault holds no message of an error, no value of a variable, and no
path or query string of a request. A reporter that sends a fault off the
server sends these fields and adds nothing: no header, no address, no
user, no name of the server.

## Add a reporter

1. **A module of the behaviour** `Rescord.Faults.Reporter`, in
   `platform/lib/rescord/faults/reporters/`:

   ```elixir
   defmodule Rescord.Faults.Reporters.Webhook do
     @behaviour Rescord.Faults.Reporter

     @impl true
     def key, do: :webhook

     @impl true
     def name, do: "Webhook"

     @impl true
     def description, do: "Sends each fault as JSON to the address that you give."

     @impl true
     def ready?(settings), do: is_binary(settings.webhook_hint)

     @impl true
     def report(fault, settings) do
       # Send `fault`, with a timeout of a few seconds. Return :ok or {:error, reason}.
     end
   end
   ```

   `report/2` runs in a task of the collector. A raise or an error there
   writes no line and stops no other reporter, so a reporter that needs
   to say how its sends went writes it on the settings, as
   `Rescord.Faults.Reporters.Sentry` does with `note_send`. Give each
   request a timeout of seconds, follow no redirect, and try one time.
2. **A line in the list** of `Rescord.Faults.Reporters`: its module in
   `@all`, and its key in `keys/0`.
3. **Its fields in the settings**, `Rescord.Faults.Settings`. A secret,
   such as a key or an address with a key in it, is an attribute that
   AshCloak encrypts, with an action of its own, a hint in the clear for
   the page, and a line in `ignore_attributes` of the paper trail. Only
   the reporter decrypts it, with the context `rescord_vault: :open`.
   Never an environment variable or the application config (ADR 0068).
   Then `mix ash.codegen`, and a line in the upgrade notes of
   `CHANGELOG.md` (`docs/migrations.md`).
4. **Its form** on `/root/faults`, in `RescordWeb.FaultComponents`. The
   page shows a box for each reporter of the list already.
5. **A test** in `platform/test/rescord/faults/`, with a stub of
   `Req.Test` (`config/test.exs`), that holds what it sends and that the
   body holds no path, no query string and no person. The test of the
   sender in the format of Sentry, "sends the route template, and never
   the path, the query string or a person", is the one to copy.
6. **A row in "What leaves the server"** in `docs/self-hosting.md`, for a
   reporter that sends off the server, and an entry under Added in
   `CHANGELOG.md`.
