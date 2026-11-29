# ADR 0132: A prescription is a short course or long-term

Status: accepted. Part 3 of issue 44, the medical record. The maintainer
kept the judgement call 8 of the issue as written (28 November 2026). It
adds to ADR 0122 and ADR 0114.

## Context

Lifelong thyroid tablets and a ten-day course whose last day nobody wrote
look the same: ADR 0122 counts each prescription with no last day as
running while its resident is in care. Nothing told a person that a
course was left open.

## Decision

1. **A fixed list `Rescord.Journal.Course`**: `short`, `long_term`
   (ADR 0025). `Prescription` gets `course`, which may be empty, "not
   said", for each prescription from before and for a transfer copy of an
   earlier server. No backfill: a rule that called each prescription with
   a last day short would be a guess.
2. **The form of a new prescription asks** "Course": "Short course" or
   "Long-term", with no default and a choice required. A long-term course
   can still get a last day when it stops.
3. **The correction of a prescription** can change its course and give
   its last day, so a person puts an open course right on the page.
4. **The journal card, the medication chart (ADR 0122), the story of a
   resident, the transfer copy (`"course"`) and the digests of Ruby say
   it.** `Journal.courses/3` keeps its rule, and gives `course`.
   `Snapshot.clean/1` keeps `short` and `long_term`, and drops each other
   value.
5. **A care check `open_courses`** (C30, after the names of issue 38),
   daily, in each organisation: a prescription that is short or not said,
   has no last day, began more than 30 days ago (its first day, or the day
   of its entry), and whose resident has no departure. The 30 days are
   fixed, not a setting. Its rows show in "Care to put right" (ADR 0065)
   to a role that can correct each entry (`Journal.role_can_correct_each?/1`,
   the power `:correct_journal`), each with a link to the entry in the
   journal: "Give the last day, or mark the course long-term."
6. **Migration `20261129080618_add_the_course_of_a_prescription`**, in each
   organisation, adds the column, and changes no row. The upgrade notes
   say that the first run of the check can list old prescriptions, and how
   a member puts each one right.

## Consequences

- An open course is found within a day of its 30th day, by the people who
  can put it right.
- The first run after the upgrade can list many old prescriptions.
- `Rescord.HealthCareTest` holds the check and the rows, and
  `RescordWeb.JournalPagesTest` the form and the correction.
