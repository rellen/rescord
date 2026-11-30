# ADR 0139: Volunteer rosters and shifts

Status: accepted. The design is issue 47. The maintainer kept each
judgement call of the issue as written, and confirmed call 6: each role
sees who is on a shift (28 November 2026). It adds to ADR 0033, ADR 0040,
ADR 0065, ADR 0074, ADR 0097 and ADR 0142.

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
5. **A sign-up**, `Rescord.Rosters.Signup`: a shift, a day and a user, one
   for each person, shift and day (a unique index on the rows that are
   not archived). `sign_up` sets the actor as the user, and `put_on`
   takes a member, who must be a member now. A day must be one of the
   shift, start after now, and be 26 weeks ahead at most. A person signs
   up for one day, or for the same day of 4, 8 or 12 weeks
   (`Rosters.sign_up/4`), which writes a row for each of those days that
   the shift has, in one transaction. More people than needed may sign
   up: the page says "3 of 2". "Can't come" (`leave`) and `take_off`
   archive the row, only before the occurrence starts.
6. **A change of a shift.** `revise` takes each person off a day after now
   that the shift no longer has, and `remove` off each day after now. The
   days that started keep their sign-ups: they say who came.
7. **A member who leaves.** `Signup` listens to `:member_removed`
   (ADR 0105) and archives the sign-ups whose occurrence starts after now.
   The past ones stay, and show the person as a former member through
   `Accounts.labels/1`.
8. **The pages.** `/o/:org/roster` shows one week, day after day, in the
   address as `?week=2026-11-30` (ADR 0084): each day a section, and each
   occurrence a card with its time, "2 of 3", the people by email, and
   "Sign up" or "Can't come". A person who keeps the roster also has
   "Put someone on", and "Remove" behind a step. `/o/:org/roster/shifts`
   is shaped as the page of the routines, with a link to the punch card
   (ADR 0120). The page of the tasks and the first page link to the
   roster. Both pages hear a change of the roster and of the members
   (ADR 0096).
9. **Who is on.** `Rosters.on_duty/2` gives the users on a shift at an
   instant: each current member with a sign-up whose occurrence covers
   it, from its start up to its end. `Rosters.windows/3` gives the times
   of the shifts of one person on a day, a shift of the night before too,
   and `Rosters.current/3` the shift of a person that covers now or
   starts within the hour.
10. **"My shift"** is a choice of the filter Who of the page of the tasks,
    `?who=shift`. It has the tasks given to the person and the tasks for
    anybody that are due within one of the shifts of the person on the
    day of the page. The page asks the roster for the times and gives
    them to `Tasks.for_person/2` as `{:mine_or_anybody_within, user,
    windows}`, so the domain of the tasks knows nothing of the roster.
11. **The first page.** A person on a shift now, or whose shift starts
    within the hour, reads "You are on Morning feed, 7:00 am to 9:00 am"
    at the top, a link to "My shift". The part `:roster` of what needs
    attention (ADR 0065), "Shifts with too few people", lists each
    occurrence of the next 7 days that has not started and has fewer
    sign-ups than it needs: the ones with nobody first, then the others,
    each the soonest first. Each row links to its card on the roster. A
    role that cannot sign up for a shift does not see the part, since it
    can do nothing about one.

12. **The calendar feed** (ADR 0074). A feed has the part `shifts`:
    `:mine`, the shifts that the member signed up for, `:all`, each
    occurrence of each shift, or `:none`, which is the default, so a feed
    that is there holds what it held. `Rosters.calendar/2` gives an entry
    of the kind `:shift` with its start, its end and the number of people
    on, from the first day of the feed up to 26 weeks after today, as far
    ahead as a person signs up. The limit of a feed holds. `ICalendar`
    writes `DTEND` for an event with an end of its own. An event says
    "Shift: Morning feed", "1 of 2 on" and where, and never names a
    member; the note of the shift is there only with `with_notes`.

13. **Whoever is on gets the reminder** (ADR 0142). `Tasks.to_remind/2`
    gives a task for anybody with a lead too, and
    `Notifications.remind/2` sends its reminder `:due` to each member on
    a shift at the time of the task (`Rosters.on_duty/2`, with no
    policy), each read as that person. With nobody on it goes to nobody,
    and the task is marked all the same: that shift is on the first page
    already. A task that names members reminds them, as before.
14. **A shift that changed tells its people.** `DropSignups` emits
    `:shift_changed` (`Rescord.Rosters.Signals`) with the shift and the
    people: each person whom a change or a removal takes off a day after
    now, and, when the start or the end time moves, each person on a day
    after now. `Rescord.Notifications` listens in a job after the commit
    and makes one notification `:roster`, "A shift that you signed up for
    changed.", for each who is a member then, with the shift as its
    subject (`Notification.shift_id`, held to the kind by the check of
    the database). One person gets one, however many days it took. The
    page of notifications links it to the roster, which marks it as
    read; a shift that was removed shows as "A shift that was removed".
    A person chooses its channels in "What goes where".
15. **Boundary.** The roster makes no notification itself:
    `Rescord.Notifications` uses `Rescord.Rosters` for the people on
    shift, so the roster emits a signal and the notifications listen, as
    they do for the comments. `Rescord.Rosters` uses only `Rescord`,
    `Rescord.Accounts` and `Rescord.Tasks`, and exports its signals.

## Consequences

- `Rescord.RostersTest` holds the rules of a shift, its occurrences and
  its sign-ups, and `RescordWeb.ShiftPagesTest` and
  `RescordWeb.RosterPagesTest` the pages by role (ADR 0107).
- A shift and a sign-up are in the export of the data, as each resource
  of a domain.
- `RescordWeb.TaskPagesTest` holds "My shift", and
  `RescordWeb.RosterPagesTest` the line and the part of the first page.
- `Rescord.CalendarsTest` and `RescordWeb.CalendarFeedControllerTest`
  hold the shifts of a feed, and `Rescord.Calendars.ICalendarTest` the
  end of an event.
- `Rescord.Notifications.RosterTest` holds the reminder for whoever is
  on and the notification `:roster`, and `RescordWeb.CommentPagesTest`
  its row on the page of notifications.
- The move of a shift that keeps its times, such as a new location or a
  new note, tells nobody. A shift does not remind before it starts: that
  is a later kind on the same job (issue 47, "Not in this issue").
