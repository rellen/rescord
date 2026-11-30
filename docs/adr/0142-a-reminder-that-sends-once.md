# ADR 0142: A reminder that sends once

Amended by ADR 0139: a task for anybody with a lead reminds each member on
a shift of the roster at its time, and nobody when nobody is on.

Status: accepted. Part 3 of issue 46 (a notification of a task, then the
reminder: parts 7 to 10 of the design). It amends ADR 0032 (a task
gets a reminder) and ADR 0106 (a notification can be about a task). The
maintainer kept the judgement calls 7, 8 and 10 of the issue as written,
and call 9 as written: a task for anybody reminds nobody until rosters
exist (28 November 2026).

## Context

A member who planned a wound check at 14:00 had to look at the page to
know that it was near. The notifications of ADR 0106 went out for
comments only.

## Decision

1. **The lead is on the task** (call 8). `Task`, `Routine` and
   `PlanStep` have `remind_before`, in minutes: none, 0, 15, 60 or
   1,440, none at first (`Rescord.Tasks.Lead`). A routine and a plan
   give theirs to their tasks. `Task.reminded_at` is set by the job
   alone; `revise` empties it when the time or the lead changes, and
   `reopen` empties it. So a task reminds once, and again only after its
   time moved.
2. **To whom.** Each member that the task names, who is a member now and
   can read the task as themselves. A task for anybody reminds nobody
   (call 9): issue 47 gives it to whoever is on.
3. **The job** (call 7). `Rescord.Notifications.Workers.Remind` runs each
   5 minutes and visits each organisation (call 12). `Tasks.to_remind/2`
   reads with no policy each due task with a lead and no reminder sent,
   for a member or more, whose time less the lead has come and whose time
   is at most 15 minutes ago (call 10), with a partial index. For each,
   in one transaction, `Task.mark_reminded` (a filter on an empty
   `reminded_at`, no grant in any role) and a notification `:due` for
   each person, which `deliver` sends. Two runs at once send once: the
   second mark is refused as stale, and makes no notification. Not an
   AshWorkflow: the task keeps its state machine.
4. **A notification of a task.** `Notification` has `task_id`, a key that
   deletes with its task, and `comment_id` may be empty. A check of the
   database holds the subject to the kind: a comment for `:told` and
   `:comment`, a task for `:due`, neither for `:digest` (part 4). The
   kind has its sentence in `Message.sentence/1` ("A task of yours is
   due soon."), its row of the preferences, and its words in
   `RescordWeb.CommentWords`. A push names no task, as ADR 0106 says.
5. **Pages.** "Remind" on the forms of a new task, a routine and a step
   of a plan. The page of a task says its reminder. The page of
   notifications shows a reminder with the title of the task, read as the
   person, and drops one whose task the person cannot read, such as a
   cancelled one. Opening the task marks its reminder as read.

## Consequences

- No reminder by mail, no second reminder, no snooze, and no "Done" from
  the push (issue 46, "Not in this issue").
- A server that was down for more than 15 minutes past the time of a task
  sends no reminder for it.
- Step 5 of issue 47 sends the reminder of a task for anybody to the
  members on shift.
