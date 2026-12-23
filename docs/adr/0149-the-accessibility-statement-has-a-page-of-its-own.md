# ADR 0149: The accessibility statement has a page of its own

Status: accepted (the maintainer, 23 December 2026). It changes where
ADR 0090 put the statement.

## Context

The colophon held what Rescord is, what it is built with, how the pages
are made, the accessibility statement and the table of the keyboard
shortcuts: about five screens of a phone. A reader who wanted to know
what does not work had to read past all of it. A check of each claim
against the code also found claims that were wrong.

## Decision

- The statement is a page of its own, `/accessibility`. It starts with
  what does not work yet, then says what Rescord does, and holds the
  keyboard shortcuts in a closed `<details>`.
- `/colophon` says what Rescord is, what it is built with and what leaves
  the server, in short.
- The footer of each page links to both.

## Consequences

- A change to what a page can or cannot do for a person with a disability
  changes `controllers/page_html/accessibility.html.heex`.
- A link to `/colophon#accessibility` of an earlier build of `main` goes to
  the top of the colophon, which has the link to the statement in its
  footer. No release had the colophon.
