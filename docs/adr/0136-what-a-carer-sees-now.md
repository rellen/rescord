# ADR 0136: What a carer sees now, on the page of a resident

Status: accepted. Issue 43 is built (parts 1 to 8). The maintainer changed
judgement call 1 of the issue and kept the calls 2 to 13 as written (28
November 2026).

## Context

A carer who treats an animal opens its page on a phone, often with the
animal in one hand. The top of the page showed four links, the photo, ten
facts and the stay before the conditions. What is due today, what
medication runs, which allergies to mind and how to handle the animal
were on other pages, or far down this one.

## Decision

1. **The tasks of one resident.** `Rescord.Tasks.of_resident/3` reads, as
   the person, each task of today in any state, and each task of an
   earlier day that is still due, that names the resident, one of its
   groups or a place where it lives (options `:group_ids` and
   `:location_ids`). Each row is `%{task:, via:}`: `via` is nil for a task
   that names the resident, and else the group or the place that brought
   it, so the page says "For Goat herd" or "For Barn". The groups and the
   places are those of now, as the page has them. They are sorted by the
   time they are due, so the overdue ones come first.
2. **An index.** Migration
   `20261129132644_add_an_index_of_the_subjects_of_a_resident` adds an
   index on `task_subjects (resident_id)` in each organisation. It takes a
   `SHARE` lock on the table while it builds, before the server answers.
   It changes no row.
3. **The medication of one resident.** `Rescord.Journal.medication/3`
   gives each prescription of the resident that runs today
   (`running?/4`), with the times of the doses given today and the newest
   dose with its author. Two reads, as the person.
4. **The block "Now"**, `RescordWeb.CareComponents.now/1`, below the
   header and the photo, with a help line. Each part is an `h3` in its
   own section, and a part with nothing is left out:
   - **Allergies and reactions**, each one that is not ruled out, severe
     ones marked (ADR 0133).
   - **Tasks**: time, state and Done for a role that can complete the
     task (`Tasks.role_can_complete?/2`, so a dose or a booster also takes
     the power to write in the journal). The tasks done or skipped today
     are in a closed `<details>` with their count.
   - **Medication today**: medication, dose, route, the last day,
     "long-term" or "no last day", and "Given today at 8:10 am, last by
     …" or "Not given today." with the day and the person of the newest
     dose.
   - **Conditions**: the ongoing conditions that are not ruled out, each a
     link to its entries (ADR 0083, ADR 0131).
   - **Handling**: the temperaments and the markings.

   With every part empty it says "Nothing is due for Biscuit today.", with
   a link to the page of the tasks for a role that can plan one. A
   resident that left has no block.
5. **Done** runs `complete`. The event finds the task among those the
   block shows, so another id does nothing, and the action refuses a task
   that another member finished first: its problems show in the block.
   The page says "The task Brush Biscuit is done." and reads the block
   again in the same event, with no navigation. Each row has a fixed id
   and `data-item-id`, so `focus.ts` keeps the focus near (ADR 0090,
   ADR 0111). No new action, so the policy sweep (ADR 0063) has nothing
   new.
6. **The order of the page.** Header, problems, photo, Now, Journal,
   Conditions, Allergies and reactions, Stay, About, then the rest as
   before. Photos and Expenses leave the header for the links of the
   journal summary; Ask Ruby and Change the facts stay.
7. **Live** (ADR 0096): the page listens for `Tasks` and `Journal`. A
   change reads the block, the conditions, the allergies and the newest
   measurements, and assigns no form. Residents and Locations wait for
   the row "a resident" of ADR 0096, because reading the relations again
   assigns their forms.
8. **The page of a task that gives a dose** (part 5). `RescordWeb.TaskLive`
   shows two cards above the facts of a task with a prescription, from
   `RescordWeb.CareComponents`: "The dose" (medication, dose, route and
   days, and when it was given and by whom, from
   `Rescord.Journal.course_of/3`, which reads one prescription as
   `medication/3` does, whether it runs today or not), and "About Biscuit"
   (the allergies, the newest weight of each kind whose value is a mass,
   as the dose calculator chooses (ADR 0072), the temperament, the
   markings and the open conditions). The page has Done and Take for a role
   with the power, with the same actions and words as the page of the day;
   Skip and Open again stay there. It listens for `Tasks` and `Journal`, so
   a dose that another member gives shows. Nothing says that a dose is too
   soon or too much: Rescord knows no medication (ADR 0072).
9. **Add a record** (part 6). For a role that writes in the journal, a
   `<nav aria-label="Add a record">` below the block Now: "Write a note"
   (`journal?new=general`), "Record a weight" (`measurements?new=<kind>`,
   for the one measure kind whose standard unit is a mass; with none or
   several it is "Record a measurement" with no kind), "Record a dose"
   (`journal?new=dose`, while a prescription runs) and "Record a
   diagnosis". The page of the measurements takes `?new=` as it takes
   `?again=`: the form is open, with the kind and its standard unit, and
   the value has the focus. The form of a dose names the prescription when
   one alone runs today. An empty journal says "No measurement yet." and an
   empty list of conditions "No condition is recorded now.", each with its
   action for a person who writes: "Record the first one." and "A
   diagnosis starts one." (ADR 0108).

10. **To finish the intake** (part 7). A top-level boundary
    `Rescord.Intake`, as `Rescord.Attention` is (ADR 0065), with
    `steps/2`. It reads as the actor and stores nothing. Each line links
    to its form and goes when its record is there:

    | Line | Goes when | Left out when |
    | --- | --- | --- |
    | Give it a place in the housing | it has a home | the organisation has no location |
    | Add an identifier | it has one | no kind of identifier is in use, or no other resident of its species has one |
    | Record its first weight | it has a measurement in a unit of mass | there is no measure kind |
    | Add a photo | it has a photo | never |
    | Record an examination | it has an entry of that kind | never |
    | Plan its routines | a routine names it or one of its groups | never |

    A line shows only for a role with the power that does it (call 12).
    The section shows while the resident is expected, or for 30 days
    after its arrival (`Intake.window/0`, a constant: call 11), and only
    with a line; never for a resident that left. Its help line: "Rescord
    works these out from the records. A line goes when it is done." No
    migration.

11. **The last value beside a measurement field** (part 8). In the measurement
    forms of the page of the measurements and of the journal, the hint of
    Value gives the newest value of the chosen kind: "Last: 610 g, 3 days
    ago." ("today", "yesterday", up to 14 days ago, then the date). When
    the unit of the form is not the standard unit of the kind, the hint
    also gives the typed value in it: "4.2 kg is 4,200 g.",
    with `Rescord.Units.convert/3` and four significant digits for the
    page. Nothing is filled in. The words are in the hint that
    `aria-describedby` names, not a live region, and Value is sent on
    blur, so a screen reader does not speak at each key.
    `RescordWeb.MeasurementWords.last/2` writes the first line and
    `conversion/3` the second (`hint/3` joins them); the form of a group
    (issue 39) uses `last/2` for the hint of each resident, which said
    "Newest:" before. The journal page reads the series of the resident
    only once its form is of a measurement.

## Consequences

- A group or a place with many tasks fills the block. The tasks of a
  place are those of the places where the resident or its group lives,
  not of the places above them.
- A change of a group or of a place shows on the next read of the page.
- `Rescord.ResidentNowTest`, `Rescord.IntakeTest` and
  `RescordWeb.ResidentNowPagesTest` hold the rules; `RescordWeb.PagesFixtures` has a resident with a due task, a
  running prescription with a dose, an allergy and an open condition, so
  the phone, accessibility and consistency tests see each part.
