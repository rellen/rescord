# ADR 0139: Volunteer rosters and shifts

Status: accepted. The design is issue 47. The maintainer kept each
judgement call of the issue as written, and confirmed call 6: each role
sees who is on a shift (28 November 2026). It adds to ADR 0033, ADR 0040,
ADR 0065, ADR 0074 and ADR 0097.

## Context

A refuge runs on volunteers who come at set times: the morning feed, the
evening clean, a Saturday at the kennels. Rescord knew the tasks of a day,
but not who would be there to do them. A task for anybody (ADR 0097) is
for each member, so on a busy morning it was for nobody in particular, and
a gap in the roster showed only when nobody came. This is a sheet with
slots for a few to a few dozen volunteers, and no staffing system: no pay,
no hours worked, no availability, no swaps.

## Decision

1. **A domain of its own**, `Rescord.Rosters`, to the right of the tasks:
   it uses `Rescord.Accounts`, and `Rescord.Tasks.Pattern` and
   `Rescord.Tasks.RoutinePattern`, which `Rescord.Tasks` now exports. The
   tasks know nothing of the roster.
2. **A shift**, `Rescord.Rosters.Shift`: a name, a note, a location as
   words, the pattern of a routine (`pattern`, `every`, `weekdays`,
   `starts_on`, `ends_on`), a start and an end time, and how many people
   it needs (1 to 20). An end time before the start time is on the next
   day; an end time that is the start time is refused. It is not temporal,
   has a paper trail, and a removal archives it, as a routine (ADR 0033).
3. **An occurrence is calculated.** It is a day of `Pattern.dates/3`, with
   the instants of `Rosters.span/3`, and no row. Only a sign-up is a row.
4. **Two powers** (ADR 0040). `rosters`, "Keep the roster", adds, changes
   and removes a shift, and puts a member on or takes one off. `shifts`,
   "Sign up for shifts", signs the person up and says that they cannot
   come, with the scope `own`. Each role reads the shifts and the
   sign-ups, as it reads the members. A data migration gives `rosters` to
   the role Administrator and `shifts` to Administrator and Member.
5. **The page of the shifts**, `/o/:org/roster/shifts`, is shaped as the
   page of the routines, with a link to the punch card (ADR 0120). The
   page of the tasks and the first page link to the roster.

## Consequences

- `Rescord.RostersTest` holds the rules of a shift and its occurrences,
  and `RescordWeb.ShiftPagesTest` the page by role (ADR 0107).
- A shift is in the export of the data, as each resource of a domain.
- The sign-ups, the page of the roster, "My shift" in the filter Who of
  the tasks, the part `:roster` of the first page and the shifts of the
  calendar feed follow, each in a step of its own. The notification
  `:roster` and the reminders of a task for anybody to whoever is on wait
  for the reminders of the tasks (issue 46).
