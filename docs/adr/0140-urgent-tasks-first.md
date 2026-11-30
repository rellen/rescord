# ADR 0140: An urgent task comes first

Status: accepted. Part 1 of issue 46 (priority). It amends ADR 0097,
whose tasks of a day were "in the order of their times", with "there is
no sort". The maintainer kept the judgement calls 1 and 2 of the issue
as written (28 November 2026).

## Context

Some tasks cannot wait. A wound check after surgery and a clean of the
shelves can be due at the same hour, and the page of a day showed them
only in the order of their times. The first page (ADR 0065) gave the
oldest tasks first, so a task that cannot wait could be the ninth row
and not show.

## Decision

1. **A priority of two values.** `Rescord.Tasks.Priority` is an
   `Ash.Type.Enum` of `:urgent` and `:normal`, on `Task` and on
   `Routine`, not null, normal at first (call 1). `plan`, `generate` and
   `revise` of a task accept it, and `start` and `revise` of a routine.
   A routine gives its priority to its tasks; a revision makes its tasks
   after now again, so they take the new one.
2. **Urgent first, then the time** (call 2). The calculation `rank` of a
   task is 0 for urgent and 1 for normal, and `Tasks.day/2`,
   `query_to_day/2`, `of_resident/3` (the block Now, ADR 0136) and
   `attention/2` sort on it before the time. A third value is one line
   in `Priority.rank/1` and one in the calculation. On the page of today,
   an overdue task of an earlier day still comes before the tasks of
   today of its priority, but an urgent task of today comes before an
   overdue normal one. The calendar feed keeps the order of the times.
3. **"Urgent" is a word and a shape.** `TaskComponents.urgent/1` draws
   `<.state kind="alert">Urgent</.state>` beside an urgent task on the
   page of a task, the first page, the block Now and the list of the
   routines, and nothing beside a normal one. The table of the tasks has
   a column Priority ("Urgent" or "Normal") whose field is `rank`:
   Cinder drops each sort of the query that names no column of the
   table, so without that column the order would be the time alone. The
   task sheet writes "Urgent:" in bold before the title. A calendar feed
   starts the summary of an urgent task that is due with "Urgent:" and
   sets `PRIORITY:1` (RFC 5545, 3.8.1.9); a done or skipped task keeps
   its own word.
4. **The forms have a tick box "Urgent"**, with a hint, on the form of a
   new task and of a routine. The page reads the box as `"true"` or not,
   and makes no atom from it. The collection of the tasks has a filter
   `priority`.
5. A tenant migration adds the column to `tasks` and `routines`, with
   the default `normal`: each row that is there is normal, as before.

## Consequences

- The order of the tasks page is no longer the order of the times. A
  person who looks for a time reads the column Due.
- The words are in `RescordWeb.TaskWords` (`priority/1`, `urgent?/1`,
  `priority_options/0`), and a test holds them to the type.
- `Rescord.Tasks.PriorityTest` holds the order and the routine.
