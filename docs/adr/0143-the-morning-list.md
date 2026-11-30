# ADR 0143: The morning list

Status: accepted. Part 4 of issue 46 (the morning list: parts 11 to 13
of the design). It amends ADR 0032 (a task is heard of), ADR 0106 (a
notification of no record) and ADR 0065 (the first page marks the
morning list as read). The maintainer kept the judgement calls 11 and 12 of the issue
as written (28 November 2026).

## Context

The first page (`Rescord.Attention`, ADR 0065) says what needs a person
now, but only when they open it. A carer who starts at 7 had no nudge to
open it, and a push for each task would be noise.

## Decision

1. **Off at first, one a day.** A person turns it on in the section "The
   morning list" of the page of notifications, with an hour (0 to 23, in
   the time zone of the organisation) and the channels where it also
   goes. It is a `Preference` of the kind `:digest`, with `hour` and
   `last_sent_on`, made by `set_morning` (an upsert on the person and the
   kind) and ended by `stop_morning`, each only by the person. It is no
   row of "What goes where": `Notification.channel_kinds/0` leaves it out.
2. **The job.** `Rescord.MorningList.Worker` runs at 5 past each hour and
   visits each organisation. `MorningList.send_due/2` reads, with no
   policy, each list whose hour has come today and that was not made
   today, reads the first page as that person with their role, and makes
   one notification `:digest` when its total is above 0. Either way
   `Preference.mark_sent` (a filter on `last_sent_on` before today, no
   grant in any role) sets today, in the same transaction, so two runs at
   once make one, and something that needs the person later in the day
   waits for tomorrow. A person who is no member now gets none.
3. **No count.** The push holds the name of the organisation,
   "Your morning list is ready." and the address of the first page, as ADR 0106 says a push names no record. The
   page of notifications shows "Your morning list" with its day. Opening
   the first page marks it as read.
4. **A boundary of its own.** `Rescord.MorningList` is a top-level
   boundary beside `Rescord.Attention`: it depends on the attention of
   each domain, and `Rescord.Notifications` cannot, because some of those
   domains depend on the notifications. This differs from part 12 of
   the design, which put the job in the notifications
   (`Workers.Digest`) and expected no cycle: there is one, through the
   privacy and the health.

## Consequences

- No list by mail, no list of the tasks in the push, and no second list
  in a day (issue 46, "Not in this issue").
- A server that is down for the whole hour of a person sends their list
  at the next run of that day, since the job takes each hour that has
  come; a server down until the next day sends none for the day missed.
- The database holds that a `:digest` notification is about no record
  (the check of ADR 0142).
