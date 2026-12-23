# ADR 0151: The mark of the site stays in the organisation

Status: accepted (the maintainer asked on 23 December 2026).

## Context

The mark "Rescord" in the site bar led to `/`, the list of the
organisations of the person. A root user who works in one organisation
pressed it and lost that organisation. `/` was also the only way in the
pages for a member of several organisations to get to another one.

## Decision

- On a page of an organisation the mark leads to the first page of that
  organisation. On a page with no organisation it leads to `/`.
- A member who is not a root user has the link "Your organisations", to
  `/`, at the end of the group Organisation of the site menu (ADR 0148).
  A root user has the link "Root".

## Consequences

- A member of one organisation sees a link that lists only that one. To
  know who has several takes a query of each organisation at each page,
  so the link does not ask.
