# ADR 0127: Bulk entry, the weights of a group and the chosen tasks

Amended by ADR 0137: the two buttons of the chosen tasks are "Mark done"
and "Take" in a bar of the chosen rows at the foot of the list, and
Cinder's toolbar is not drawn.

Status: accepted. Issue 39 is the design; the maintainer chose to build it
as designed (28 November 2026). It follows the keyboard assessment of
ADR 0111, which counted 96 keys and 16 page changes to weigh the 4
residents of a group, and 20 keys to mark 3 tasks done.

## Decision

### One form to weigh a group

The page of the measurements of a group (ADR 0080) has a form "Record for
the group", for a person who can write to the journal:

- The kind is the one that the page shows, else Weight. The unit is the
  one of `?unit=`, else the standard unit of the kind (ADR 0094), else the
  unit of the newest measurement of the kind in the group. The time is
  empty for now. All three are the same for each row.
- There is a row for each member of the group that is **in care**
  (ADR 0025, `Rescord.Residents.in_care/2`), in the order of the group. A
  member that is expected, away or has left has no row, and the page
  ignores a value that the browser sends for one.
- Each row has a value (`type="decimal"`, ADR 0111) named by the kind and
  the unit ("Weight, in g"), the newest value of the resident as its hint,
  and a note. A row with no value records nothing.
- When a person opens the form, the focus goes to the first value
  (`data-start`, which `forms.ts` prefers), not to the kind: the kind and
  the unit are right most of the time. Tab twice goes to the next value,
  and Enter saves. A browser test counts the keys for two residents.
- `Rescord.Journal.record_measurements/3` writes each row with
  `write_entry/2`, the action of the page of a resident, so the policies,
  the paper trail and the checks are those of one measurement. The rows
  are written in one transaction with one correlation id (ADR 0101). A
  refused row writes nothing: its problem is at the fields of its row
  (ADR 0111, group C) and the row takes the focus.
- After a save the page opens again with `?again=1`, the form open, the
  same kind and unit, and the focus on the first value. The status says
  "Recorded 4 measurements."

### Mark chosen tasks done

The tasks of a day use the selection of Cinder 0.18.1 (`selectable` and
the slot `:bulk_action`):

- A checkbox at the start of each due row, for a person who can complete
  or take a task. A row that is done or skipped has a disabled one.
  `cinder_tables.ts` names each checkbox "Choose" and the title of the
  task, and the one in the header "Choose all on this page": Cinder draws
  them with no name.
- The rows have no press of their own (`click` gives nothing): with
  selection on, Cinder would make a press anywhere in a row, such as on
  the link of its title, choose it.
- Two buttons: "Mark the chosen done (n)" and "Take the chosen (n)". Skip
  stays on each row, because it needs a reason.
- `Rescord.Tasks.complete_chosen/2` and `take_chosen/2` read the chosen
  tasks through the query of the day, so a forged id outside the day
  does nothing, and run the action of each task in one transaction with
  one correlation id. A task that is no longer due (another member
  finished it a moment before) is left as it is.
- After the press the status says "Marked 3 tasks done." and the focus
  goes to the heading of the list (`push_event(socket, "focus", ...)`,
  `focus.ts`), because the button is disabled once nothing is chosen.

## What differs from issue 39

- The design named a generic action `Journal.record_measurements/2`. It
  is a function of the domain, as `write_entry_with_files/3` is: each row
  runs an action that the policy sweep (ADR 0063) already holds, so there
  is no new action and no new policy.
- "Present members" are the members in care: a resident at the vet
  (away) is not on the scale.
- Each value is named by its kind and unit, and the form starts at the
  first value. The design did not say where the focus goes.
- A refused write of the database itself (not a check of Ash) rolls the
  transaction back with no resident named: its problem is at the top of
  the form.

## Consequences

- Weighing 4 residents with values of three digits takes 20 keys (the
  Enter on the summary, the values, two Tabs between rows, and Enter) and
  no page change.
- Bulk entry of other journal entries, a grid with arrow keys, and bulk
  actions on the attention page are not built (issue 39, "Not in this
  design").
