# ADR 0152: A page from before an upgrade loads again

Status: accepted (the maintainer saw the site menu out of place on 31
December 2026, on a tab that had been open since before an upgrade).

## Context

The stylesheet and the scripts have a digest in their names, and a tab
keeps the ones that it loaded. After an upgrade LiveView joins the new
server and draws its markup in that tab. The new markup of the site menu
(ADR 0148) with the old stylesheet put its parts in the wrong places.

## Decision

- `RescordWeb.Outdated`, a hook of the live sessions, asks
  `static_changed?/1` at each join, and sends `rescord:outdated`.
- `assets/js/outdated.ts` then loads the page again. It does not while a
  person could lose something: a form with words that they did not send
  (ADR 0130), or a page where they wrote or chose in a field. The next move
  to another page asks again.
- It loads at most once in 5 minutes, so that two versions of a server
  that run side by side make no loop.

## Consequences

- A tab helps only when its scripts have this module: one from before it
  still needs a load by hand, one time.
- A new live session of Rescord takes `RescordWeb.Outdated`.
