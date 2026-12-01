# ADR 0145: A data- attribute holds a value

Status: accepted (the maintainer chose one valued attribute per pattern,
and said go to the plan, on 30 November 2026). It amends ADR 0004.

## Context

ADR 0004 made the stylesheet classless: it styles elements, ARIA states
and roles, and "a few `data-` attributes for variants". By the end of
November 2026 the markup of the pages held about 390 `data-` attributes,
and 167 of them had no value and nothing but the stylesheet read them:
`<ul data-photos>`, `<div data-prose>`, `<section data-log>`. Each of those is a class with
another spelling. It says nothing to a screen reader, it says nothing that
the element does not, and a template that forgets it loses its look with
no error.

An audit of 30 November 2026 sorted each attribute into four groups:
state or data that the page holds (keep), a meaning that ARIA or HTML
has already (use that), a bare marker (replace it with structure), and an
attribute that a script or a test reads (keep it while they need it).

## Decision

A rule of the stylesheet selects a part in this order:

1. **Its elements and its structure**: `article > header`,
   `dl:has(> div > dd + dd)`, `figure > figcaption`, `<data value>` for
   an amount, `<footer>` for the foot of a section.
2. **ARIA and the state of HTML**: a role (`div[role="region"]` around a
   table that scrolls, `div[role="group"]` for a quantity), a label
   (`section[aria-label="Conversation"]`, `nav[aria-label="Time range"]`),
   `aria-current`, `aria-invalid`, `aria-pressed`, `[open]`, `:disabled`.
3. **A `data-` attribute with a value**, only where no structure is safe
   and the value says something real: a state that changes
   (`data-state="alert"`, `data-push="denied"`), a variant
   (`data-variant="danger"`), the layout of a list that has several
   (`data-layout="cards"`, `"rows"` or `"chat"`), the kind of a chart and
   of its marks (`data-chart="line"`, `data-kind="given"`).

A `data-` attribute with no value is allowed only when a script reads it
(`data-composer`, `data-sent-unsure`) or a dependency writes it
(`data-phx-main` of LiveView). A test that needs to find a
part finds it by its role and its name (ADR 0107), not by a marker.

`mix rescord.data_attributes` finds a `data-` attribute with no value in
the markup of `lib/rescord_web` that a rule of `assets/css` selects and no
script of `assets/js` reads. It exits with the status 1 and names each one.
`mix check.push` runs it, so the hook pre-push does too (ADR 0144).

## Consequences

- A selector names what a part is, in the words of HTML. A change of the
  structure of a part changes its look, so the CSS and the markup of a
  component change in the same commit.
- A selector by structure can be longer, and a `:has()` holds no second
  `:has()`: the browser drops a rule that nests them. Keep the structure
  of a part shallow enough to say it in one `:has()`.
- A label that the stylesheet selects (`aria-label="Conversation"`) is
  also the words of a screen reader. A change of those words changes the
  rule too.
- The check sees one tag at a time. A bare attribute that a component
  passes in `@rest` from its caller is found in the caller.
