# ADR 0150: A task that repeats, from "New task"

Status: accepted (the maintainer said to build it, 23 December 2026)

## Context

"New task" plans a task that happens once. A task that repeats is a routine
(ADR 0033), which a person started on the page of the routines only. A
person who wants a task each day looks in "New task" first, and found no
way to say "each day".

## Decision

- "New task" has a field **Repeats**, which starts at "Does not repeat". With
  a pattern, the form calls `Rescord.Tasks.start_routine/2`. "Day" is then
  the first day of the routine, and "Time" its first time.
- The form shows the fields of the pattern, three more times and the last
  day. The setting "Days ahead" stays on the page of the routines.
- Only a person who can start a routine sees the field (ADR 0039). The
  action refuses anybody else.
- The rules of a routine stay. No task is made for a time before now, and
  none past the days ahead. So the page says where the first task is,
  with `Rescord.Tasks.first_time_of/3`, and opens that day when the task
  exists. It does not add a task that happens once for a time that has
  passed.
- A form that merges its changes (ADR 0130) keeps a box that the browser no
  longer sends. So each group of boxes of the two forms has an empty hidden
  value.

## Consequences

- One form starts a task or a routine. The page of the routines keeps its
  own form, which a prescription uses, and where a routine is changed.
- The two forms share the fields of a pattern
  (`RescordWeb.RoutineComponents`) and the reading of them
  (`RescordWeb.RoutineFields`).
- A task that exists cannot be made to repeat.
