# Known faults

Each open fault that a release of Rescord has, for a person who runs a
server or who uses one (issue 52). Look here before you report a fault,
and use the way round while a fault is open. The footer of each page shows
the version to a person who is signed in.

A fault that is fixed moves to "Fixed", with the version that fixes it,
for one minor release, and its entry in `CHANGELOG.md` names its KF number.

"Since: the next release" is a fault of `main`, which no release has yet.

**Add a fault.** A person or an agent that finds a fault and does not fix
it in the same commit adds an entry here, in a commit `docs(faults): ...`,
and opens an issue for it with the form "A fault". The steps use the
sample refuge or the fixtures of the tests, never the data of a real
refuge. Give the next free number. An entry has this form:

```
## KF-<n>: <what a person sees>

- Since: <version>. Fixed in: not yet. Issue: #<number>, or none yet.
- Install: any, or Compose, NixOS, tarball.
- Steps: on the sample refuge, 1. ... 2. ...
- What happens, and what should happen.
- Way round: ..., or none.
```

## Open

## KF-1: The date filter of a journal and of a stock history counts days in UTC

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: 1. Write a journal entry of a resident at 07:00 in Brisbane
  (21:00 UTC the day before). 2. On the journal of the resident, filter
  on that day.
- What happens: the entry is in the day before. What should happen: the
  filter counts the days of the time zone of the organisation
  (ADR 0092; the stock history of an item, ADR 0084, does the same).
- Way round: make the range of dates one day wider.

## KF-2: The usage counts at `/root/usage` are not right

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: 1. Send a form with a value that Rescord refuses. 2. Open
  `/root/usage`.
- What happens: the refused action counts, and an action with no actor,
  such as a bulk action of a job, never counts. What should happen: only
  an action that ran counts, each one once (ADR 0098).
- Way round: none. Read the counts as a rough guide.

## KF-3: The insights of the care leave out a task that was opened again

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: 1. Mark a task done, then open it again, then mark it done. 2.
  Open "Care, day by day" and "When the care is done" under Reports.
- What happens: a task that was opened again loses the time when it was
  first done, and a routine that was paused, or a job that did not run,
  shows as a day with fewer tasks, not as missed tasks. The punch card
  shows when a person ticked the task, not when they did the work
  (ADR 0116, ADR 0120).
- Way round: none.

## KF-4: "Residents in care" draws the capacity of today over the whole year

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: 1. Change the capacity of a place. 2. Open "Residents in care"
  under Reports for this year.
- What happens: the months before the change show the new capacity. A
  past day can also gain a resident later, when somebody records an
  arrival late (ADR 0118).
- Way round: none.

## KF-5: A link to a task does not reach a task after the first 50 of a day

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: 1. Plan more than 50 tasks for one day. 2. Open the link of the
  51st from a notification or from the first page.
- What happens: the tasks page opens on its first page and does not show
  the task. What should happen: the page opens on the page that holds the
  task (ADR 0097).
- Way round: go to the next page of the tasks of that day.

## KF-6: A page says that an invitation is made when its email failed

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: 1. Stop the mail server. 2. Invite a member.
- What happens: the page says that the invitation is made, and the email
  comes later, up to about 18 hours later, when the mail server is back.
  Only the log and `/root/faults` show the failure (ADR 0067).
- Way round: tell the person to ask for a sign-in link on the sign-in
  page with their address: an invitation needs no email.

## KF-7: A choice filter of a list stays open after a click of a screen reader

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: with a screen reader, open a choice filter of a list, such as the
  species on the residents page, and choose a value with the click of the
  screen reader.
- What happens: the list of choices stays open (ADR 0087).
- Way round: press Enter or Escape.

## KF-8: The count of the active filters of a list leaves out the search

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: on the residents page, search for a name, with no filter.
- What happens: the filters say "0 active" (ADR 0084).
- Way round: none. The search is in its own field above the list.

## KF-9: A placement before the resident was recorded names the field, not the reason

- Since: 0.2.0. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: place a resident with a date before the day when it was
  recorded.
- What happens: Rescord refuses the placement, and the message names the
  field, with no reason (ADR 0029).
- Way round: choose a date on or after the day of the record.

## KF-10: The work of a root user whose root was taken away is from "a person who is not a member now"

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: 1. As a root user, change a record of an organisation. 2. Take
  root away from that user. 3. Open the history of the record.
- What happens: the change is from "a person who is not a member now".
  What should happen: it is from "Rescord operator" (ADR 0105).
- Way round: none.

## KF-11: The total of the tax of the expenses is too low after the tax was turned on in a period

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: 1. Record expenses with no tax. 2. Turn the tax on, and record
  more. 3. Open the report of the expenses for the whole period.
- What happens: the total of the tax counts only the expenses after the
  change (ADR 0089).
- Way round: report the parts of the period before and after the change
  apart.

## KF-12: "Conditions by week" shows no case from before the conditions

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: on a server that was upgraded from 0.2.0, open "Conditions by
  week" under Reports.
- What happens: a diagnosis from before the upgrade is no case, and a case
  that started in a week that the table does not show counts only in
  "Now" (ADR 0119).
- Way round: use "Track this condition" on an old diagnosis.

## KF-13: The timeline of a resident does not show a move of its group

- Since: 0.2.0. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: 1. Move a group to another place. 2. Open the timeline of a
  resident of the group.
- What happens: the timeline shows the placements of the resident alone,
  and not the move of the group (ADR 0035).
- Way round: the story of the resident under Reports shows the home of
  its group (ADR 0128).

## KF-14: Copies of the journal photos of 0.1.0 keep their place and camera data

- Since: 0.1.0. Fixed in: not yet. Issue: none yet.
- Install: any; a bucket with versions for the second case.
- Steps: upgrade a server that has journal photos of 0.1.0.
- What happens: the cleaning job writes each photo again with no
  metadata, but the copies that it cannot reach keep the GPS position and
  the camera data: the backups, the older versions of an object in a
  bucket with versions, and the files of a transfer that left before the
  upgrade (ADR 0109).
- Way round: let the old backups age out, and delete the older versions
  of the objects by hand.

## KF-15: An older release on a migrated database writes wrong ids on the history

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: upgrade, and then start the release before.
- What happens: each change gets the wrong correlation, operation and
  causation ids, with no error (ADR 0101).
- Way round: never start an older release on the database of a newer one,
  not even for a moment. Go back only with the backup from before the
  upgrade.

## KF-16: With Docker Compose, a failed rehearsal of an upgrade runs again and again

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: Compose.
- Steps: start a new image whose migrations fail in the rehearsal.
- What happens: the container stops, Compose starts it again, and the
  rehearsal runs again, until the operator puts the old image back
  (ADR 0081).
- Way round: set `RESCORD_IMAGE` back to the old image. No restore is
  needed: the rehearsal changed nothing.

## KF-17: The pages of an organisation wait while an upgrade is rehearsed

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: start a new version while people use the server.
- What happens: the rehearsal takes the locks of the tables, and the pages
  wait until it ends (ADR 0081).
- Way round: upgrade in a quiet hour.

## KF-18: Safari does not sign in on `http://localhost`

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any server that a person opens on plain HTTP at localhost.
- Steps: open `http://localhost:4000` in Safari, and sign in.
- What happens: the sign-in does not hold, because the cookie of the
  session is for HTTPS only and Safari does not keep it on localhost
  (ADR 0115).
- Way round: use the HTTPS address of the server, or another browser.

## KF-19: The emails look different in some mail programs

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: open an email of Rescord in Gmail on a phone, or in Outlook.
- What happens: a program that leaves out the media query shows the light
  scheme or changes the colours, and Outlook for Windows draws square
  corners (ADR 0070). The words and the links are all there.
- Way round: none needed.

## KF-20: The days of the care calendar take no keyboard, and are too small for a finger

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: on the sample refuge, 1. Open Reports, then "Insights into the
  care". 2. Try to reach a day of the calendar with the Tab key. 3. On a
  phone, press one day.
- What happens: no day takes the focus, and a day is about 9 by 17 pixels
  on a screen 360 pixels wide. Each day should be reachable with the
  keyboard, and at least 24 by 24 pixels or have another control that does
  the same (WCAG 2.1.1 and 2.5.8).
- Way round: open the day on the page of the tasks.

## KF-21: Some charts have no table of all their values

- Since: the next release. Fixed in: not yet. Issue: none yet.
- Install: any.
- Steps: on the sample refuge, 1. Open an insight with a time line, such as
  the medication courses, or "Residents in care". 2. Compare the chart with
  the words and the tables of the page.
- What happens: a time line lists its rows in words, but not each mark, and
  a chart of each day has a table of each week. Each value of a chart
  should be on the page in words (ADR 0080).
- Way round: none.

## What nobody has checked

These are no faults that somebody saw, but parts that nobody has tried.
A report of what happens there is welcome.

- **Safari and Firefox.** The tests run Chromium only. On a phone: the
  menu, the zoom on a field, the fields of a date and a time, the field of
  a photo (it should offer the camera), and the charts (ADR 0061,
  `docs/mobile.md`).
- **Screen readers.** Nobody has used Rescord with VoiceOver, NVDA or
  TalkBack (ADR 0090).
- **Mail programs.** Nobody has looked at the emails in Gmail, Outlook or
  Apple Mail (ADR 0070).
- **Oban Web** at `/root/oban`: the accessibility and phone tests do not
  visit it (ADR 0110).

## Fixed

None yet.
