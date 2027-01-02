# ADR 0154: An action that destroys data says so, and asks for more

Status: accepted (the maintainer, 2 January 2027: fix all eight findings of
the assessment of the destructive actions).

## Context

Each action that removes, ends or revokes a thing is behind a step
(`<.confirm>`, issue 35). Most of them archive a row, and its history stays.
A few destroy data: nobody brings it back. Both kinds had the same look. An
assessment of 2 January 2027 found these faults too:

- The months of the settings of privacy pseudonymise each former member who
  left longer ago, in the daily job. The field was saved with a plain "Save",
  with no word of who goes. It also reached a former administrator, whom only
  a root user erases from a request (ADR 0105).
- The page of a root user erased the account of a typed address, and never
  showed whose account that was.
- A group that closed kept its placement. Its residents lost their home in
  the housing, and no page said so.
- The withdrawal of a departure said "as if it never left", while the
  placement, the routines and the tasks do not come back (ADR 0067).

## Decision

- **`<.confirm final>` is the step of an action that destroys data.** It has
  the border of an alert, the warning icon, and the line "This cannot be
  undone." It is for the erasures, the conversations with Ruby, the faults,
  the counts of the use, the key of a provider, and the keys of Web Push. An
  action that archives does not have it: its words say what stays, and that
  no page brings the thing back.
- **There is no section "Danger zone".** An action stands with the thing that
  it acts on, and one look for both kinds is what the assessment found wrong.
- **Two actions ask for the email address of the person**, typed: the erasure
  of the data of a member, and the erasure of an account. The server compares
  it. Nothing else asks for a typed word, because a person who types one each
  day stops reading it.
- **A root user finds an account first.** The page shows each organisation
  where the person is a member or was one, with their role, and only then has
  the form that erases.
- **A setting that deletes says how many, and asks.** When the months or the
  years of privacy, or the days of a conversation with Ruby, take more at the
  next run of the job than the settings now, nothing is saved: the page opens
  a step that says who or how many, and its button saves. The button sends a
  mark of what the page showed. When more goes by then, the page asks again.
- **Only a root user lets the months reach a former member who could change
  the members or work on privacy.** Another person cannot set the months, or
  make them fewer, while there is such a former member. They can make the
  months more, or none. The rule is in the action, and not in the job: the
  privacy notice promises the months to each person, so the job skips nobody.
  Somebody who leaves later leaves under months that were there before.
- **Closing a group emits `:group_closed`**, and `Rescord.Locations.Placement`
  ends the placement of the group, as of the instant of the closing. The page
  says first whose home ends. It does not refuse, as a location with residents
  in it does: a group that is no more cannot be moved.
- The tasks and the routines of a closed group stay. The residents are still
  in care, so a task that somebody must do does not go by itself.

## Consequences

- An administrator asks a root user when the months would reach a former
  administrator.
- A placement of a group that closed before this version stays in the
  database, and no page shows it. No migration ends it: the history says
  when the group closed.
- A new action that destroys data takes `final`, and a new setting by which a
  job deletes takes a step with a count.
