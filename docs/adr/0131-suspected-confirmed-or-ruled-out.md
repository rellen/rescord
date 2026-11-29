# ADR 0131: A diagnosis is suspected, confirmed or ruled out

Status: accepted. Part 1 of issue 44, the medical record. The maintainer
kept the judgement calls 6 and 7 of the issue as written (28 November
2026). It amends ADR 0083 and ADR 0119.

## Context

Isolation starts on suspicion: ringworm until the culture comes back,
parvo until the test. A condition of a resident (ADR 0083) was ongoing or
resolved, and `remove` meant "recorded by mistake". A ringworm that the
culture ruled out was a resolved case, and the conditions by week
(ADR 0119) counted it as one.

## Decision

1. **A fixed list `Rescord.Journal.Certainty`**: `suspected`, `confirmed`,
   `ruled_out` (ADR 0025).
2. **A diagnosis has a certainty**, required, `confirmed` when the entry
   says none. The form of a diagnosis asks "How sure": Suspected or
   Confirmed, and Ruled out when the resident has the chosen condition now.
   The correction of a diagnosis can change it.
3. **A condition (`Episode`) has the certainty of its newest diagnosis**,
   which only `Rescord.Journal.Changes.LinkEpisode` writes, with the
   action `certify` that no role has a grant for:
   - a suspected or confirmed diagnosis joins or starts a condition as
     before, and gives it its certainty when no other diagnosis of that
     condition happened after it;
   - a ruled-out diagnosis joins the ongoing condition and ends it on the
     day of the entry, never before its first day. With no ongoing
     condition it starts none, and is about no condition;
   - a correction of the newest diagnosis gives the condition the new
     certainty. A ruled-out condition that it no longer rules out is open
     again, and a diagnosis that ruled out nothing joins or starts one.
4. **The state of a condition gains `ruled_out`.** `reopen` refuses a
   ruled-out condition: the journal says why it was ruled out, so a person
   corrects that entry. "Remove" stays for a mistake.
5. **The card of a condition** says how sure it is, and has "Confirm" (for
   a suspected one) and "Rule out" (for an ongoing one). Each opens the
   form of a new diagnosis with the condition and the certainty
   (`?new=diagnosis&condition=<id>&certainty=<value>`, ADR 0111), so the
   journal says why ("Culture negative"). The page reads only a condition
   of the list of the organisation and a certainty that it knows.
6. **No count counts a ruled-out condition**; a suspected one counts:
   `conditions_now/1`, `conditions_started/2` and `conditions_by_week/2`
   leave out the ruled-out ones. The page Conditions has a column "How
   sure" with a filter, and its state filter has "Ruled out".
7. **The timeline** says when a condition was ruled out, and when a later
   diagnosis confirmed a suspected one. The digests of Ruby give the
   certainty of each diagnosis, so it never reads a suspicion as a fact.
8. **The transfer copy** gives each condition and each diagnosis its
   `"certainty"`. `Snapshot.clean/1` keeps one of the three values, and
   drops each other value; a copy of an earlier server has none. The page
   of a copy says "Suspected" and "Ruled out".
9. **Migration `20261129073401_add_the_certainty_of_a_diagnosis`**, in each
   organisation, adds `certainty` to `diagnoses` and `episodes`, as
   `confirmed` for each row, which is what a diagnosis said until then.

## Consequences

- Issue 11 §11 left out "an outcome other than resolved": this ADR adds
  ruled out.
- A ruled-out case stays as history, with the entry that ruled it out.
- A diagnosis written later with an earlier time does not change the
  certainty of the condition: the newest diagnosis by its time decides.
- `Rescord.EpisodesTest` and `RescordWeb.ConditionPagesTest` hold the
  rules, and `Rescord.TransfersTest` and the tests of a copy hold the copy.
