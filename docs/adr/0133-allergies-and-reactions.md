# ADR 0133: The allergies and the reactions of a resident

Status: accepted. Part 2 of issue 44, the medical record. The maintainer
changed judgement call 4 of the issue (28 November 2026): a warning shows
when the words match, and every allergy still shows.

## Context

A cat that swelled up after a vaccine, or a dog that cannot eat chicken,
was a line in a note of the journal. A person who gave a medication had
no place that said it, and nothing on the page of a dose or of a task.

## Decision

1. **A resource `Rescord.Journal.Allergy`**, temporal with its versions as
   rows of the same table, one per allergy or reaction of a resident:
   - `substance`, 1 to 120 characters, required: what the resident reacts
     to;
   - `category`, a fixed list `Rescord.Journal.AllergyCategory`
     (ADR 0025): medication, vaccine, food, environment (shown as
     "Surroundings"), other;
   - `reaction`, up to 200 characters;
   - `severe`, `false` unless said: it needed a vet at once;
   - `certainty`, the list of ADR 0131, `confirmed` unless said;
   - `last_reacted_on`, never after today.

   It is a standing fact, so a resource of its own and not a kind of
   journal entry: its certainty changes, and an entry changes only by a
   correction.
2. **The powers**: a role with `:journal` records and revises one; a role
   with `:correct_journal` removes one, which archives it, for an allergy
   recorded by mistake. One that the resident does not have, or outgrew,
   is ruled out and stays as history.
3. **The page of a resident** has a section "Allergies and reactions"
   above the conditions: the ones that are not ruled out, severe first,
   then by substance; "None known." when there is none; the ruled-out ones
   in a closed part; a form for a new one and a form to change each.
4. **Where a person gives medication**, each allergy that is not ruled
   out shows, as recorded facts, with "None known." when there is none:
   the form of a prescription, a vaccination and a dose in the journal,
   the page of a medication task, the row of a medication task on the
   page of a day, and the dose calculator once it has a resident.
5. **A warning from the words** (`Rescord.Journal.allergy_warnings/2`):
   when a whole word of four letters or more of a substance is a word of
   the medication, in any case, the page warns "Allergy on record". It
   says that Rescord compared the words only, and that no warning does
   not mean the medication is safe. So "Chicken" warns for nothing in
   "Chickenpox", and "Cat" never warns. A ruled-out allergy never warns.
   The warning never stops a save. It shows on the form of a prescription
   as the person types, on the page and the row of a medication task, and
   in the dose calculator for the chosen item.
6. **The timeline** says when an allergy was recorded, and when it was
   ruled out. An allergy removed as a mistake says nothing.
7. **The digests of Ruby**: the profile of a resident lists each allergy
   with its certainty, and the timeline has its events, so Ruby never reads
   a suspicion as a fact. The substance and the reaction are text that a
   person wrote, under keys that end in `_text`.
8. **The transfer copy** always has `"allergies"`, ruled-out ones last.
   `Snapshot.clean/1` keeps an allergy with a substance and one of the
   three certainties, and makes an unknown kind "other". The page of a
   copy says "None known." for an empty list, and "The copy does not say"
   for a copy of an earlier server, which has no such key.
9. **The export** has `allergies.csv`, as for each resource.
10. **Migration `20261129083754_add_allergies`**, in each organisation,
    adds the table `allergies`. It changes no row.

## Consequences

- The warning is a guess from words, on purpose: Rescord has no
  formulary, and knows no drug class (ADR 0072). A person checks.
- A word of three letters or fewer never warns, to keep false alarms
  down. Every allergy still shows beside the medication.
- `Rescord.AllergiesTest` and `RescordWeb.AllergyPagesTest` hold the rules.
