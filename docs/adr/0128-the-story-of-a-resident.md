# ADR 0128: The story of a resident

Status: accepted. The tenth and last chart that is built of issue 36 (its
chart 10), which the maintainer chose to build with the other nine on
28 November 2026 (ADR 0116).

## Context

A member asks what has happened to one resident: where it lived, what it
had, what it took, and how its weight went, on one time line. The facts are
in several domains. Where a resident lived is the hard part: a placement
is temporal, a resident lives with each of its groups that has a placement
when it has none of its own, and a temporal read is one instant, never a
range (the usage rules of Ash). No function gave the places of a resident
over a time.

## Decision

1. **`Rescord.Locations.homes_between/4`** gives each time of a resident
   in a location between two instants. It finds the instants at which the
   answer could change, from the versions of the placements of the
   resident and of its groups and from the versions of its memberships,
   and reads `home/2` as of each one, as the actor; then it joins the runs
   in one location. The reads are few: one for each change. It reads the
   versions as `changes/2` does: the resident decides (ADR 0063).
2. **`Rescord.Journal.courses/3`** takes `:resident` in its options, for
   the courses of one resident.
3. **`RescordWeb.StoryLive`** at `/o/:organisation/residents/:id/story`,
   linked from the page of the resident as "Open the story", has lanes on
   one scale of days from the arrival to today, or to the departure: a
   time line of the locations (a row for each, a bar for each time), of
   the conditions (a bar from the diagnosis to the day it was resolved),
   of the courses of medication (with the ticks and rings of ADR 0122),
   and of the journal (a dot for each entry, the new mark `entry` of
   `timeline/1`). Each row has a link and its note in words. Each
   measurement kind with two points or more in that time is a line chart
   of the same days below, with its values in a table. Each member who can
   read the resident can open it.

## Consequences

- The line charts are below the lanes and not in them: the plot of a line
  chart has its numbers on the left, so its days do not line up with the
  bars to the pixel. They have the same first and last day.
- A resident with no arrival starts at its first journal entry.
- The place filter of chart 3 and the order by place of chart 4 are built
  (issue 36, ADR 0119 and ADR 0121). They need the place on one day, not
  over a range, so they use `homes_on/3` and not `homes_between/4`.
