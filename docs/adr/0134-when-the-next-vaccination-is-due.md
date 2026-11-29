# ADR 0134: When the next vaccination is due

Status: accepted. Part 4 of issue 44, the medical record. The maintainer
kept the judgement calls 9 and 10 of the issue as written (28 November
2026). It amends ADR 0065.

## Context

A vet gives a date for the booster: FVRCP again in three weeks, rabies in
a year. Rescord recorded the vaccine and nothing about the next one, so
the date lived on a card on the cage or in somebody's head.

## Decision

1. **A vaccination has `next_due_on`**, optional, when the vet gave a
   date. It is after the day of the entry, in the time zone of the
   organisation, and at most five years after it
   (`Rescord.Journal.Validations.NextDue`), a limit of what a person types
   as ADR 0115 sets others. The form of a vaccination asks "Next due, if
   the vet gave a date", and its field of the vaccine offers the vaccines
   of the earlier vaccinations of the resident in a `datalist`
   (`Rescord.Journal.vaccines_of/2`), so that the names match. A
   correction can give the day.
2. **A later vaccination answers a due day** when it is of the same
   resident and its vaccine is the same text, ignoring case and the spaces
   at its ends. `Rescord.Journal.boosters_due/1` gives each due day on or
   before today that nothing answers, for the residents in care or away.
3. **"Plan the booster"** on the card of a vaccination, as "Plan a dose"
   on a prescription: a day, the due day at first, and a time. It plans a
   task "Vaccinate: FVRCP" with the new plain attribute `vaccination_id`,
   which `plan` accepts. When a member completes the task,
   `Rescord.Tasks.Changes.WriteVaccination` writes a vaccination with the
   same vaccine for the resident, at the time of the completion, as
   `WriteDose` does for a dose. So the task answers the due day. Like a
   dose task, it takes the power to write in the journal as well.
4. **The first page** (amends ADR 0065): `Rescord.Tasks.attention/2` adds,
   after the tasks, a row of the kind `:booster` for each due day that no
   task that is due names, for a role that can plan a task. A planned
   booster is thus one row, its task. The row opens the vaccination in the
   journal (`?entry=<id>`), where "Plan the booster" is.
5. **The allergies of the resident** (ADR 0133) show on a booster task, on
   its page and in its row, as on a medication task, with the warning when
   a word of an allergy is a word of the vaccine.
6. **The journal, the transfer copy and the timeline digest of Ruby** say
   the next due day; the copy has `"next_due_on"` in the facts of a
   vaccination, and `Snapshot.clean/1` keeps it as a date.
7. **Migration `20261129125103_add_the_next_vaccination`**, in each
   organisation, adds `next_due_on` to `vaccinations` and `vaccination_id`
   to `tasks`. It changes no row.

## Consequences

- A booster with a vaccine that is spelled another way does not answer
  the due day: the datalist offers the earlier names to keep them the
  same, and a person can correct the entry.
- The vaccination that a booster task writes has no next due day: the
  member corrects the entry when the vet gave one.
- The first page hears a change of the tasks at once (ADR 0096); a new
  due day of a vaccination shows on its next read.
- `Rescord.BoostersTest` and `RescordWeb.BoosterPagesTest` hold the rules.
