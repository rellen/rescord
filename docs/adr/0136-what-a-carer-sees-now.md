# ADR 0136: What a carer sees now, on the page of a resident

Status: accepted. Parts 1 to 4 of issue 43. The maintainer changed
judgement call 1 of the issue and kept the calls 2 to 13 as written (28
November 2026). The later parts of the issue add their sections here.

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

## Consequences

- A group or a place with many tasks fills the block. The tasks of a
  place are those of the places where the resident or its group lives,
  not of the places above them.
- A change of a group or of a place shows on the next read of the page.
- `Rescord.ResidentNowTest` and `RescordWeb.ResidentNowPagesTest` hold
  the rules; `RescordWeb.PagesFixtures` has a resident with a due task, a
  running prescription with a dose, an allergy and an open condition, so
  the phone, accessibility and consistency tests see each part.
