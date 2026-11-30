# ADR 0145: A timeline that a resident of many years can read

Status: accepted. Issue 45 holds the design. The maintainer changed
judgement call 2 (the tasks of the groups and the location of a resident
show too, marked, with a choice of the filter that leaves them out) and
kept the calls 1 and 3 to 10 as written (28 November 2026). It amends
ADR 0035. Each part lands on `main` alone, and adds its section here.

## Context

A refuge keeps some residents for years. The timeline of ADR 0035 read
each entry and each version of the resident on each visit, sorted them in
memory and showed them as one list, so it got slower as the resident got
older, and one act showed as several lines.

## Decision

### Parts 1 and 3: a bound on each read, and one module

1. **Each domain gives its part with a bound.**
   `Rescord.Journal.changes/2` (the entries, and the changes of the
   conditions and the allergies), `Rescord.Residents.changes/2` and
   `Rescord.Locations.changes/2` take `:after` and `:before` (instants
   that the events are between), `:limit` (at most how many of the newest
   of each subject) and `:only` (the subjects to read). The journal also
   takes `:kinds`, the kinds of entry.
2. **The versions in a window.** `Rescord.History.versions/2` reads the
   records whose versions have a change in the window: it orders the
   versions by the later of their start and their end that is in the
   window, takes the newest `:limit`, and reads every version of those
   records, so that `Rescord.History.changes/1` still knows which change
   started a record. The newest `:limit` changes in the window are changes
   of those records: each change is the start of a version, or the end of
   the last one.
3. **The id of an act.** Each event has the `correlation_id` of the
   version that made it (ADR 0101), or `nil` for a version from before it
   and for an end. An entry has the one of its first version, so a
   correction does not move it.
4. **One module.** `Rescord.Timeline` is a top-level boundary, as
   `Rescord.Attention` is (ADR 0065), with deps on the journal, the
   residents and the locations; the tasks come with part 2.
   `Rescord.Timeline.events/2` puts the parts together, newest first, with
   the order of ADR 0035 at one instant, and takes the newest `:limit`.
   `Journal.timeline/2` is gone. The page of the timeline and Ruby's tool
   `resident_timeline` call it: Ruby passes `:after` for its day,
   `:only` and `:kinds` for "medical" and "daily", and `:limit`, so it
   counts the events that it leaves out up to 40.
5. **Indexes.** A tenant migration adds `journal_entries (resident_id,
   happened_at)`, `episodes (resident_id)` and `allergies (resident_id)`.
   The temporal tables of the stay, the names, the groups and the
   placements have a GiST index on `(resident_id, valid_at)` already, and
   `task_subjects (resident_id)` came with issue 43.

### Part 5: pages of whole days

6. **A page.** `Rescord.Timeline.page/2` reads the newest 100 events
   before the end of the day `:to` (and after the start of `:from`), each
   source at most 100 of each subject. When there are 100, a source may
   have cut the oldest day of them, so the page drops that day and its
   `next` is that day; when it is the only day, the page reads it whole,
   and `next` is the day of the newest event before it. So a page never
   holds a part of a day, and its cost has a bound however old the
   resident is.
7. **The page.** The page of the timeline has a section "What happened"
   with an `h3` for each day ("Today", "Yesterday" or the date) and an
   `<ol>` that the heading names. Below the last day, "Older events"
   patches the address to `?to=<next>`; above the first day of an older
   page, "Back to the newest" patches it to no `to`. A `to` that is no
   date is ignored. No numbered pages, so no count of every event (call
   4).

### Part 6: filters in the address

8. **What, From and To.** The page has its own parameters, as the
   journal has (ADR 0092): `what`, one choice of Everything, Journal,
   Medical history, Stay, Housing, Groups and Conditions, each a fixed
   list of subjects (and of kinds of entry for Medical history and
   Conditions) in the page, found by its text, so no atom is made from
   the address; and `from` and `to`, days of the organisation that the
   page holds, with the labels From and To. A value that is not one of
   those is ignored. The form patches the address on each change, so a
   link and the back button keep it, and a change starts at the newest
   page of the filter. "Older events" and "Back to the newest" keep
   `what` and `from`. The choices of the tasks come with part 2.
9. **Two empty states** (ADR 0084): "Nothing matches the filter." with
   "Clear the filter", and, with no filter, "Nothing yet." with what
   shows there.

### Part 4: one line for each act

10. **Lines.** `Rescord.Timeline.lines/1` groups the events of one day of
    a page by their `correlation_id`. A group is one line: its head is the
    event whose subject comes first in a fixed order (departure, arrival,
    entry, a change of a condition or an allergy, task, placement, group,
    absence, name), and the others are its parts, in that order
    (call 6). The line takes the time and the person of its head.
11. **With no id** (call 7). An event from before ADR 0101, or of a gap,
    joins the act with the nearest event of the same second by the same
    person; an end, which has no person, joins the act with the nearest
    event of its second, as a placement that a departure ended. Otherwise
    it is a line of its own. An event of an act that falls on another
    day or page stays a line of its own (call 8).
12. **Words.** `RescordWeb.TimelineWords.line/2` writes the words of the
    head and then each part after " · ", as "Arrival recorded: a stray,
    on 3 May · got the name Biscuit". Each line has an id from its head,
    and each `:for` a `:key`. Ruby's tool keeps one event for each item.

### Parts 2 and 7: tasks, and what is coming

13. **Tasks in the timeline.** `Rescord.Tasks.changes/2` reads, as the
    actor, each task that was done or skipped and names the resident, or
    one of its groups or its locations while the resident was there
    (changed call 2): `Rescord.Timeline` gives it the periods, from the
    versions of the group members and of the placements of the resident,
    from the start of the first day to the end of the last, and the read
    checks the time of the task against them in the database. A task is
    an event at `finished_at`, with `finished_by_id`, the reason of a
    skip, the `correlation_id` of the version of its last complete or
    skip, and `via`, the group or the location that brought it, which its
    words name ("The task Feed the herd is done, for Goat herd"). A task
    shows its state now; a reopening is no event (call 9). Two or more
    tasks of one state in an act are a count: "2 tasks skipped".
14. **Filters.** "Tasks" and "Its own tasks only", which leaves out the
    tasks of the groups and the locations.
15. **Due and coming** (call 3). On the newest page with no `to`, and
    when the filter holds the tasks, a section "Due and coming" comes
    first: `Rescord.Timeline.coming/2` gives the overdue tasks, then the
    due tasks of the next 7 days, at most 30, the nearest first; the
    resident's own tasks come first within the limit, then those of its
    groups and its locations now. Each has its time, "Overdue" or
    "Coming" with a shape (`<.state>`), a link to the task, and where it
    comes from. The section has `data-future`, which the stylesheet sets
    apart with a dashed border, so words and a shape say it, never the
    colour alone.
16. **Ruby.** `resident_timeline` gives a task done or skipped with its
    title and the reason of a skip.

### Part 8: the page hears a change

17. **Live.** The page listens to the journal, the residents, the
    locations and the tasks (`RescordWeb.LiveChanges`, ADR 0096), and the
    newest page, with no `to`, reads its first page and "Due and coming"
    again, with the names of the places and the groups. An older page
    reads nothing again: nothing new enters it (call 10). Each `:for` has
    a `:key`, and each line an id from its head (ADR 0111).

The resident still decides, as ADR 0035 says: a person who cannot read it
gets nothing, and each version is read with no policy after that.

## Consequences

- Ruby's `more` counts at most 40 events past those that it gives.
- An act whose events fall on two days, or two pages, shows as a line on
  each (call 8). An event from before ADR 0101 in the same second as
  another act of the same person joins it, though it was not of it.
- The tasks of a group placement of the resident (a group that lives in
  a location) do not come; issue 45 leaves the placements of a group out.
- The page fixtures have no resident with more than 100 events, so the
  browser tests do not see "Older events"; the page tests do.
