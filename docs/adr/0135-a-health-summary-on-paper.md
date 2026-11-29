# ADR 0135: A health summary on the record and the cage card

Status: accepted. Part 5 of issue 44, the medical record. The maintainer
kept the judgement call 11 of the issue as written (28 November 2026). It
amends ADR 0083, which left the conditions in a report open, and adds to
ADR 0076.

## Context

The record of a resident and its cage card (ADR 0076) said who the
resident is and where it lives. A carer at the door of a pen, or a vet
who got the record, had to open the journal to learn what the resident
has, what it takes and what it reacts to.

## Decision

1. **`Rescord.Journal.health_summary/2`** reads, as the person, four lists
   for one resident on a day (`:today`, today in the organisation unless
   given):
   - the ongoing conditions, a suspected one and a chronic one marked
     (ADR 0131);
   - the medication that runs that day by the rule of ADR 0122, each with
     "long-term", its last day, or "no last day" (ADR 0132);
   - the allergies that are not ruled out, severe first (ADR 0133);
   - the newest vaccination of each vaccine, with its day and the day the
     next is due (ADR 0134).
2. **`RescordWeb.ReportWords.summary/2`** words it, and the function
   `summary` of `look.typ` draws it in both templates. Each empty list
   says "None known." The summary says the day it is of.
3. **The record** puts it under "Health", after the facts and the
   picture and before the identifiers, with each line.
4. **The cage card** shows the allergies as an alert under the name,
   framed in red when one is severe, and "Allergies: none known" when
   there is none. The other three lists are under "Health", across the
   card above the identifiers and the care, four lines a list at most with
   "and 2 more", and without the dose of a medication or the day of a
   vaccination. So the card stays one page on A4 and on US Letter.
5. No migration.

## Consequences

- `Rescord.ReportsTest` holds one page for the card with a resident that
  has six of each, and `RescordWeb.ReportWordsTest` holds the words.
- The page of a resident (issue 43) and the page of a medication task can
  read `health_summary/2` too.
- A card with many routines can still go to a second page, as before.
