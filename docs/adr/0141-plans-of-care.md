# ADR 0141: Plans of care

Status: accepted. Part 2 of issue 46 (plans, parts 3 to 6 of the
design). It amends ADR 0033: a routine is no longer the only thing that
makes tasks for a member. The maintainer kept the judgement calls 3 to 6
of the issue as written (28 November 2026).

## Context

Much care is a course with a known shape: the vaccines of a kitten at 8,
12 and 16 weeks, the checks on day 1, 3 and 10 after a surgery, a call a
week and a month after an adoption. A member planned each task by hand,
and a routine does not fit, because a routine repeats up to a horizon.

## Decision

1. **A plan.** `Rescord.Tasks.Plan` has a name, a note and up to 40
   steps. A step (`Rescord.Tasks.PlanStep`, embedded) is a task that
   comes a number of days after day 0 (0 to 400), at a time of the
   organisation, on 1 to 30 days in a row, with a kind and a priority
   (ADR 0140). A plan makes 200 tasks at most for one resident
   (`Rescord.Tasks.Validations.TasksOfPlan`). Not temporal, with its
   history in its paper trail, as a routine. A removal archives it.
2. **A run.** `Rescord.Tasks.PlanRun` records that a member applied a
   plan to one resident from a day 0. `apply` reads the plan and the
   resident as the member, copies the name and the steps of the plan, and
   makes each task at once in the same transaction (call 3), each one
   naming the resident and the members that the form ticked, or anybody.
   A later change of the plan changes no run. A task names its run with
   `plan_run_id`, a key of the database. A run is never archived: it has
   no removal.
3. **Several residents.** `Rescord.Tasks.apply_plan/5` makes one run for
   each resident in one transaction, so a litter gets one run each and a
   refusal for one makes none (call 4). Each step counts from day 0, not
   from the step before (call 5).
4. **A stop.** `stop` sets `stopped_at` once (a filter on an empty
   `stopped_at`) and cancels each task of the run that is due after now.
   A task that is done, skipped or overdue stays. A departure or a removal
   of the resident skips its due tasks as for each task that names only
   it (ADR 0067); the run stays as history.
5. **Who can** (call 6). The power `routines` keeps the plans: `add`,
   `revise` and `remove`. The power `tasks` applies and stops a run,
   because a run is tasks. No new power. Each role reads the plans and
   the runs. The tasks of a run come through a new action `from_plan` of
   a task, which no role has a grant for, as `generate` of a routine: the
   design named `plan` with a new argument, but then a member could write
   `plan_run_id` on a task of their own.
6. **Pages.** The plans are at `/o/<short name>/plans`, linked from the
   page of the tasks beside the routines. The form has a row of fields
   for each step, with the number of the step in each label, so that a
   person who speaks to the device names one field; "Add a step" gives one
   more row. The page of a resident has a section "Plans of care" with
   each run, where it stands (running, finished after its last day, or
   stopped), a stop behind a confirm step, and the form "Apply a plan".

## Consequences

- A plan is not an AshWorkflow: no step waits for the one before. A step
  such as "the booster 3 weeks after the first dose was given" would be
  the first reason for one, and is not in this issue.
- A plan for a group or a location is not in this issue.
- Issue 22 makes its follow-ups a plan "After an adoption", applied after
  the departure.
- The reminder of part 3 of issue 46 adds `remind_before` to a step.
