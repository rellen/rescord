# ADR 0147: Quokka rewrites the code at mix format

Status: accepted (the maintainer asked for a design on 28 November 2026,
chose Credo in CI as well (C2) on 28 November 2026, and asked for the
reformat on 6 December 2026). Issue 30 holds the design and the trial.

## Context

`mix format` gave the layout of the code and nothing more: Rescord had no
Credo and no Styler. The order of `alias` and `require`, the shape of a
short function, and forms such as `Date.compare(a, b) == :gt` varied from
file to file.

[Quokka](https://hex.pm/packages/quokka) 2.13 is a plugin of `mix format`,
a fork of Styler, that rewrites the code in groups ("styles") and takes
some of its choices from the configuration of Credo. It always needs
Credo. Its README warns that a rewrite can change what a program does.

A trial on `main` (issue 30, section 3) found three faults of 2.13.1:

- The group `configs` sorts the `config` calls of `config/*.exs` and moves
  the comments away from the lines that they explain (Quokka issue 198,
  fix not released).
- The group `blocks` inverts a negated `if` that has an `else`. Inside an
  Ash `expr/1` a comparison with `nil` gives `nil`, so the inversion picks
  the other branch. The check `NegatedConditionsWithElse` of Credo does
  not switch that rewrite off.
- A file can need a second `mix format` before the check passes (Quokka
  issue 209).

## Decision

- **Quokka is a plugin of `mix format`**, after `Spark.Formatter` and
  before `Phoenix.LiveView.HTMLFormatter`, with
  `quokka: [exclude: [:configs, :blocks]]`. The groups that run are
  `module_directives` (order and sort, no lifting of aliases),
  `defs`, `single_node`, `pipes`, `deprecations` and `tests`.
- **Credo runs in CI** (C2): plain `mix credo`, not `--strict`, after the
  check of the format, and `mix check.push` (ADR 0144) and
  `mix precommit` run it too. `platform/.credo.exs` is the file of
  `mix credo gen.config` with these changes:
  - `AliasUsage` is in `disabled:`: Quokka reads the `enabled:` list and
    would lift aliases.
  - `Nesting` and `CyclomaticComplexity` are in `disabled:`: Rescord has
    no rule on the depth or the branches of a function, and a rewrite of
    about 40 functions to please them is a refactor of its own. A later
    issue can turn them on.
  - `MaxLineLength` is 98, the width of `mix format`.
  - `MissedMetadataKeyInLoggerConfig` knows the fields of a line of the
    log, and the two keys that the handler of the faults reads and the
    format leaves out (`rescord_fault`, `rescord_faults`, ADR 0125).
- **The other findings of Credo are fixed by hand**: each `with` of one
  clause with an `else` is a `case`, a `with` ends with a `<-` clause, two
  `Enum.filter` in a row are one, a `cond` of one condition is an `if`,
  no match in the condition of an `if`, and no struct in a `@spec`.
- **One commit reformats each file**, with only the output of
  `mix format`, run until the check passes. `.git-blame-ignore-revs`
  names it, so that `git blame` and the blame view of GitHub skip it.

## Consequences

- `mix format` rewrites the code as well as the layout. When
  `mix format --check-formatted` fails after one `mix format`, run it
  again. `mix fmt` (an alias in `platform/mix.exs`) runs `mix format` twice
  and takes its arguments; `mix precommit` uses it. The check in CI and in
  `mix check.push` is `mix check.format`: `mix format --check-formatted`
  that also says to run `mix fmt` when it fails. A check never formats.
  Work that was open when the reformat landed rebases, takes its own side
  of a conflict, and runs `mix fmt`.
- Quokka, Credo and bunt are `:dev` and `:test` only, so a release holds
  none of them, and the hash of `fetchMixDeps` does not change.
- A finding of Credo fails CI. Fix it, or change `.credo.exs` with the
  reason in a comment.
- A later release of Quokka that respects `NegatedConditionsWithElse:
  false`, or that fixes issue 198, can bring `blocks` or `configs` back,
  with a trial on `main` first.
