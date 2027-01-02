# Changelog

Each change that a person who runs Rescord can notice is in this file,
under the release that has it. The format is
[Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/), and the
versions follow [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html):
ADR 0060 says what a major, a minor and a patch mean for Rescord. A release
starts with "Upgrade notes" when an upgrade to it needs a step or a
warning. They name each migration that the first start of the release
runs, and say what it does to the data that is there (ADR 0073). The
release workflow puts the section of a version in the notes of its GitHub
release (ADR 0047).

## [Unreleased]

### Upgrade notes

- **Migrations.** The first start of this version runs each of these by
  itself. Make a backup first, as `docs/self-hosting.md` says.
  - `20261127182144_archive_task_subjects`, in each organisation: adds a
    column to the subjects of the tasks. It changes no row.
  - `20261128050845_add_ruby_providers`, in the database: adds the table
    of the providers of the assistant, and the table of their history.
    Both are empty until a root user adds a provider. It changes no row.
  - `20261128050351_add_calendar_feeds`, in each organisation: adds the
    two tables of the calendar feeds, for the feeds and for their
    history. It changes no row.
  - `20261128051000_give_the_first_roles_the_calendar`, in each
    organisation: gives the new power "Subscribe to a calendar feed" to
    the role with the key `administrator` and to the role with the key
    `member`, which are the roles Administrator and Member that each
    organisation starts with. No other row changes: a role that an
    administrator defined does not get the power by itself.
  - `20261128051728_add_the_locale_of_an_organisation`, in the database:
    adds the language and region to the organisations. Each organisation
    that is there gets English (Australia), and no other value of a row
    changes.
  - `20261128054817_add_ruby_conversations`, in each organisation: adds
    the two tables of the conversations with the assistant and of their
    messages. Both stay empty, because no member can ask the assistant
    yet. It changes no row.
  - `20261128055500_give_administrators_the_assistant`, in each
    organisation: gives the new power "Ask Ruby, the assistant, when the
    organisation has it on" to the role with the key `administrator`,
    which is the role Administrator that each organisation starts with.
    No other row changes. The power does nothing in this version.
  - `20261128055107_add_the_strength_of_an_item`, in each organisation:
    adds a column to the items of the inventory, for the strength of a
    medication. It is empty for each item that is there. It changes no
    row.
  - `20261128060812_add_ruby_settings`, in each organisation: adds the
    table of the settings of the assistant, which keeps each version of
    its one row. It is empty after the upgrade, so the assistant is off
    in each organisation until a person there turns it on. It changes no
    row.
  - `20261128054245_install_ash_money_v6_extension`, in the database:
    adds the type of an amount of money, `money_with_currency`, to the
    schema `public`, with its functions, operators and aggregates. It is
    no extension of PostgreSQL. It changes no row.
  - `20261128054252_add_expenses`, in the database: adds the table of
    the shared expense categories, which is empty until a root user adds
    a category. It changes no row.
  - `20261128055627_add_the_currency_of_an_organisation`, in the
    database: adds the currency to the organisations. Each organisation
    that is there gets Australian dollars (`AUD`), and no other value of
    a row changes.
  - `20261128054246_add_expenses`, in each organisation: adds the tables
    of the expense categories, the expenses and their receipts, and the
    two tables of the history of the expenses and the receipts. Each is
    empty. It changes no row.
  - `20261128062000_give_roles_the_expenses`, in each organisation:
    gives the new power "Record an expense with its receipts, and change
    or withdraw their own" to the role with the key `administrator` and
    to the role with the key `member`, and the new power "Read each
    expense, approve or decline one, and record that a member was paid
    back" to the role with the key `administrator`. Those are the roles
    Administrator and Member that each organisation starts with. No
    other row changes: a role that an administrator defined gets neither
    power by itself.
  - `20261128055711_add_episodes`, in each organisation: adds the table
    of the conditions of the residents, which holds its history too, and
    a column to the journal entries, for the condition that an entry is
    about. The table is empty and the column is empty for each entry
    that is there. It changes no row.
  - `20261128065227_add_the_markings_of_a_resident`, in each
    organisation: adds a column to the residents, for the markings of a
    resident. The column is empty for each resident that is there. It
    changes no row.
  - `20261128071744_add_the_tax_name_of_an_organisation`, in the
    database: adds a column to the organisations, for the name of the
    tax that an expense can hold. It is empty for each organisation that
    is there, so no organisation records a tax until an administrator
    names one. It changes no row.
  - `20261128071742_add_the_tax_of_an_expense`, in each organisation:
    adds a column to the expenses, for the tax in the amount. It is
    empty for each expense that is there: Rescord does not work a tax
    out from an amount. It changes no row.
  - `20261128074014_add_ruby_usage`, in each organisation: adds the table
    of the use of the assistant, which holds counts of tokens and their
    price and no word of a conversation, and a column to the messages of
    the conversations. Both are empty after the upgrade, because no
    member can ask the assistant yet. It changes no row.
  - `20261128075805_add_the_paper_size_of_an_organisation`, in the
    database: adds a column to the organisations, for the paper of the
    reports. Each organisation that is there gets A4, which is the paper
    that its reports had, and no other value of a row changes.
  - `20261128080500_add_the_standard_unit_of_a_measure_kind`, in each
    organisation: adds a column to the kinds of measurement, for the
    standard unit of a kind, and fills it for a kind where the answer is
    no guess. A kind that names exactly one unit gets that unit.
    Otherwise, a kind whose measurements all have one and the same unit,
    and none without a unit, gets that unit, when the kind names no unit
    or names that one. Each other kind gets no standard unit. It changes
    no measurement: each keeps the number and the unit that the person
    recorded.
  - `20261128084020_add_the_usage_counts`, in the database: adds the table
    of the usage counts, the table of their settings and the table of the
    history of the settings. All three are empty until Rescord counts. It
    changes no row.
  - `20261128091339_transfer_files_in_a_job`, in the database: adds four
    columns to the transfers, for the files that a job copies after the
    send: their sources, how many there are, how many are copied, and why
    a transfer was not sent. It changes no row: each transfer keeps its
    state, and counts 0 files.
  - `20261128092015_add_correlation_ids`, in the database: adds three
    empty columns, `correlation_id`, `operation_id` and `causation_id`,
    to the 23 tables of the shared records with a history and of the
    histories, for the ids of the work that wrote each version
    (ADR 0101). It has no default. It adds an index on `correlation_id`
    to each of those tables, only for the rows that have one, so each
    index is empty after the upgrade. It changes no row: each version
    that is there keeps no id.
  - `20261128091913_add_correlation_ids`, in each organisation: the same
    three columns and the same index in the 61 tables of the records
    with a history and of the histories. It changes no row.
  - `20261128101612_add_comments_and_notifications`, in the database:
    adds the tables of what leaves the server with a notification: the
    settings of Web Push and ntfy, with their history, the devices of each
    person, and the topic of ntfy of each person (issue 29, ADR 0106).
    All are empty: no notification leaves the server until a root user
    turns a channel on at `/root/push`. It changes no row.
  - `20261128101606_add_comments_and_notifications`, in each
    organisation: adds the tables of the comments, with their history,
    of who follows a record, of the notifications, and of the channels
    that each person chose. All are empty. It changes no row.
  - `20261128101700_give_roles_the_comments`, in each organisation:
    gives the new power "Write a comment on a record, tell a member, and
    change or delete their own" to the role with the key
    `administrator` and to the role with the key `member`, and the new
    power "Delete any comment, and each comment of one person" to the
    role with the key `administrator`.
    These are the roles Administrator and Member that each organisation
    starts with. No other row changes: a role that an administrator
    defined does not get a power by itself.
  - `20261128120839_add_comments_on_journal_entries`, in each
    organisation: a comment and a follow can name a journal entry, as a
    fifth kind of record (issue 29, ADR 0106). It adds an empty column to
    each of the two tables, and the check that a row names one record
    counts it. Each row that is there names one record of the four, so it
    keeps to the new check. It changes no row.
  - `20261128115541_add_the_erasure_of_a_member`, in the database: the
    email of a user may be empty, and a new column `erased_at` says when
    the account was erased on request (issue 31, ADR 0105). A check holds
    that the email is empty exactly when `erased_at` is set. Each user
    that is there has an email and no `erased_at`, so the check holds for
    each row, and no row changes.
  - `20261128115535_add_the_erasure_of_a_member`, in each organisation:
    adds four empty columns to the members, for a member erased on
    request (`erased_at`, `former_number`, `held_until` and the encrypted
    `encrypted_held_email`), a unique index on `former_number`, and the
    tables of the requests to erase data and of the settings of privacy,
    with their histories. All are empty. It changes no row.
  - `20261128120000_give_administrators_the_privacy`, in each
    organisation: gives the new power "Work on the requests to erase
    data, erase a member who asked, and keep the privacy settings and
    notice" to the role with the key `administrator`, which is the role
    Administrator that each organisation starts with. No other row
    changes.
  - `20261128122901_add_the_privacy_notice`, in the database: adds the
    table of the privacy settings of the server, with its history, which
    stays empty until a root user saves them, and a column `notice_id` to
    the organisations, with a unique index. Each organisation that is
    there gets a new random id in it, the id in the link of its privacy
    notice (`/privacy/<id>`). It is not the id of the organisation, and
    no other value of a row changes.
  - The index is a plain `CREATE INDEX`, because the rehearsal refuses
    `CONCURRENTLY`. It locks each table against reads and writes until
    the migration of its organisation commits. The migrations run at the
    start, before the server answers, so no person waits on a lock, and
    the index reads each row once: on a table of 500,200 rows it took
    about 50 ms. A large organisation starts a little slower one time.
  - `20261128114550_add_ruby_message_steps`, in each organisation: adds a
    column to the messages of the conversations with Ruby, for what Ruby
    read to answer: the tool, and the records that it named. Each
    message that is there gets an empty list, and the page shows it with
    no step. It changes no other row.
  - `20261128125913_add_the_display_files`, in each organisation: adds
    an empty column `display_key` to the journal attachments and to the
    photos (issue 34). It changes no row: a job fills it after the start.
  - `20261128131500_add_the_count_estimate_of_oban_met`, in the database:
    adds the function `oban_count_estimate`, with which the new page of
    the jobs for a root user estimates how many jobs wait in a queue. It
    changes no row.
  - `20261128132658_add_the_health_results`, in the database: adds the
    table of what each sanity check found at its last run (ADR 0114). It
    is empty until the first run, an hour or less after the start. It
    changes no row.
  - `20261128142606_add_the_health_watchers`, in the database: adds the
    table of the root users who asked for an alert when a sanity check
    fails (ADR 0114). It stays empty until a root user asks at
    `/root/health`. It changes no row.
  - `20261128134238_add_the_settings_of_the_scan`, in the database: adds
    the table of the settings of the virus scan of the PDFs, with its
    history (issue 37). Both stay empty until a root user saves the
    settings at `/root/scan`, so no PDF is scanned and nothing changes
    after the upgrade. It changes no row.
  - `20261128140645_add_the_check_of_imported_files`, in the database:
    adds two empty columns to the transfers, for the check of the files of
    an import (issue 37). It changes no row.
  - `20261128140700_count_the_imported_files_as_checked`, in the
    database: sets the new `files_checked_at` to the time of the upgrade
    for each transfer that this server imported from a transfer file, so
    their files open as before. Only a new import waits for the check.
    It writes no version of the history of a transfer, and changes no
    other row.
  - `20261128141450_add_measure_kind_ranges`, in each organisation: adds
    two empty columns to the measure kinds, for the lowest and the
    highest value of a measurement of the kind (ADR 0117). It changes no
    row.
  - `20261128143308_add_ruby_member_allowance`, in each organisation:
    adds an empty column to the settings of Ruby, for the share of one
    member for a month (ADR 0117). Empty means no share, as before the
    upgrade. It changes no row.
  - `20261128145856_add_ruby_reported_at`, in each organisation: adds an
    empty column to the messages of Ruby, for the time at which a member
    sent an answer that was not right to the administrators. It changes
    no row.
  - `20261128160706_add_faults`, in the database: adds the tables of the
    faults of the server, of their samples, of their settings and of the
    history of the settings (ADR 0125). All are empty until the server
    has a fault. It changes no row.
  - `20261128161341_keyboard_shortcuts`, in the database: adds the setting
    of the keyboard shortcuts to the users (issue 40). Each user that is
    there has them on, and can turn them off on the page of their
    notifications. It changes no other value.
  - `20261128212314_add_the_terms_of_use`, in the database: adds the
    address of the terms of use to the settings of privacy of the server
    (issue 52). It is empty after the upgrade, so no page links terms
    until a root user types the address at `/root/privacy`. It changes no
    row.
  - `20261129073401_add_the_certainty_of_a_diagnosis`, in each
    organisation: adds how sure a diagnosis is, suspected, confirmed or
    ruled out, to the diagnoses and to the conditions of the residents
    (issue 44, ADR 0131). Each diagnosis and each condition that is there
    becomes confirmed, which is what a diagnosis said until now. No count
    of the conditions changes.
  - `20261129080618_add_the_course_of_a_prescription`, in each
    organisation: adds whether a prescription is a short course or
    long-term (issue 44, ADR 0132). It changes no row: each prescription
    that is there does not say.
  - `20261129083754_add_allergies`, in each organisation: adds the table
    of the allergies and the reactions of the residents, which keeps each
    version of its rows (issue 44, ADR 0133). It is empty after the
    upgrade. It changes no row.
  - `20261129125103_add_the_next_vaccination`, in each organisation: adds
    the day the next vaccination is due to the vaccinations, and the
    vaccination whose booster a task gives to the tasks (issue 44,
    ADR 0134). Both are empty after the upgrade, so no booster is due. It
    changes no row.
  - `20261129132644_add_an_index_of_the_subjects_of_a_resident`, in each
    organisation: adds an index of the subjects of the tasks by resident,
    for the block "Now" of the page of a resident (issue 43). It takes a
    lock that holds back a write of a subject while it builds, which takes
    a moment. It changes no row.
  - `20261129224922_add_task_priority`, in each organisation: adds the
    priority to the tasks and to the routines (issue 46). Each task and
    each routine that is there gets the priority normal, which is the
    value of a task before. PostgreSQL adds a column with a fixed default
    with no write of the rows, so the step is quick on a large table.
  - `20261130033314_add_task_plans`, in each organisation: adds the plans
    of care, a plan applied to a resident, and their versions, in new
    tables, and a column of a task that names the plan it came from, with
    its index (issue 46). The column is empty for each task that is there.
    It changes no row.
  - `20261130040157_add_task_reminders`, in each organisation: adds the
    reminder of a task (issue 46): how long before its time a routine and
    a task remind, when the reminder of a task was sent, and a task as
    what a notification is about, with a check that a notification names
    a comment or a task as its kind says. Each task and routine that is
    there reminds nobody, and each notification that is there names a
    comment and passes the check. It builds a small index of the tasks
    whose reminder waits, which holds back a write of a task for a
    moment. It changes no row.
  - `20261130044631_add_morning_list`, in each organisation: adds the
    hour of the morning list of a member, and the day on which Rescord
    last made it, to the choices of notifications (issue 46). Nobody gets
    a morning list until they turn it on. It changes no row.
  - `20261130081841_add_timeline_indexes`, in each organisation: adds an
    index on the entries of a resident by their time, and on the resident
    of the episodes and of the allergies, for the timeline (issue 45). It
    changes no row. Each index takes a `SHARE` lock on its table until the
    migration of the organisation commits, before the server answers, so
    the start after the upgrade takes a little longer on a large journal.
  - `20261130134623_add_saved_views`, in each organisation: adds the
    table of the saved views of the lists. It is empty until a member
    saves a view, and it changes no row.
  - `20261130140132_keep_the_name_of_a_refuge_that_left`, in the
    database: adds two empty columns to the transfers, for the name of a
    refuge that left the server (issue 50, ADR 0138). When an
    organisation is deleted, each transfer that its partner on this
    server accepted stays with the partner under that name. It changes
    no row.
  - `20261130141200_add_shifts`, in each organisation: adds the table of
    the shifts of the roster, and the table of their history (issue 47,
    ADR 0139). Both are empty after the upgrade. It changes no row.
  - `20261130141300_give_the_first_roles_the_roster`, in each
    organisation: gives the new power "Keep the roster" to the role with
    the key `administrator`, and the new power "Sign up for shifts" to the
    roles with the keys `administrator` and `member`, which are the roles
    Administrator and Member that each organisation starts with. No other
    row changes: a role that an administrator defined gets neither power
    by itself, so an administrator ticks the two powers for each such
    role that needs them.
  - `20261130141400_add_signups`, in each organisation: adds the table of
    the sign-ups of the roster, a person on one day of a shift, and the
    table of their history (issue 47, ADR 0139). Both are empty after the
    upgrade. It changes no row.
  - `20261130141500_add_shifts_to_calendar_feeds`, in each organisation:
    adds the part "Shifts" to the calendar feeds (issue 47, ADR 0139).
    Each feed that is there gets "No shifts", so it holds what it held
    before. No other value of a row changes.
  - `20261130141600_add_the_roster_notification`, in each organisation:
    adds a shift as what a notification is about, for the new
    notification "A shift that you signed up for changed" (issue 47,
    ADR 0139), with its index, and the check of what a notification is
    about with the new kind. Each notification that is there passes the
    check. It changes no row.
- After the upgrade, the new sanity check `open_courses` runs each day
  (ADR 0132). Its first run can list old prescriptions that have no last
  day and began more than 30 days ago, on `/root/health` and in "Care to
  put right" on the first page of the organisation.
  A member with the power "Correct each journal entry, and remove a
  condition" puts each one right: open the row, "Correct this entry",
  and give the last day or choose "Long-term" under "Course".
- After the upgrade, each warning, error and crash of the server is kept
  in the fault store, at `/root/faults` (ADR 0125). A root user who asked
  for the alerts of the sanity checks also gets an alert of a new fault.
  Nothing leaves the server until a root user turns on the sender in the
  format of Sentry there.
- After the upgrade, the sanity checks run by themselves each hour
  (issue 38, ADR 0114). Their first run can find faults that were there
  before the upgrade: read them at `/root/health`.
  To have them read the backups of `bin/backup`, set `RESCORD_BACKUP_DIR`
  to its directory where the server can read it.
- After the upgrade, the job of each hour deletes the conversations with
  Ruby whose newest message is older than the days that the settings of
  the assistant keep (90 when an organisation saved none), and those of a
  person who is no member any more (ADR 0069). Before, nothing deleted
  them. To see which go at the first run, run this in each schema of an
  organisation (`org_` and the id) before the upgrade: `SELECT id, last_message_at FROM ruby_conversations WHERE
  last_message_at < now() - interval '90 days';`, with the days of the
  organisation in place of 90.
- After the upgrade, a role of administrator must keep both the power
  "Define the roles, and what each one may do" and the power "Invite a
  person, give a member a role, and remove a member" (issue 38, F3).
  An organisation whose administrator role lacks the second keeps it
  until a person next saves that role: tick the second power then.
  The check `managers` at `/root/health` names each organisation where
  nobody can change the members.
- After the upgrade, a routine of a prescription makes no task after the
  last day of the prescription, though the routine says no end (issue
  38, F4). A routine from before the upgrade keeps its own last day in
  the record; the check `routine_after_prescription` lists each one, and
  the first page of the organisation shows them to the people who can
  revise a routine.
- After the upgrade, `bin/restore` and `rescord-restore` run the new
  `bin/reapply-deletions` before `bin/reapply-erasures`, which deletes
  again an organisation that was deleted after the dump (ADR 0138). With
  Docker Compose, run
  `docker compose run --rm rescord bin/reapply-deletions` after
  `docker compose run --rm backup restore` and before
  `bin/reapply-erasures` (see "Restore" in `docs/self-hosting.md`).
- After the upgrade, a member with the power "Work on the requests to
  erase data" can erase a member who asked, which takes their email
  address out of the records of the organisation (ADR 0105). An erasure
  writes a small marker to the store of the files, with ids and no
  email. After a restore of a dump that is older than an erasure,
  `bin/restore` and `rescord-restore` erase the person again by
  themselves. With Docker Compose, run
  `docker compose run --rm rescord bin/reapply-erasures` after
  `docker compose run --rm backup restore` (see "Restore" in
  `docs/self-hosting.md`). Keep the dumps for a short time, 14 days by
  default and not more than 90, so that erased data ages out of them.
- After the upgrade, a job of the images (`Rescord.Images.Workers.Complete`)
  starts each hour, by itself, and does two things (issue 34):
  - It makes a display file of each photo that is not a GIF: a WebP image
    of 1600 pixels at most, which a page opens on a phone in place of the
    photo. The store grows by about a tenth of the size of the photos.
  - It cleans each journal photo that Rescord 0.1.0 kept as it was sent,
    with its EXIF and the GPS position of the place where it was taken.
    The file is written again with no metadata, under the same key, and
    gets its thumbnail; a copy of it in a transfer to another refuge of
    the server gets the same bytes. Its size changes on the attachment,
    on each version of its photo record, and in the copy, with no new
    version and no entry in the history: the size is a fact of the file.

  It runs in batches of 50 photos, one batch at a time and two photos at a
  time at most with the uploads of people, so a server with many photos
  uses more CPU for some hours after the upgrade. A photo that it cannot
  read stays as it is, and a warning of the log gives the count each
  hour. `bin/check-files` says how many journal photos still carry their
  metadata.
- **The job cannot clean what has left the server.** A backup made before
  it ran, an older object version in a bucket with versioning, and an
  export of a transfer to another server keep the journal photos of
  0.1.0 as they were sent, with the GPS position. To be rid of them,
  delete those backups and the older object versions, with the tools of
  your store, once `bin/check-files` counts no such photo.
- Before you go back to an earlier version after this upgrade: the
  earlier version ignores the new column and opens the photo itself, and
  its `bin/check-files` reports the display files as leftovers.
- Before you go back to an earlier version after this upgrade, withdraw
  each transfer that is "Sending" or "Not sent" on the page Transfers of
  its refuge. An earlier version does not know these two states.
- After the upgrade, do not run an older version of Rescord on the
  database, not even for a moment. An older version does not know the
  three new columns: when it changes a record that the new version
  changed, its new version of the record takes the ids of the version
  before, and that one loses them, with no error. The way back stays the
  backup that you made before the upgrade.
- After the upgrade, Rescord counts how often each feature is used on the
  server, and keeps the counts in its database for its root users, at
  `/root/usage`. It sends them nowhere. A root user can turn the counting
  off there, or name an address that gets them (see "Usage counts" in
  `docs/self-hosting.md`).
- Each organisation has the paper A4 for its reports after the upgrade. An
  administrator of a rescue that prints on US Letter changes it on the
  settings page, in "Paper of the reports".
- The first start of this version rehearses the migrations before it
  changes anything, and each later upgrade does the same: it runs each
  migration in a transaction that it takes back, and migrates only when
  each one passed. So the migrations of an upgrade take about two times
  as long as before. When one fails in the rehearsal, Rescord changes
  nothing and does not start, the log names the migration and the
  organisation, and the version that you had still runs on the database,
  with no restore. `docs/self-hosting.md`, "Upgrade", has the steps. The
  backup first stays step 1.
- `RESCORD_KEY_SECRET` now encrypts also the secrets of the settings in
  the database, such as the key of a provider of the assistant. It did so
  for the private keys of the transfers already, so the rule is the same:
  keep a copy of the secret with the backups. A backup of the database
  without this secret cannot open those values.
- After the upgrade, a kind of measurement can have a standard unit, and
  the migration above gave one to each kind where the answer was no
  guess. Rescord now shows each measurement of such a kind in that unit,
  and a new measurement of the kind needs that unit or a unit that
  Rescord converts to it: a measurement with no unit, or in a unit such
  as "bag", is refused. A measurement that is there stays as it is. An
  administrator reads the standard unit of each kind on the page Lists,
  under "Measure kind", and changes it or removes it there. With no
  standard unit, a kind works as in the earlier versions.
- No new setting is needed. One new variable is optional:
  `RESCORD_KEY_SECRET_PREVIOUS` is for the time when you change
  `RESCORD_KEY_SECRET`, and a server that does not change its secret
  does not set it.
- After the upgrade, each person with the role Administrator or Member
  can make a calendar feed, which copies tasks and dates to the calendar
  service of that person. To keep that off, an administrator unticks the
  power "Subscribe to a calendar feed" on the page of the roles.
- The address of a calendar feed holds a secret token in its query. A
  reverse proxy that logs the whole address of each request then holds
  those tokens: see step 5 of the install with systemd in
  `docs/self-hosting.md`.
- Each organisation has the language and region English (Australia)
  after the upgrade, and its pages now write a time of day as `8:30 am`,
  where they wrote `08:30`, and a day as `Monday, 16 November 2026`, with
  a comma. An administrator chooses another one on the settings page:
  English (United Kingdom) has the 24 hour clock, and English (Ireland)
  has exactly the forms of the earlier versions. The exports do not
  change. A build of Rescord from its source needs no network for this:
  the data of each language and region is in the repository.
- A diagnosis that is in a journal before the upgrade starts no condition
  by itself, because the entry does not say if the condition is over. The
  page Conditions is thus empty after the upgrade. In the journal of a
  resident, each such diagnosis has a button "Track this condition", for
  a person who can write journal entries. Nothing must be done: a
  diagnosis that nobody tracks stays as it is, and is in no count.
- A line of the log has more fields than before, between the time and the
  level: the id of the user and of the organisation, and the id, the
  worker, the queue and the try of a background job. A background job
  that fails now writes a line, which is a warning while Rescord tries it
  again and an error after the last try. A tool that reads the log of
  Rescord may need its pattern changed. Two new settings are optional:
  `RESCORD_LOG_LEVEL` and `RESCORD_METRICS_PORT`.
- The role of the database that runs the migrations now makes a type,
  functions, operators and aggregates in the schema `public`, for the
  amounts of money. The owner of the database has that right, so an
  install by `docs/self-hosting.md` needs no step. A server whose role
  does not own the database gives that role `CREATE` on the schema
  `public` before the upgrade.
- Each organisation has the currency Australian dollars after the
  upgrade. An administrator of a refuge with another currency changes it
  on the settings page before the first expense: an expense keeps the
  currency that it was recorded in.
- After the upgrade, each person with the role Administrator or Member
  can record an expense with its receipts, and each administrator reads
  and decides each expense. To keep that off, an administrator unticks
  the powers of the area "Expenses" on the page of the roles.
- The receipts of the expenses are files in the store of the server,
  beside the photos and the attachments, 20 MB each at most. The backup
  of the files holds them.
- Rescord now checks `DATABASE_URL` and `RESCORD_S3_ENDPOINT` at the
  start, and stops with the name of the setting when one is not a URL
  with a host. `DATABASE_URL` takes the schemes `ecto://`, `postgres://`
  and `postgresql://`, and the endpoint takes `http://` and `https://`.
  The message never holds the value, so no password reaches the log.
  Before the upgrade, check that a password in `DATABASE_URL` writes
  each character that a URL may not hold as a `%` code, such as `%20`
  for a space and `%5E` for `^`. A URL that worked before keeps working
  when it has no such character.
- The session cookie now goes over HTTPS only (ADR 0115). Rescord in
  production already sends each request of plain HTTP to HTTPS, so no step
  is needed behind a proxy with TLS. A browser takes such a cookie on
  `http://localhost` too, except Safari: open Rescord on a machine of
  its own by its HTTPS address.
- A prescription now needs a last day on or after its first day
  (ADR 0115). A prescription from before the upgrade with a last day
  before its first one cannot be corrected until a person gives it right
  days. To find such rows, run this in each schema of an organisation
  (`org_` and the id): `SELECT entry_id FROM prescriptions WHERE ends_on <
  starts_on;`. No row changes at the upgrade.
- A new or changed email address of a user, and the address of an
  invitation, now needs one `@`, no space and 254 characters at most
  (ADR 0115). An address from before the upgrade stays as it is.
- A new measurement in a unit of mass, volume or length (such as g, kg,
  lb, mL or cm), or a correction of its value, unit or kind, is now
  refused at 0 or below (ADR 0117). A measurement from before the
  upgrade stays as it is, with its chart, and its words can still be
  corrected: nothing needs to be cleaned by hand.

### Added

- "New task" can make a task that repeats (ADR 0150). Its field "Repeats"
  starts at "Does not repeat". With a pattern chosen, the form starts a
  routine instead of planning one task, and the page says when the first
  task of the routine is. Only a member who can start routines sees the
  field. The Routines page stays as it was.
- The insight "Conditions by week" can be narrowed to a location (issue 36,
  ADR 0128): it counts the cases of the residents who lived in that
  location, or inside it, on the day that each case started. The insight
  "Stays" can be put in the order of the locations, by name, with the
  residents who have no location last, and each row then names the
  location where the resident lived at the end of the stay (today for a
  stay that goes on).
- Each member can keep a saved view of the residents list and of the
  tasks, in each organisation (issue 49, ADR 0137): the filters, the
  search, the sort and the size of a page. Nobody else reads it, a root
  user neither. The erasure of a member on request deletes their views,
  and an export of the organisation leaves them out.
- "My view" above the residents list and the tasks saves the filters of
  the page as the member's view, says what it holds, and removes it
  (issue 49, ADR 0137). The list opens with the view when the member
  comes from the menu or from a link with no filter, and says "This is
  your view." with a link to the whole list. An address with a filter
  stays as it is, and the tasks keep their day.
- The residents list has a box on each row and a bar of the chosen
  residents, for a member who can put a resident in a group or move it
  (issue 49, ADR 0137). "Put in a group" puts each chosen resident in an
  open group, and leaves one that is in it already: "Put 2 residents in
  Litter 4. 1 was in it already." "Move" moves each chosen resident to a
  location, now or at a time that a person gives; a resident that lived
  with its group gets a place of its own, and the group stays where it
  is. Each is one piece of work: when one resident is refused, none
  changes, and the message names it.
- The morning list (issue 46, ADR 0143): a person can turn it on in "The
  morning list" on the page of notifications, with the hour, in the time
  zone of the organisation, and the devices and ntfy where it also goes.
  Once a day at that hour, when the first page has something for them, they
  get one notification "Your morning list is ready." that opens the first
  page, which marks it as read. It holds no count, says nothing on a day
  when nothing needs them, and is off for everybody at first. A job at 5
  past each hour makes the lists.
- A task and a routine can be urgent (issue 46, ADR 0140): a tick box
  "Urgent" on the form of a new task and of a routine. An urgent task
  comes before the other tasks of its day on the page of the tasks, the
  first page, the block Now of a resident and the task sheet, and shows
  "Urgent" beside its title. The tasks page has a filter of the
  priority, and a calendar feed starts an urgent task with "Urgent:" and
  gives it the highest priority. Each task and routine that is there is
  normal.
- A task can remind its members (issue 46, ADR 0142): "Remind" on the
  form of a new task, of a routine and of a step of a plan, at its time,
  15 minutes, an hour or a day before. Each member whom the task is for
  gets one notification, in the app and on the devices and ntfy that they
  chose for "The reminder of a task of mine" on the page of
  notifications. A task for anybody reminds whoever is on a shift of the
  roster at its time (issue 47). A job each 5
  minutes sends the reminders, and a task more than 15 minutes past its
  time when the job runs sends none, so a server that was stopped for
  longer does not send old ones. A change of the time of a task makes it
  remind again. The push says only "A task of yours is due soon."
- Plans of care (issue 46, ADR 0141): a course of tasks with a known
  shape, such as the vaccines of a kitten or the checks after a surgery,
  at `/o/<short name>/plans`, linked from the page of the tasks. Each
  step is a task a number of days after day 0, at a time, on one day or
  on several days in a row. A member applies a plan to a resident in the
  new section "Plans of care" of its page, which makes each task at once,
  and stops it there, which cancels the tasks that are still ahead. A
  later change of a plan changes no plan that a member applied. The
  members whose role has the power to keep the routines keep the plans,
  and each member who plans tasks applies one.
- For a person who changes Rescord: the quick checks of a push
  (ADR 0144). `scripts/check-before-push.sh` checks the format, the
  compile with no warning, the dependencies that nothing uses, the
  migrations that the resources need (`mix check.push`), the messages of
  the commits, the upgrade notes and the scan for secrets, and stops a
  push to `main` while CI on `main` is red. `scripts/install-hooks.sh`
  makes it the hook `pre-push` of Git, beside the two hooks that the
  devenv shell had, and the devenv shell runs it. The advisories of Hex
  are a job of CI of their own, "Advisories of the dependencies", so a new
  advisory no longer shows as a fault of the format. The release holds
  none of it: an operator has nothing to do.
- The page of a resident starts with "Now" (issue 43, ADR 0136): its
  allergies, its tasks of today and the overdue ones, with those of its
  groups and of where it lives marked "For Goat herd" or "For Barn", the
  medication that runs today and whether it was given, its open
  conditions, and its temperament and markings. Done marks a task done
  there. The block shows what another member changes, with no reload.
  Photos and Expenses moved from the header to the links of the journal.
- The page of a task that gives a dose shows the dose, when it was given
  and by whom, and the allergies, newest weight, temperament, markings
  and open conditions of the resident (issue 43, ADR 0136). Done and Take
  are on the page too, and a dose that another member gives shows with no
  reload.
- The page of a resident has a row "Add a record" for a member who writes
  in the journal (issue 43, ADR 0136): write a note, record a weight, a
  dose while a prescription runs, or a diagnosis, each opening its form.
  The form of a dose chooses the prescription when one alone runs, and
  the empty journal and conditions link to their first record.
- The page of a resident that is expected, or that came in the last 30
  days, lists what is left of its intake (issue 43, ADR 0136): a place in
  the housing, an identifier when others of its species have one, its
  first weight, a photo, an examination and its routines. Each line links
  to its form, and goes when its record is there. A member sees only the
  lines that their role can do.
- In the measurement forms of the page of the measurements and of the
  journal, the hint of Value gives the newest value of the chosen kind,
  such as "Last: 610 g, 3 days ago.", and, when the unit is not the
  standard unit of the kind, the typed value in it: "4.2 kg is 4,200 g."
  (issue 43, ADR 0136). Nothing is filled in. The form of a group says
  "Last:" in place of "Newest:" for each resident.
- A dry run of the deletion of an organisation (issue 50, ADR 0138):
  `bin/delete-organisation wattle-creek --as root@example.org`
  (`rescord-delete-organisation` on NixOS) prints what a deletion would
  take, and changes nothing: the rows of each table of the organisation,
  its members and the accounts that would go with it, the rows of the
  shared tables that would go and stay, its files and their size, its
  jobs, and its partners. It prints counts and no name of a person or a
  resident, and ends with a code that a deletion will need. Only a root
  user of the server can run it. This version deletes nothing yet.
- The export before the deletion of an organisation (issue 50,
  ADR 0138): `bin/delete-organisation` with `--delete` and the code of
  the dry run writes the export of the data as of today, the ZIP of
  ADR 0054, and a copy of each file of the organisation into the empty
  or new directory of `--export-to`, each file readable by its owner
  alone. `--no-export` leaves it out. An export that fails stops the
  command. This version stops after the export, and deletes nothing yet.
- The deletion of an organisation from the database (issue 50,
  ADR 0138): after the export, `bin/delete-organisation` takes the
  organisation out in one transaction. It refuses while a job of the
  organisation runs, or when the data changed after the dry run. It
  drops the schema of the organisation and deletes its jobs, its
  partnerships, its partners on other servers, its keys of the
  transfers, the samples of its faults, its history and its row. A
  transfer that a partner on this server accepted stays with that
  partner, with the name of the refuge that left. The account of each
  person who was a member there alone, and is no root user, is erased as
  an erasure on request erases one (ADR 0105); each other account stays,
  and nobody gets an email.
- The deletion of the files of an organisation (issue 50, ADR 0138):
  after the commit, `bin/delete-organisation` writes a marker
  `<id>/deleted` to the store, with the id, the day and the id of the
  root user and no name, and deletes each other file under the id of
  the organisation. A copy that a partner keeps of a transfer is under
  the id of the partner, and stays. A second run with the id in place of
  the short name finishes a run that stopped. `bin/check-files` counts
  the marker as a file that a record names.
- The deletion of an organisation in the backups (issue 50, ADR 0138):
  with `RESCORD_BACKUP_DIR` set and writable, `bin/delete-organisation`
  deletes `files/<id>/` of the backup directory, and otherwise prints its
  path; the NixOS module sets it for `rescord-delete-organisation`. The
  command says that each dump from before holds the organisation until
  it is older than `RESCORD_BACKUP_KEEP_DAYS`, and what Rescord cannot
  reach. A new command, `bin/reapply-deletions`
  (`rescord-reapply-deletions` on NixOS), deletes again each organisation
  whose marker is in the store and whose row a restored dump holds, with
  its files. `docs/self-hosting.md` has "Delete an organisation", and its
  sample refuge is deleted with the command.
- The roster has shifts (issue 47, ADR 0139): a time at which volunteers
  come, such as the morning feed, on the days of a pattern as a routine
  has, with a start and an end time, a location in words, and the number
  of people it needs. A shift whose end time is before its start time
  ends on the next day. A member whose role has the new power "Keep the
  roster" adds, changes and removes the shifts at `roster/shifts`, which
  each member reads.
- The roster has a page, `roster` (issue 47, ADR 0139): one week, day
  after day, with each occurrence of each shift, how many people are on
  ("1 of 2") and who, by email. The week is in the address. A member
  whose role has the new power "Sign up for shifts" signs up for one day
  or for the same day of 4, 8 or 12 weeks, up to 26 weeks ahead, and
  says "Can't come" before the shift starts. A member who keeps the
  roster puts a member on and takes one off. A change of a shift takes
  each person off a day that it no longer has, and a member who leaves
  the organisation comes off each shift that has not started; the past
  ones stay. The page of the tasks and the first page link to it.
- "My shift" is a choice of the filter Who of the page of the tasks
  (issue 47, ADR 0139): the tasks given to the person, and the tasks for
  anybody due within one of their shifts of that day. A person on a
  shift now, or whose shift starts within the hour, reads which one at
  the top of the first page, with a link to those tasks. The first page
  has a new part, "Shifts with too few people": each shift of the next 7
  days that has fewer people than it needs, the ones with nobody first,
  each with a link to its day on the roster.
- A calendar feed can hold the shifts of the roster (issue 47,
  ADR 0139): "The shifts that I signed up for", or "Each shift, with how
  many are on". Each is an event with its start and its end, which says
  how many people are on and never who. A feed has no shifts at first,
  and a feed that is there keeps what it holds.
- The reminder of a task for anybody goes to whoever is on (issue 47,
  ADR 0139, ADR 0142): each member on a shift of the roster at the time
  of the task, and nobody when nobody is on.
- A new notification, "A shift that you signed up for changed" (issue 47,
  ADR 0139): a person gets it when a change of a shift takes them off a
  day, moves the times of a day they are on, or removes the shift. It
  links to the roster, which marks it as read, and has its own row in
  "What goes where".
- The record of a resident and its cage card have a health summary
  (issue 44, ADR 0135): the ongoing conditions, the medication of the
  day, the allergies and the newest vaccination of each vaccine, each
  list "None known." when it is empty. The cage card shows the allergies
  as an alert under the name, framed in red when one is severe.
- A vaccination can say when the next one is due (issue 44, ADR 0134).
  "Plan the booster" on the vaccination plans a task, and the member who
  completes it writes the vaccination to the journal. From its day, a
  booster that no later vaccination with the same vaccine answers, and
  that no task names, is a row of Tasks on the first page. The form of a
  vaccination offers the vaccines of the earlier ones, so that the names
  match.
- A resident has allergies and reactions (issue 44, ADR 0133): what it
  reacts to, the kind, the reaction, whether it is severe, how sure, and
  the day of the last one, in a section of the page of the resident. Each
  allergy that is not ruled out shows where a person gives medication: the
  journal form of a prescription, a vaccination or a dose, the page and
  the row of a medication task, and the dose calculator. A warning shows
  when a word of an allergy is in the name of the medication; it says that
  it compares words only. The timeline, the assistant, a transfer copy and
  the export have the allergies.
- A prescription says whether it is a short course or long-term, with no
  planned last day (issue 44, ADR 0132). The journal, the medication
  chart and a transfer copy say it, and a correction of a prescription
  can give its last day. A new sanity check, `open_courses`, lists in
  "Care to put right" each short or unsaid course with no last day that
  began more than 30 days ago.
- A diagnosis says how sure it is: suspected, confirmed or ruled out
  (issue 44, ADR 0131). A suspected condition says so on the page of the
  resident and in the journal, and its card has "Confirm" and "Rule out",
  which open a diagnosis with the condition filled in, so the journal
  says why. A ruled-out condition ends on the day of the entry and stays
  as history; no count of the conditions counts it. The page Conditions
  filters on how sure a condition is, and a transfer copy carries it.
- What a person typed survives a lost connection (issue 48, ADR 0130):
  each form keeps its words when a phone drops the signal or a new
  version starts, also a form in a row of a table, such as the reason to
  skip a task. A form that was sent when the connection dropped says so,
  so a person looks before sending it again. The words live in the memory
  of the tab only: a reload or a closed tab ends them.
- The page asks before a link leaves words that a person did not send:
  "Stay on the page" or "Leave without sending it" (issue 48).
- A sample refuge to try Rescord (issue 51): `bin/seed demo you@example.org`
  (`docker compose exec rescord bin/seed demo you@example.org` with
  Compose, `rescord-seed` on NixOS) plants an organisation with made-up
  records and a history of some weeks, with the address as its
  administrator. It is a command and not a migration, so a server gets the
  sample only when somebody runs it, and it refuses a short name that an
  organisation has already. `docs/self-hosting.md`, "Try Rescord with a
  sample refuge", says more. For development, `mix setup` plants it as
  `wattle-creek` with `admin@example.org` and a root user
  `root@example.org`, and `mix rescord.seed` plants another.
- Each release has a software bill of materials and an attestation of the
  workflow that built it (issue 52). The image holds an SBOM and the
  provenance of its build for each architecture, and each tarball has an
  SBOM in CycloneDX beside it, `rescord-linux-<arch>.cdx.json`, which
  `SHA256SUMS` lists. `gh attestation verify` checks a tarball or the
  image: `docs/self-hosting.md`, "The releases", says how.
- The sign-in page and the footer of each page link the privacy notice of
  the server, and its terms of use when a root user gives their address at
  `/root/privacy` (issue 52). Rescord writes no terms: the address is one
  that the operator keeps. The email of an invitation links the privacy
  notice of the organisation, in both its parts, also while that notice
  is not finished, which then says so.
- `SECURITY.md` says how to report a security hole in private, with
  "Report a vulnerability" on the Security tab of the repository, what to
  send and never to send, what happens to a report, and what is out of
  scope, such as a server that somebody else runs (issue 52). One
  maintainer reads the reports, with no promise of a time for a reply.
  The forms of a new issue ask for the version and the install, and for a
  tick that the report holds no data of a real person or animal.
- Faults (ADR 0125, issue 42). Each warning and error that the code
  reports, and each process that crashes, is a fault that goes to each
  reporter that a root user turns on at `/root/faults`. A fault holds the
  place in the code, the kind and the safe reason of the error, the
  frames with no value of a variable, the ids of the organisation and the
  request, and the route template of the request or page, such as
  `/o/:organisation/residents/:id`: never its path or query string.
  Reporting is pluggable (`Rescord.Faults.Reporter`, `docs/faults.md`),
  and two reporters ship:
  - the fault store, on by default: one row for each place and kind, with
    a count and the last 5 times, resolve and mute, and an alert to the
    root users who watch the server when a fault is new or comes back;
  - a sender in the format of Sentry, off by default, for Sentry,
    GlitchTip or another receiver of the envelope, with its DSN encrypted
    and a button that sends a test. `docs/self-hosting.md` names it in
    "What leaves the server".
- The log has the field `route`, the template of the route of a request
  or a page (ADR 0125).
- Keyboard shortcuts (ADR 0129, issue 40): `?` shows the list, `/` goes to the
  search, `n` opens the form of a new record, `g` then a letter goes to a part
  of the organisation, and `[` and `]` go to the day before and after on the
  tasks, and to the week before and after on the roster. Escape closes an open
  form. The letters work only outside a field,
  each control that has one says it to a screen reader, and each person can
  turn them off on the page of their notifications. The list is in a dialog
  (button "Keyboard shortcuts" in the footer) and in the accessibility statement.
- An organisation can give each member a share of Ruby for a month, on
  the settings page of Ruby: "Share of one member for a month, in US
  dollars" (ADR 0117, issue 41). A member who has used their share is
  refused with "You have used your share of Ruby for this month", and the
  others still ask, so one member, or a script with their session, cannot
  use the allowance of everybody. The share is the same for each member,
  empty by default, and the page counts the members who have used it,
  with no name and no cost of a person. The run after a member confirms a
  proposal is never refused for it.
- The page of the measurements of a group has a form "Record for the group":
  one kind, one unit and one time, and a value and a note for each member
  in care, saved together or not at all (ADR 0127, issue 39). The form opens
  on the first value, and opens again after a save with the same kind and
  unit. Weighing a litter of four takes about 20 keys and no page change.
- The tasks of a day have a checkbox on each due task, and two buttons:
  "Mark the chosen done" and "Take the chosen" (ADR 0127, issue 39). Each
  checkbox says which task it chooses.
- An administrator can give a kind of measurement with a standard unit a
  range, on the page Lists, under "Measure kind": the lowest and the
  highest value, in the standard unit (ADR 0117, issue 41). A measurement
  outside the range is refused in any unit that converts to it, so a
  weight typed in kg for g does not reach the journal or the chart. A new
  standard unit converts the range, or takes it away when the two units
  measure different things. With no range, a kind works as before.
- The page of the reports starts with "Insights", charts of the records
  on the screen (issue 36, ADR 0116). The first is "Care, day by day": a
  square for each day of the last 26 weeks, stronger in colour for a
  larger share of the tasks of the day done by their time or within an
  hour after it, with a dot on a day with a task skipped or overdue, and
  the tasks of each day of the next two weeks. A kind of task narrows
  both, and a press on a day says its counts with a link to its tasks.
  Each member can open it. It counts the tasks of the refuge, and never
  the work of one person.
- The second insight, "Residents in care" (issue 36, ADR 0118): the
  residents in care at the end of each day of the last year as a line,
  with a dashed line at the room that the capacities of the locations
  give, the arrivals and departures of each week as bars above and below
  a line, the counts of each week as a table, and four figures: in care
  today, the arrivals and the departures of the year, and the days on
  which the refuge had more residents than room. A species narrows them.
  Each member can open it.
- The third insight, "Conditions by week" (issue 36, ADR 0119): a table
  with a row for each condition and a column for each of the last 12
  weeks, with the new cases of the week, stronger in colour for more, the
  cases that go on now, and the totals. Each member can open it.
- The fourth insight, "When the care is done" (issue 36, ADR 0120): a
  punch card of the tasks done in each hour of each day of the week over
  the last 12 weeks, with a dot as large as the tasks, and for each hour
  the share of the tasks due in it that were done more than an hour late.
  It counts the tasks of the refuge, and never the work of a person. Each
  member can open it.
- The fifth insight, "Stays" (issue 36, ADR 0121): a bar for each
  resident in care on a day of the last 12 months, from the arrival to
  the departure, or dashed to today for a stay that goes on, with the name
  as a link and how the stay began, its days and how it ended. A species
  narrows it, and the rows come in the order of the arrivals or of the
  lengths. Each member can open it.
- The sixth insight, "Medication courses" (issue 36, ADR 0122): a bar for
  each course of medication that runs in the two weeks before today and
  the week after, with a tick for each dose given, a ring for each dose
  that a task asked for and that was skipped or is overdue, and a line at
  now. Each course links to its prescription in the journal. Each member
  can open it.
- The seventh insight, "Stock and days left" (issue 36, ADR 0123): a bar
  for each item that was used or discarded in the last 30 days, from today
  to the day when its stock that has not expired runs out at that rate,
  the soonest first. The page of an item has a new section "Stock over
  time": the level at the end of each day of the last 90 days, the
  forecast to the day when it runs out, the reorder level, and the expiry
  of each lot with stock.
- The eighth insight, "Lengths of stay" (issue 36, ADR 0124): for each way
  of arrival with 10 residents or more, a step line of the share of its
  residents still in care on each day after they arrived, which counts a
  resident still in care up to today (the method of Kaplan and Meier), with
  a line at a half. Tables give the day by which a quarter, a half and
  three quarters of each way of arrival had left, and how the stays ended.
  Each member can open it.
- The ninth insight, "Where the money goes" (issue 36, ADR 0126): for each
  currency, a tree map of the expenses that are approved or paid back in
  the last 3, 6, 12 or 24 months, a numbered box for each category as large
  as its share, with a box inside it for each of its five residents with the
  most. The words give the sum and the spending a resident a day, and tables
  give each category and the ten residents with the most. Only a member
  whose role manages the expenses can open it.
- The tenth insight, "The story of a resident" (issue 36, ADR 0128): on the
  page of a resident, "Open the story" shows lanes on one time line from its
  arrival to today: a bar for each time in a location, with its group or on
  its own, each condition, each course of medication with its doses, and a
  dot for each journal entry, with each measurement as a line chart of the
  same days below.
- Sanity checks (issue 38, ADR 0114): a job runs checks of the data and of
  the server each hour, in transactions that cannot write, and keeps what
  each found: a level, a count and some ids, never a value of a row. A
  root user reads them at `/root/health`, `/root` has a line for them,
  `bin/check` fails when one fails or when they stopped running, and the
  metric `rescord.health.level` gives the level of each. The first checks
  are of the server: the vault, secrets that a setting says are set and
  are not, organisations where nobody can manage the members, a server
  with no root user, stuck and failed jobs, hourly jobs that stopped,
  migrations that have not run, and the clock of the server against the
  clock of the database.
  The checks of the care run in each organisation: routines whose tasks
  run out, or that outlive their prescription, medication tasks whose
  prescription is gone or that are more than 12 hours late, replies of
  Ruby that stopped, and conversations kept after their days. The first
  page of an organisation has a part "Care to put right",
  which runs the checks of the routines and of the doses when it opens,
  for the people who can put them right.
  A root user can ask at `/root/health` for an alert by Web Push or ntfy
  when a check fails, and sets up a device or a topic on the same page.
  An alert says only that a check found a fault, with a link to
  `/root/health`, when a check starts to fail and again each day that it
  still fails.
  More checks look for files that are missing, differ in size or have no
  record (each week), keys of another organisation, journal photos that
  still carry their metadata, residents who left and are still in care
  (also on the first page), two tasks of a routine for one time, history
  with no ids of its work, usage counts that did not go, notifications
  that did not leave or stay too long, stuck transfers, and old or
  missing backups where `RESCORD_BACKUP_DIR` names their directory.
- A virus scan of the PDFs, with clamd, which a root user turns on at
  `/root/scan` with the address of clamd: `host:port` or the path of a
  Unix socket. Then each PDF of a journal entry or of an expense goes to
  clamd before Rescord keeps it. A file that clamd finds harmful is
  refused, and so is each PDF while clamd does not answer. A photo is not
  scanned, since Rescord writes it again from its pixels. clamd is not in
  the image: `docs/self-hosting.md` shows how to run it beside Rescord.
  `bin/check` says whether the scan is on and clamd answers, and the
  metrics count the scans (issue 37, ADR 0113).
- `bin/check` names the version of libvips that reads the photos, and the
  colophon shows it to a person who is signed in, so an operator can
  compare it with an advisory. A weekly workflow of the repository,
  `libvips.yml`, reports when Hex has a newer `vix` or `image`, which can
  bring a fix of libvips (issue 37, ADR 0113).
- A photo of a resident and a photo of the journal open as a display file
  of 1600 pixels at most, a WebP image of a few hundred kilobytes, in
  place of the photo of up to 4096 pixels, which costs a phone a few
  megabytes of its data. The card of a photo has a link "Full size" to the
  photo itself, and the cage card prints the profile picture from the
  display file, which is sharper on paper than the thumbnail (issue 34).
- A root user watches the background jobs of the server at `/root/oban`,
  with Oban Web: the jobs that wait, run, failed or were cancelled, with
  their errors, and the queues. The root page links to it. A root user
  can cancel or retry a job and pause or resume a queue, and nothing
  else: no delete, no new job, and no change to a queue, a cron entry or
  a pruner rule. No member and no administrator of an organisation can
  open it (ADR 0110).
- The members page lists the former members, with the day each one left
  and a button "Invite again", and asks before it removes a member. The
  records of a member who was removed stay theirs: each page names them
  "email (former member)", and the work of a root user who is not a
  member says "Rescord operator". `members.csv` of the export has the
  former members too, with the new column `former?` (ADR 0105).
- The erasure of a member on request (issue 31, ADR 0105). An erasure
  makes the person "Former member N" on each record of the organisation,
  removes them first if they are a member, deletes their conversations
  with Ruby, their notifications and follows, and, unless the person who
  erases keeps them, their comments, and renames their calendar feeds.
  An expense younger than the money period of the organisation, 7 years
  at first, keeps their email, encrypted, for the pages of the expenses,
  and a job lets it go at the end. With no membership left, the account
  goes too: its email, also in its history, its sessions, its devices and
  each job that names the email. Each erasure starts from a request,
  which is due one month after it arrived and keeps what was kept and
  why, and the person gets an email that says so, unless they asked by
  letter. A daily job deletes the closed requests after 3 years, and can
  pseudonymise each former member after a number of months. The new
  power "Work on the requests to erase data" is the role Administrator
  at first, and only a root user erases a member who can change the
  members. `bin/reapply-erasures` erases again after a restore. The page
  Privacy of an organisation (`/o/<short name>/privacy`, linked from the
  members page) lets a member ask for the erasure of their data and see
  their requests, and lets a person with the power record a request that
  came another way, erase, extend, refuse or withdraw it, and keep the
  settings. The members page links each member who can be erased to it,
  and the first page lists the requests that wait. `/root/privacy` lets
  a root user keep what the notices say about the server, and erase a
  whole account on request, which closes a request in each organisation
  of the person.
- Privacy notices (ADR 0105). `/privacy` is the notice of the server, and
  `/privacy/<notice id>` the notice of an organisation, both public. The
  notice id is random and only for that link, so the link names no
  organisation, and a new one makes the old link stop working. A notice
  says which blanks are missing until the operator and the organisation
  fill them in.
- Comments and notifications (issue 29, ADR 0106). A member writes a
  comment on a resident, a task, an expense, a transfer or a journal
  entry, with bold, italics, lists and links, and ticks the members to
  tell. The writer and each person told follow the record, and each
  follower gets a notification: on the new page Notifications, behind
  the bell of the site bar, and, when the server has it on, on their
  devices with Web Push and on a topic of ntfy. A notification that leaves the server
  names only the organisation and the kind of news: no resident, no
  person and no word of a comment. A comment on an expense is read only
  by the people who read the expense. A task has a page of its own now,
  with its comments.
- Rescord can be installed as a web app: it has a manifest and a service
  worker. An iPhone or an iPad with iOS 16.4 or later shows the
  notifications of Rescord once it is on the Home Screen.
- The page `/root/push` sets what leaves the server with a notification:
  the keys of Web Push, which Rescord makes and keeps encrypted, the
  contact for the push services, the server of ntfy and its access
  token. Each channel is off until a root user turns it on.
- A transfer of a resident with photos or PDFs to a partner on this
  server shows "Sending" and how many files are there, such as "120 of
  300 files", while its files go to the partner. When a file does not
  arrive, it shows "Not sent" and why, with the new button "Send again"
  beside "Withdraw". A transfer that is sending or not sent can be
  withdrawn too. A transfer whose copy stopped when the server stopped,
  and did not start again, is "Not sent" within an hour after the
  2 hours that Oban waits for such a job (ADR 0100).
- For a person who changes Rescord: mutation testing with muex (ADR 0104).
  `mix test.mutation` and the new workflow "Mutation testing" make copies
  of the code with one small change each, and report each change that no
  test notices. The workflow runs each Monday on the lines that changed
  since the last release, and by hand. It never makes a check fail, and the
  release holds none of it: an operator has nothing to do.
- For a person who changes Rescord: the package `laser_beam_tia` (test impact
  analysis for ExUnit, `mix test.tia`) is a new dependency, for the `dev` and
  `test` environments only. Nothing uses it yet, and the release holds none of
  it: an operator has nothing to do.
- Usage counts (ADR 0098): Rescord counts, for each day, how often each
  feature of the server is used: the pages that open, the actions that
  people run and the files that it sends, with no person, organisation or
  record in a count. A root user reads them on the new page `/root/usage`,
  and chooses there whether the counts stay on the server (the default),
  go each day to one address as OpenTelemetry metrics (OTLP, JSON over
  HTTP) or as a plain JSON document, or are not counted at all. The page
  shows the exact document before anything is sent, and has "Send a
  test". The metrics endpoint has the counter `rescord_usage_count` too.
  `bin/check` says what the server does with them.
- A kind of measurement, such as the weight, can have a standard unit,
  which an administrator chooses on the page Lists. Rescord then shows
  each measurement of that kind in that unit: in the charts and their
  tables, in the journal, in the timeline, on the cage card and in the
  record of a resident. A person can still record another unit that
  Rescord converts, such as kg for the standard unit g, and the journal
  keeps what the person recorded and says it: "610 g (recorded as
  0.61 kg)". The forms choose the standard unit when a person chooses
  what was measured (ADR 0094).
- The file `measurements.csv` of the export has two new columns at its
  end, `standard_value` and `standard_unit`: the measurement in the
  standard unit of its kind, with no rounding. The columns `value` and
  `unit_id` stay as the person recorded them (ADR 0094).
- Rescord now has a colophon, at `/colophon`: what Rescord is, its
  licence, what it is built with and what leaves the server. An
  accessibility statement, at `/accessibility`, says what does not work
  yet, what Rescord does and what the keyboard shortcuts are. Each page
  now ends with a footer that links to both and to the source code. A
  person who is signed in also reads the version of Rescord there
  (ADR 0090, ADR 0149).
- The page of an error, such as an address that Rescord does not have,
  is now a page of Rescord: it has the look of the site, a heading, words
  that say what to do, and a link to the first page. Before, it was the
  two words "Not Found" (ADR 0090).
- The new command `bin/check-files` (`rescord-check-files` on NixOS)
  compares the files of the store with the records of the database
  (ADR 0091). An upload or a transfer that fails after it put a file in
  the store leaves that file there, and no record names it. Until now
  nothing counted those leftovers. The command says how many files a
  record names, how many are leftovers and how much space they take, and
  it names each file that a record names and that the store does not
  have, with the kind of the record, its id and its organisation. It
  changes nothing: it deletes no file. It exits with 1 when a file is
  missing, and with 0 for leftovers alone. `docs/self-hosting.md` has
  the section "Check the files".
- Rescord now records the conditions that a resident has, such as
  bumblefoot or a respiratory infection, each with its first day, its last
  day when it is over, a mark for a chronic condition and a note
  (ADR 0083). A journal entry of the kind diagnosis starts a condition, or
  joins the one that the resident has now. A member marks a condition as
  resolved, opens it again, or changes it, and an administrator removes
  one that was a mistake.
- A journal entry can say which condition of the resident it is about.
  The journal of a resident has a link for each condition, which shows
  the entries about it, and the page of a resident shows what the
  resident has now. The timeline says when a condition was resolved.
- The new page Conditions, from the list of the residents, counts what
  the residents in care have now, by condition and by where they live,
  and how many conditions started in each of the last 3, 6, 12 or 24
  months. It lists each condition of each resident, with a search and
  filters by condition, state and first day.
- The copy of a resident in a transfer now holds the conditions of the
  resident, and the export of the data has the file `episodes.csv` and the
  column `episode_id` in `journal_entries.csv`.
- A start rehearses an upgrade before it changes anything (ADR 0081).
  Until now a migration that failed on the data of one organisation left
  the server half migrated, and only a backup went back. Now each
  migration that has not run, of the database and of each organisation,
  first runs in a transaction that Rescord takes back. When each one
  passed, the migrations run. When one failed, nothing is changed, and
  the log says which migration failed in which organisation, with the
  message of PostgreSQL and without the values of a row.
  `bin/migrate --rehearse` rehearses and changes nothing, to try a new
  version before the day of the upgrade, and `bin/migrate --no-rehearsal`
  is for a release whose upgrade notes ask for it. The NixOS module
  installs `rescord-migrate`.
- A resident has a page "Measurements", which shows each kind of
  measurement over time: the newest value, its change from the one
  before, a chart, and each value in a table. A member chooses the last
  30 days, 90 days, a year, or each measurement, presses a point of a
  chart to read it, and records a new measurement on the same page. A
  measurement in another unit that Rescord knows, such as kg beside g, is
  in the same chart. The page says how many measurements are not in a
  chart because their unit does not convert (ADR 0080).
- A group has a page "Measurements", with one kind of measurement for
  each member, such as the weights of a litter: a small chart for each
  member, on one scale, with the others behind it.
- The page of a resident shows a small chart and the change beside the
  newest value of each kind of measurement.
- The charts are drawn by the server, with no script and no service of
  another host. Each chart has a description for a screen reader, and its
  values as a table.
- An assistant with the code name Ruby (ADR 0069), which a member asks
  about the records of the rescue. Rescord sends nothing to any service
  until a root user adds a provider: then the one small question of the
  button "Test", with no record of a rescue in it, and the questions of
  the members of an organisation that turned Ruby on.
- A root user has a new page, `/root/ruby`, with the providers of the
  assistant: Anthropic, Amazon Bedrock, Ollama, or a server that speaks
  the chat API of OpenAI. A provider has a name, a model, a key and
  limits. Rescord keeps the key encrypted, and no page shows it again:
  only its last four characters and the day that it was set. The history
  of a provider holds each change, without the key. The assistant reads no
  variable of the environment.
- An organisation has a new page, "The settings of Ruby", which the
  settings page links to for a person whose role has the power "Change
  the settings of the organisation". It shows, in a sentence, where the
  records of a question would go with the service that the server
  offers, and has the switch that turns Ruby on for the organisation,
  the allowance of a month in US dollars and the days that a
  conversation is kept. Who turns Ruby on agrees to that place, and
  Rescord keeps the sentence and the time. When a root user changes the
  address or the region of a provider, or the inference profile of a
  model of Amazon Bedrock (such as `au.` to `global.`), which decides
  where a request runs, or stops offering it, Ruby is off
  for each organisation that agreed to the old place, until a person
  there reads the new one and agrees. A server with no offered provider
  shows no switch. The allowance counts the cost of each answer.
- The page of a provider, for a root user, now says how many
  organisations have Ruby on with it.
- The page of the roles has a new area, "Assistant", with one power: "Ask
  Ruby, the assistant, when the organisation has it on". The role
  Administrator has it after the upgrade.
- A member whose role has the power "Ask Ruby" asks Ruby on a new page,
  `/o/<organisation>/ruby`, while the organisation has Ruby on. The page
  offers a few things to ask, keeps the conversations of the member, and
  shows the words of the answer as they arrive, with a button Stop. Ruby
  reads only what the member can read, and records nothing. For anybody
  else, or while Ruby is off, the address is a page that is not there.
- While Ruby reads to answer, the page of Ruby shows each step, such as
  "Looks at the stock", and what it found. An answer keeps its steps in
  a section that opens, "What Ruby read", and shows a card for each
  record that the answer names, which goes to the page of the record.
  A link in the words of Ruby goes only to a record that Ruby read in
  that conversation: each other link is plain words.
- When Ruby cannot answer, the page of Ruby says why in plain words, in
  the place of the answer, says whether anything was recorded, and offers
  the way on: "Try again" where a second try can go better, "Ask for the
  rest" for an answer that was cut short, a new conversation, or, for a
  person who sets Ruby up, the settings. A conversation in which the
  service refused to answer takes no more messages.
- A member who can ask Ruby finds it in the bar at the top of each page
  of the organisation, and first on its first page ("Ask Ruby"). The page
  of a resident and of an item of the inventory, and the tasks of a day,
  have a button "Ask Ruby". From a resident or an item, the conversation
  is about that record: the page of Ruby names it, with a link back, and
  offers things to ask about it, and Ruby knows which record the member
  means. A person who cannot ask Ruby sees none of these links.
- A member finds their conversations with Ruby on a new page, "Your
  conversations" (`/o/<organisation>/ruby/conversations`), the newest
  first, with a search in their names, and each with the record that it
  is about and how many messages it holds. The page says that the
  administrators can read what a member asks Ruby and how many days a
  conversation stays. A member gives a conversation a new name, removes
  one, or removes all of theirs. Each hour a job deletes the
  conversations past the days of the settings and those of a person who
  is no member any more, and ends a reply that lost its job, so that its
  conversation takes the next message.
- The settings of Ruby show the use of the month to a person who can
  change them: how much of the allowance went, with words from 80% on,
  and the replies and the cost of each member, in US dollars and "about",
  since the bill of the service can differ a little. The counts hold no
  word of any conversation, and a member who left stays in them. The
  events of ReqLLM now hold no request and no answer by configuration
  (`config :req_llm, telemetry: [payloads: :none]`), as before by default.
- Below each whole answer of Ruby, "Was this answer right?" with "Yes"
  and "No". After "No" the member may say what was wrong, and may send
  that one question and its answer, and what Ruby read for it, to the
  administrators; until then what was wrong is theirs alone. The
  settings of Ruby count what the members said this month, and show the
  words only of the answers that a member sent. A "Yes" takes a report
  back, and a removed conversation takes its reports with it.
- Ruby answers "how do I…?" and "who can…?" from short help texts that
  ship with Rescord, one for each area of the pages (`platform/priv/help`),
  and links the page.
- On a wide screen, the page of Ruby shows the last conversations of the
  member beside the open one, with a link to all of them. A phone does
  not have the room, and keeps "Your conversations" behind its link.
- A page "How Ruby works" (`/o/<organisation>/ruby/how-it-works`), which
  the start of Ruby links to, tells a member in plain words what Ruby
  does, where their questions go (the place that the administrator agreed
  to), what Rescord keeps and for how long, and how Ruby is turned off.
  The section "The assistant, Ruby" of `docs/self-hosting.md` now has the
  steps for each service, what goes to the service, the cost, the limits,
  words for the privacy notice of a rescue, and how to turn Ruby off.
- An administrator, a member whose role has the power "Change the
  settings of the organisation", reads the conversations of a member with
  Ruby: each name in the table of the use on the settings of Ruby opens
  that member's conversations, and each opens as the member sees it, with
  no field and no button, so that nothing in it changes. A root user who
  is no member of the organisation reads none. Each member is told on the
  start of Ruby and on "Your conversations".
- `bin/rotate-vault` (`rescord-rotate-vault` on NixOS) encrypts again each
  value that `RESCORD_KEY_SECRET` guards, after you change the secret:
  the secrets of the settings and the private keys of the transfers.
  `docs/self-hosting.md` has the steps, in "Change the secret of the
  keys". Before this version a server could not change that secret.
- `bin/check` has two new lines. `vault` says whether each encrypted
  value opens with the secret of the server. `assistant` has a line for
  each provider: where the records would go, and what its last test
  found. Neither sends a request, and neither prints a key.
- An organisation now has a language and region, which say how its pages
  write a date, a time of day and a number: `16 November 2026` and
  `6:30 pm` for English (Australia), `November 16, 2026` and `6:30 PM`
  for English (United States), `18:30` for English (United Kingdom). A
  root user chooses it when they create the organisation, and an
  administrator changes it on the settings page, which shows an example
  of each form. There are nine to choose from, each an English of a
  region: Australia, Canada, India, Ireland, New Zealand, South Africa,
  the United Kingdom, the United States, and the world. The words of the
  pages are English in each one.
- Rescord now makes reports as PDF, for paper. The new page Reports, in
  the site menu, has the register of the residents in care on a day, the
  arrivals and the departures of a period with their totals, the tasks of
  a day with a box to tick for each, the stock with a column for a count,
  and the housing with who lives where. The page of a resident has its
  record, with its medical history or its whole journal and its photos on
  request, and a cage card for the door of its pen. Each member can make
  each report, and a report holds what that member can read. A report
  opens in the browser, which prints it or saves it. The release now
  carries the Typst compiler, about 73 MB, and needs no new setting
  (ADR 0076).
- A report is on A4 or on US Letter (ADR 0093). The settings page has the
  new part "Paper of the reports", where an administrator chooses the
  paper of the organisation: A4 at first. The page Reports and the part
  "On paper" of the page of a resident have a control "Paper", with the
  paper of the organisation chosen, so a person can make one document on
  the other paper. The address of a report takes `paper=a4` or
  `paper=us_letter`.
- Rescord now knows what a unit of measure means, from its name. The
  lists page says for each unit of an organisation, and for each shared
  unit, whether Rescord can convert it: `kg` is a kilogram, a mass, and
  `bag` is a name of the organisation that Rescord does not convert. The
  units that it knows are those of a mass (mcg, mg, g, kg, oz, lb), a
  volume (mL, L), a length, a temperature, a time and an energy, the
  tablet, the capsule, the drop and the international unit, with names
  such as `Kilograms` and `millilitre` too. Nothing in the records
  changes, and a unit that Rescord does not know works as before. This is
  the base of the dosage calculator, which comes next.
- An organisation now has tools, as a new part of the site menu, and the
  first tool is a dose calculator. A member types the weight of an animal
  (in kg, g, lb or oz), the dose rate for each kilogram (in mg, mcg, g or
  mL), and, for a volume or a number of tablets, the strength of the
  product. The page gives the dose and the amount of the product, shows
  each step of the arithmetic, and says to check the result with a vet. It
  knows no medication: it offers no dose rate and does not say that a dose
  is safe. It stores nothing, and each member can use it. A number with a
  comma is refused, because `1,095` can mean two numbers. The weight can
  come from the journal of a resident: the member chooses the resident, or
  presses "Calculate a dose" on the page of the resident, and the
  calculator says the date of that measurement and how many days ago it
  was.
- An item of the inventory can have the strength of a medication, such as
  1.5 mg in each mL or 50 mg in each tablet. An administrator writes it in
  the form of the item, from the label. The dose calculator offers the
  items that have a strength and fills it in, says which item it read, and
  says when the records have no stock of that item that is in date. The
  page of such an item has the link "Calculate a dose with this strength".
  The export of the data has the strength in the file of the items.
- Calendar feeds. A member makes a feed on the new page "Calendar feeds",
  and subscribes to it in a calendar app such as Apple Calendar, Google
  Calendar or Outlook. The feed holds the tasks that the member chooses:
  the tasks that name them, those and the tasks for anybody, or each
  task. It can also hold the days on which residents are expected back,
  and the expiry dates of the stock. The calendar app only reads: each
  event links to its record in Rescord. The address of a feed is a secret
  that the page shows one time, and a member revokes a feed at any time.
  A person who can invite and remove members sees who has a feed, and
  when a calendar app last read it, and can revoke it. The notes that
  people wrote are in a feed only when the member asks for them.
- Rescord can give metrics about itself to a collector such as
  Prometheus: how long the requests, the pages, the queries and the
  actions take, the background jobs that fail, the emails, the replies
  of the assistant with their tokens, and the memory. It is off until
  `RESCORD_METRICS_PORT` names a port. Rescord
  then answers `GET /metrics` on that port, which is not the port of the
  pages and has no sign-in, so keep it inside the network of the server.
  The metrics listen on `127.0.0.1` unless `RESCORD_METRICS_ADDRESS`
  names another address, such as `0.0.0.0` in a container or `::` for a
  collector on another machine (ADR 0117), and `bin/check` says where.
  No label holds the id of a person or the name of an organisation.
  `docs/self-hosting.md`, "The metrics", has the steps.
- `RESCORD_LOG_LEVEL` sets how much the log holds: `debug`, `info` (the
  default), `warning` or `error`. `debug` also writes what people type,
  so it is for a short look at a fault.
- Each line of the log now says whose it is: the id of the user and of
  the organisation of a request or a page, and the id, the worker and
  the try of a background job. A background job that fails writes a
  line. `docs/self-hosting.md`, "The log", says what a line holds and
  what it never holds.
- An organisation now records its expenses (ADR 0082). Rescord is not an
  accounting system: it records what was paid, keeps the receipt, gets a
  decision, and remembers that a member was paid back. The new page
  Expenses, in the site menu, has the list with a search and filters, and
  three sums at its top: what waits for a decision, what is to pay back,
  and what was spent this month.
- A member records an expense that they paid, or that the organisation
  paid: the amount, the date, who was paid, what it was for, a category,
  the resident that it was for, a note, and its receipts, each a photo
  or a PDF. Rescord removes the metadata of a photo of a receipt, the
  place with the rest.
- A person with the new power to manage expenses approves an expense or
  declines it with a reason, records the day and the reference of the
  payment back to the member, and can open a decision again. A member
  reads only their own expenses, changes one until somebody decides, and
  sends a declined one again. The page of an expense shows what happened
  to it, the newest first.
- An organisation has a currency, Australian dollars at first, that an
  administrator changes on the settings page. A page writes an amount in
  the language and region of the organisation, such as `$1,234.50`.
  Rescord converts no amount: expenses in two currencies have two sums.
- An expense can hold the tax that is in its amount, such as GST or VAT
  (ADR 0089). An administrator gives the name of the tax on the settings
  page, and the form of an expense then has the optional field, for
  example "GST in the amount". A person copies the tax from the receipt:
  Rescord knows no rate and no tax code, and the amount stays the whole
  amount. A person who manages the expenses corrects the tax of an
  expense in each state, also after the decision. With no name of a tax,
  the expenses record none.
- The list of the expenses downloads as a CSV file, with the filters of
  the page, for a spreadsheet or for the import of an accounting system.
  The amount is a plain number with the code of its currency beside it,
  and the tax in the amount has a column of its own.
- The expenses of a period are a new report as PDF, on the page Reports
  and from a link below the list of the expenses: the sums by state and
  by category, what the organisation owes to each member, and the list.
  It holds what the person who makes it can read. When the organisation
  names a tax, the report has the tax of each expense and of each sum.
- The lists page has a new list, "Expense category", and the page of the
  roles has a new area, "Expenses", with two powers. The page of a
  resident links to its expenses.
- The export of the data has three new files: `expenses.csv`,
  `expense_receipts.csv` and `expense_categories.csv`. An amount of money
  is two columns, the number and the code of its currency. A person who
  cannot manage the expenses exports only their own. The files of the
  receipts are not in the ZIP.
- A resident can have markings: free text, at most 300 characters, for
  what tells it apart and is in no list, such as a torn ear or a white
  blaze on the nose (ADR 0085). It is for the many residents that carry no
  microchip and no ear tag. The form of a resident has the field, and no
  resident needs it. The page of a resident, the cage card, the record of
  a resident and the copy of a transfer show the markings when a resident
  has them, and have no row for them when it has none. The search of the
  residents page finds a resident by its name or by its markings.
  `residents.csv` of the export has the new column `markings`.
- Each version that Rescord writes in a history now holds three ids
  (ADR 0101). `correlation_id` is the same for each version of one piece
  of work: the removal of a resident, with the tasks and routines that it
  changes, has one. `operation_id` is the id of the one action that wrote
  the version, and `causation_id` is the `operation_id` of the action
  that ran it, so the versions of one piece of work make a tree. A
  version from before the upgrade has none. No page shows them yet; a
  person who runs a server can find each version of one piece of work
  with a query on `correlation_id`.

### Changed

- An action that destroys data now looks different from one that only
  removes: its step has a red border and a warning sign, and says "This
  cannot be undone." These are the erasure of a member's data and of an
  account, the removal of conversations with Ruby, of each fault, of the
  counts of use and of a provider of Ruby, and new keys for Web Push. The
  other removals now say what stays, and that no page brings the thing
  back (ADR 0154).
- The erasure of a member's data and of an account now asks for the email
  address of the person, and the button names them. On the page "Privacy
  of the server", a root user finds the account first, and sees each
  organisation where the person is a member or was one, with their role.
- Settings that delete data ask first. When the months after which a
  former member is pseudonymised, the years of a closed request or the days
  of a conversation with Ruby would take more at the next daily or hourly
  run, the page says who or how many, and saves only after a second button.
- While a former member could change the members or work on privacy, only a
  root user can set the months after which former members are pseudonymised,
  or make them fewer. An organisation that set its months before keeps
  them.
- Closing a group now ends its stay in its location. The page first names
  the residents that lived there with the group and have no other
  location, so that somebody gives them one (ADR 0154).
- The dependencies are updated to newer versions that fix no advisory:
  Localize 1.19.0, MDEx 0.16.2 with mdex_native 0.5.2, and abnf_parsec
  2.2.0. No step is needed at the upgrade, and no migration comes with
  these versions.
- The search and the filters of a list take less room. On a wide screen
  they stand in one row, with no heading, and a few filters fill it. On
  a phone only the search shows, and the button "Filters" opens the rest,
  two to a line. On a tablet a search and three filters, as for the
  residents, also fit in one row, and on a small desktop the filters of
  the expenses do. The button that clears the filters takes no line of its
  own, and says "Clear filters", as it keeps the search (ADR 0153).
- The mark "Rescord" at the top of a page of an organisation now goes to
  the first page of that organisation, not to the list of the
  organisations (ADR 0151). A member who is not a root user has the link
  "Your organisations" under "More", or in the menu of a phone, to get to
  another organisation.
- The site menu is in groups. On a wide screen the organisation is beside
  the name of the site, and Tools, Reports, Lists, Members and Settings are
  under a button "More". A phone shows the parts under the names Animals,
  Supplies and Organisation, in two columns (ADR 0148).
- The first page of an organisation no longer repeats the menu. Under
  "Other pages" it links to the routines, the roster, the calendar feeds,
  the roles, the transfers, the partner refuges and the export (ADR 0148).
- On the first page, the words "Sign in" in "Sign in to go on." are now a link to the
  sign-in form.
- Erasing the data of a member, and erasing an account on the page of a root user, now
  sit behind the same confirm step as other removals, in addition to the tick box that
  says an erasure cannot be undone (issue 35).
- A list with nothing in it now says how to fill it where the page has the form or the
  button to do so (residents, the journal, the albums and photos of a resident, parents,
  routines, plans, shifts, suppliers, the stock of an item, the values of a list, a first
  comment, the partner refuges and the transfers sent), and says nothing more on a page
  that only reads. The forms of the partner refuges, of the transfers and of the root
  page (organisations and root users) now come before the tables that they add to. The
  button that takes the root role from a user is "Revoke the root role of X", not "Make an
  ordinary user" (issue 35).
- The pages follow one way for each pattern a little closer (issue 35): taking a
  resident out of a group is behind the same step as the other removals; the pages of
  privacy and of a shift to change show their way back; the page to change a routine
  ends with Cancel; a new role and a new calendar feed come before the list, not after
  it; an expense is corrected, not changed; counts such as years, weeks and devices
  are written in the number format of the organisation; and an error of a file that a
  person chose is drawn as the other problems of a form are. A test now holds that
  each alert on a page is drawn the same way.
- The Elixir code is reformatted with Quokka, a plugin of `mix format` that
  also rewrites the code to one style, and CI checks it with Credo
  (issue 30, ADR 0147). Nothing changes in a release or in what Rescord
  does. If you carry patches on Rescord, rebase them, take your own side
  of a conflict, and run `mix format` twice.
- The timeline of a resident reads with a bound (issue 45, ADR 0146):
  each domain reads only the newest events before an instant, and Ruby's
  tool `resident_timeline` reads only what it gives and up to 40 more, so
  it no longer slows down as a resident gets older. New indexes on the
  journal entries, the episodes and the allergies of a resident serve it.
  The page of the timeline shows its events in pages of whole days, about
  100 events each, with a heading for each day ("Today", "Yesterday" or
  the date), "Older events" below the last day and "Back to the newest"
  on an older page. A filter above it, kept in the address, shows one
  kind of event ("What": Everything, Journal, Medical history, Stay,
  Housing, Groups or Conditions) and the days From and To; "Nothing
  matches the filter." has a link that clears it. Each act is one line: a
  new resident is "Arrival recorded: … · got the name …", with the time
  and the person of the arrival. The timeline has the tasks too: each task
  that was done or skipped, also those of the groups and the location of
  the resident while it was there, marked "for" where they come from, and
  on the newest page a section "Due and coming" with the overdue tasks and
  those of the next 7 days. "What" has "Tasks" and "Its own tasks only".
  The newest page shows a change that another person makes at once.
- The part "Stock" of the first page of an organisation links to the
  items that need attention ("Each item that needs attention"), and no
  longer to the whole inventory.

- The chosen tasks of a day have a bar of their own at the foot of the
  list (issue 49, ADR 0137): how many are chosen, "Clear the choice", and
  "Mark done" and "Take", which were the buttons "Mark the chosen done"
  and "Take the chosen" above the list. The bar shows only while a task
  is chosen, stays at the foot of the screen while the list shows, and
  never covers the last task. On a phone a message sits above it, the box
  of each task is as large as a finger, and "Choose all on this page"
  stays above the cards. A change of the search, a filter, the sort, the
  page or the day clears the choice, and a task that another member
  finishes leaves it.
- A transfer whose other refuge is no longer on this server names it
  "Wattle Creek (no longer on this server)" on the transfers and on the
  copy, with the name that the transfer keeps (issue 50, ADR 0138).
  Before, such a page could not show.
- A text field reaches the server when a person leaves it, not at each
  key (issue 48). The notes of a lost connection say that what a person
  typed stays on the page. The form of a comment is empty after a send
  with Ctrl+Enter too.
- The pages use the words of the glossary in AGENTS.md in more places:
  location, not place, on the stock forms, the housing, the groups, the
  conditions and the reports; the organisation or the housing, not the
  refuge, for the organisation itself; "A former member" in the tasks,
  routines, inventory, journal and timeline. The export page lists each
  kind of record that the export holds, and says that the files are not
  in it. The privacy settings name no country: the help under the years
  of the money records says that the law differs from one country to
  another (ADR 0108).
- `docs/self-hosting.md` has a section "What leaves the server": each
  connection that a server of Rescord opens, when, what goes through it,
  and where it is set or turned on, and what does not leave by itself.
- Each entry of a journal now has its kind as a heading, and a screen
  reader names the entry by its kind and the time when it happened. A
  person with a screen reader can go from entry to entry by the
  headings. Before, the kind was only bold text. The card of a condition
  is named by its condition too, and the two lists on the page of a
  resident are named "Conditions now" and "Earlier conditions". On the
  root page, the forms "New organisation" and "Make a user a root user"
  are named by their headings. On the dose calculator, each button "Use
  this weight" is named by the measurement that it uses too, so a screen
  reader tells the buttons apart. On the page of a resident, the lists
  "Names" and "Desex status" of its history are named by their headings.
  On the measurements of a resident, each card is named by its kind, and
  on the measurements of a group the tiles are the list "Each resident".
  The facts of a request to erase data pair each term with its value, so a
  screen reader reads them as pairs. On the page of Ruby, the answer on its
  way is named "Ruby is working" or "Ruby is writing", the list of the
  records under an answer is named "From the records", and a screen reader
  no longer reads the letter of the portrait of a resident on its card
  (issue 33).
- Each warning and error that Rescord writes goes through one function,
  `Rescord.Log.failure/4`, and a line now reads `words: reason` with the
  safe reason of ADR 0077 (issue 42, F1). A job that returns an error now
  writes the shape of its reason, not `Oban.PerformError`, and a line of
  Ruby reads `Ruby: a reply failed: :reason`. An operator who searches the
  log for the old words of these lines needs the new ones.
- The administrator role keeps both the power to define the roles and the
  power to change the members, and the last member who can change the
  members keeps a role with that power through each change of role: an
  organisation can no longer end with nobody who manages its members
  (issue 38, F3).
- A form that Rescord refuses now marks each field with a problem and
  says the problem under it, and that field gets the focus. Before, the
  problems were only in a list at the top of the page, which can be out
  of sight, and the focus stayed on the button (ADR 0111).
- The forms take fewer keys. A form that a person opens gives the focus to
  its first field, and Ctrl or Cmd with Enter sends a form from its note.
  After a measurement, the form stays open with the same kind and unit,
  and the value has the focus, so a run of weights is a value and Enter
  each. The new task form is above the tasks of the day. The date of an
  arrival is today once a person chooses how the resident came. Stock
  that came in asks for the quantity and the place right after the lot.
  A new expense from the expenses of a resident is for that resident
  (ADR 0111).
- A HEIC or an AVIF photo, which Rescord cannot read, is refused with
  words that say what to do: on an iPhone, pick it from Photos, which
  sends a JPEG, or set the camera to Most Compatible; elsewhere, save it as
  a JPEG first. The forms of the photos, the journal and the receipts say
  so for a file that the browser refuses, and Rescord for a file whose
  first bytes are those of HEIF (issue 34).
- The browser of a person keeps a photo, its thumbnail, its display file,
  a journal file and a receipt for a week, in its own cache and no shared
  one, so a page with the same photos opens faster on a slow line. Before,
  it kept none. A journal photo of Rescord 0.1.0 that the job has not
  cleaned yet, the files of a transfer, the reports and the exports are
  still kept nowhere. A sign-out asks the browser to clear what it kept
  (`Clear-Site-Data`), so a shared computer does not keep the photos of
  the last person; a browser that does not know the header keeps them
  until the week is over (issue 34, ADR 0112).
- The pages work the same way everywhere (issue 35). Each inner page has a
  breadcrumb at the top for the way back, in place of the buttons and
  links such as "The inventory" and "‹ The resident". Each action that
  removes, ends, withdraws or revokes something opens a short step first
  that says what happens, with a red button that names the thing; a
  single click no longer removes a photo, a receipt, a comment, a device,
  a member or a feed. The problems of a form show beside the form that
  was sent, once. Each write that works says so in a message at the top of
  the page. The form for a new record is right below the header, also on
  the members page. Each form ends with its button in the same place, and
  the form of a provider of the assistant has a Cancel when it changes
  one too. A verb means one thing on each page: an album, a group and an
  organisation are added, a file that is not sent yet is taken off, and a
  comment is written and saved, with a message each time.
- The removal of a member takes them out of each task that is due and
  each routine. A task that was for them alone is for anybody. Their
  calendar feeds are revoked, and an invitation of theirs that waits is
  not sent. The last member who can change the members cannot be removed
  (ADR 0105).
- A line of the log now writes the shape of a value with
  `Shoddy.Terms.shape/2` of `shoddy`, and Rescord no longer has its own
  copy. A tuple of more than 6 values now shows each value, an Ash error
  inside another failure names its errors, and the field `:fields` of an
  error no longer shows. The line still holds no data of a person (ADR
  0077).
- The send of a transfer to a partner on this server no longer copies
  the photos and the PDFs of the copy: it returns at once, and a
  background job copies them, one at a time, in the new queue of Oban
  `transfers`. The partner sees the transfer when each file is there. A
  fault of the store no longer takes back the whole send: the job tries
  again from where it stopped, 10 times in about 20 minutes, and then the
  transfer is "Not sent" (ADR 0100, issue 16).
- The pages have icons of our own beside the words: each part of the
  site has one shape in the menu, on the page of the organisation, in
  the parts that need attention, in the reports and on the heading of
  its page, and each kind of journal entry has one in the journal, the
  timeline and the copy of a transfer. "Profile picture" is a label with
  a star, and no longer a state with a clock. The common actions (add,
  change, remove, end, undo, download, upload), the figures of the
  expenses, the history of the stock and the headings of the settings
  have icons too, and the arrows of the tables are line chevrons in
  place of solid triangles. Words still say what each icon means, and a
  screen reader does not read the icons (ADR 0102).
- A failure of Rescord itself, such as a time after now in a form, a
  file that is not a photo or an email of an invitation that the mail
  server refused, is now an error with a name and a reason, and no
  longer a sentence. The log line of a background job that fails names
  that error and its reason, such as
  `Rescord.Accounts.Errors.InvitationNotSent`, where it said only that
  the reason was text. The words on the pages are the same (ADR 0077).
- The site menu, the list of the parts on the first page of an
  organisation, and the other links from one live page to another now
  move over the open connection, with no load of a document. A move is
  quicker, and the server reads the new page once and not twice
  (ADR 0099).
- The chart of a kind of measurement with a standard unit is in that
  unit. It was in the unit of the newest measurement, so one weight in
  kg changed a chart in g. A kind with no standard unit keeps the unit of
  its newest measurement (ADR 0094).
- A new measurement of a kind with a standard unit needs a unit: that
  unit, or one that Rescord converts to it. The form has no choice "No
  unit" for such a kind (ADR 0094).
- The title of each page, which the tab of the browser shows, now has
  the name of the page first and the name of the site after it:
  "Residents · Rescord". The sign-in pages, which all had the title
  "Rescord", now have a title each (ADR 0090).
- The bar that shows that a page loads is now drawn by the stylesheet,
  and it does not move for a person whose device asks for less motion
  (ADR 0090).
- When a member records that a resident left, Rescord now ends the
  placement of the resident, and takes it out of each routine and of each
  task that is due. A task that named only that resident is skipped, with
  the reason "The resident left", and a member can open it again. A task
  that is done keeps the resident. Before, a resident that left kept its
  place in the housing, its tasks stayed due, and its routines made more.
  A departure that a member withdraws restores none of this: place the
  resident again, and add it to its routines again. A resident that left
  before this version keeps its place and its tasks until a member clears
  them.
- Five pages show what another person did, without a reload: the first
  page of an organisation, the tasks, the transfers, the partner refuges
  and the expenses. A task that another member takes or finishes, a
  transfer that arrives, the answer of the other refuge and a decision
  on an expense show at once. The first page still reads each minute
  too, for a task that becomes overdue (ADR 0096).
  An instance on several machines shows such a change on each machine
  only when the machines form a cluster (`DNS_CLUSTER_QUERY`); with no
  cluster the pages on another machine are as before.
- The inventory and the page of an item show what another person did,
  without a reload too: a new or removed item, a delivery, a use, a move
  or a count, with the levels, the states and the history. A form that a
  person is filling in stays as it is. When another person removes the
  item, its page goes back to the inventory and says so (ADR 0096).
- The upgrade notes of a release now name each migration that the first
  start runs: whether it runs in the database or in each organisation,
  what it does to the rows that are there, and each step by hand in full,
  with the query that finds the rows. A check fails for a migration with
  no note, at each push and before a release (ADR 0073).
  `docs/self-hosting.md`, "Upgrade", says how to read the notes, and
  `docs/migrations.md` holds the rules for a person who changes the
  database of Rescord.
- The first page of an organisation now says what needs attention: the
  tasks that are overdue or due today, the items to count or to order and
  the stock that is past its expiry date or expires soon, the residents
  that are late back or expected, the locations over their capacity, and
  the transfers and partner requests that wait for an answer. Each row
  opens the page where a member acts on it. A person sees only what their
  role can act on, and the page reads again each minute. The links to
  each part of the organisation are below it.
- A background job now sends the email of an invitation, after the
  invitation is saved. When the mail server does not answer, Rescord sends
  the email again, with a longer wait before each try, for about 18 hours.
  Before, a fault of the mail server lost the email, and only the log said
  so. The person who invites sees the new member at once, as before.
- The emails of Rescord now have an HTML part with the look of the
  application: the email with a sign-in link, the invitation to an
  organisation, and the test email of `bin/check`. Each one follows the
  light or the dark scheme of a mail program that states it, has a button
  for its one action, and loads no image and no font, so a mail program
  has nothing to block. Each one keeps a text part with the same words,
  for a program that shows plain text. The mail settings do not change.
- A resident needs no identifier, and a page or a report no longer has an
  empty place for one: many species, guinea pigs among them, carry no
  microchip and no ear tag. The page of a resident has no sentence "No
  identifier is recorded", and it has the section of the identifiers only
  when the resident has one or the person can add one. An organisation
  that uses no identifier retires each identifier kind on its lists page,
  and the section then shows only on a resident that has one. The register
  on paper has its column of identifiers only when a resident of the
  register has one.
- The list of the residents, the members of an organisation and the
  organisations of the root page now keep their search, their filters,
  their sort and their page in the address. A person who opens a record
  and goes back finds the list as it was, and the address of a filtered
  list can be kept or sent. The residents also have a filter on the
  species and a choice of 25, 50 or 100 on a page. The members have a
  search on the email address and a filter on the role. Each list says
  when nothing matches the filters, and when there is nothing yet
  (ADR 0084).
- The page of an item of the inventory now shows each stock movement of
  the item, in pages of 25, 50 or 100, with a filter on the date, on the
  kind of movement and on the lot, and a sort on the time. Before, it
  showed the newest 100 movements and had no way to the older ones
  (ADR 0084).
- The inventory page now has a search on the name of an item, a filter
  on the category, and a filter on the state of the stock: each item
  that needs attention, or only the items below a reorder level, with
  stock past its expiry date, with stock that expires soon, or below
  zero. The items are in pages of 25, 50 or 100, and the address holds
  the search and the filters, so the address that ends in `?state=short`
  is the list of what to order. The page also reads less: the stock
  movements of the items that it shows, and not of each item
  (ADR 0088).
- The journal of a resident now shows 25, 50 or 100 entries on a page,
  the newest first, with a search and filters: a text of a note, of a
  medication, of a vaccine or of a dose; the kind of the entry; and the
  dates between which a thing happened. "The medical history" is one of
  the filters, and its address, which ends in `?only=medical`, is the
  same as before. The two links in the header that did this are gone.
  The address holds the search and the filters, and a link to another
  condition keeps them. A link from the measurements or from a photo to
  its entry now opens that one entry, with what a member added to it
  (ADR 0092).
- The tasks page now has a search on the title of a task, and filters on
  the state (due, done or skipped), on the kind, and on who does it: "Me",
  "Anybody" for the tasks that name no member, or one member. The tasks
  are in pages of 50, 100 or 200. The address holds the search and the
  filters, so the address that ends in `?state=due&who=me` is what is left
  for the person who opens it, and "The day before" and "The day after"
  keep them. On today the tasks of earlier days that are still due are
  now at the top of one list, each with its day, and not in a table of
  their own, so a filter holds for both. After Take, Done, Skip or Open
  again the page stays where it was (ADR 0097).
- The help beside a tick box is tied to the box, so a screen reader reads
  it with the box: the notes of a calendar feed, and the two kinds of
  notification of a server. The whole email address shows in the menu,
  on two lines where it is long, and the whole public key of the push
  service shows on its page: before, each was cut short and the rest was
  only in a tooltip (ADR 0108).
- The page names the language and region of the organisation, such as
  `en-AU`, for a screen reader and a browser. The words of a calendar
  feed, and the month of the expenses, have the forms of the organisation
  as its pages do (ADR 0108).
- A location with room for a number of residents says "2 residents, room
  for 3". A group in a location says "here: 2 of the 3 in the group".
- The pages of the residents, the groups, the housing and the photos
  help more: the desex status, the date of birth, the expected return, a
  placement and the words of a group have a line of help, and an empty
  list says what the thing is and where to add one. The residents of a
  group are "residents in the group", and a resident with no name is "A
  resident with no name" on each page. The conditions page says "2
  residents in care have 3 ongoing conditions", and its filter of the
  state says "Ongoing or chronic". The resident page links to its
  measurements even before the first one (ADR 0108).
- The pages of the tasks, the routines, the journal, the lists, the
  calendar feeds, the reports and the export help more: "Count the days
  from", the days ahead of a routine, the members of a task, the warning
  days of an expiry, the day of an export and the notes of a feed have a
  line of help, and an empty list says what to do next. The filter "Who"
  of the tasks offers "Given to me" and "Open to anybody". The Lists page
  says what its lists are for. A task past its time is "overdue" on every
  page. A report or an export with a wrong date says "Give a date as a
  day, a month and a year", and one with no range says "Give a day in
  From and a day in To" (ADR 0108).
- The pages of the inventory, the expenses, the transfers and the
  partners help more: a lot, the reorder levels, the member who paid, a
  partner card and its fingerprint, and the short name of a refuge to
  ask have a line of help. The send of a resident says that it sends a
  copy and that the resident stays on your list, the export says what to
  do with the file, and the partners page says which refuges are on
  another server. The copy of a resident names the refuge that sent it,
  not "the first refuge", and a transfer that did not arrive says why in
  plain words (ADR 0108).
- The pages of the members, the settings, the notifications, the root
  user and Ruby help more: the email and the role of an invitation, the
  short name of a new organisation (which cannot change), a new root
  user and the limits of a provider of Ruby have a line of help. The
  notifications page explains ntfy, and says "Get notifications for
  this", the words of the button, rather than "follow". The pages name
  the organisation, not "the refuge" or "the rescue", for the
  organisation itself (ADR 0108).
- The stylesheet finds the parts of a page by their elements, their
  roles and their labels, and no longer by an attribute that only names
  a part (ADR 0145). Most pages look as before. What changes: the list
  of the conditions of a resident has the rows of the block Now, the
  name at the start of a row of the block Now is in bold, the dose and
  the resident of a task are cards, the line "Get notifications for
  this" below the comments is the foot of its section, an amount of
  money keeps its digits on one line, and a block of code or of a
  message wraps its long lines rather than scrolling sideways.

### Fixed

- A closed group kept its location in the records, and the residents that
  lived there with it lost theirs with no word about it. A group that
  closed before this version is not changed: check that each of its
  residents has a location.
- The step that withdraws a departure said that the resident is in care "as
  if it never left". It now says what does not come back: the location,
  the routines and the tasks. The form of a departure says that it
  ends them.
- A move from today to another day on the tasks page no longer makes the
  page jump. The "Today" button is there on each day, marked on today, so
  the other buttons keep their places, and the words above the list stay.
  The roster does the same with "This week". A list that reads again
  quickly also no longer flashes a loading layer.
- A page that stayed open while the server was upgraded now loads itself
  again. Before, it drew the new pages with the stylesheet and scripts of
  the old version, so the site menu could be out of place until the person
  loaded the page again. A page where a person wrote in a field waits for
  their next move to another page (ADR 0152).
- The links of the footer no longer have a line under each of them.
- The words in an empty field, such as the search of a list, now have
  enough contrast in the light and in the dark scheme (WCAG 1.4.3).
- In "New task", unticking the last box of "Who does it" no longer ticks it
  again when another field changes. No step is needed at the upgrade.
- The time line of the medication courses, and each other time line with
  dated labels, no longer runs a label past the right edge of a small
  phone. A label near the end of the scale, such as the Monday of the last
  day, now ends at its tick instead of starting there. No step is needed at
  the upgrade.
- On a phone, each cell of the residents list says its column, as the other
  lists do, and the Stop button of the assistant has the icon that every
  other button that stops has (issue 35).
- The calendar of the care insights no longer makes the page wider than a small phone
  when the month of its last week starts: the name of the month ends at the last column
  (WCAG 1.4.10 and 1.4.12).
- "Check again" on a transfer whose files failed the check no longer stops the page
  with an error after it worked. The page now says "The files of the transfer of X are
  checked again." (issue 35).
- A write that said nothing now says what it did (issue 35): the devices of the
  notifications and ntfy, "Mark all read", following the comments of a record, a
  calendar feed that is made, a request that is recorded in the privacy page, and
  resolving, muting or reopening a fault. A page of the root user that said "Saved."
  now says what was saved, and its Save button names it ("Save the settings").
- A page of an organisation no longer stops when the count of new
  notifications in its header cannot be read: the header keeps the number
  it had, and counts again at the next change.
- A task that names a prescription shows Done only to a role that can
  write in the journal, since completing it writes the dose there as the
  member. A role with the tasks power alone read Done and got an error;
  it now reads why it cannot mark the dose done.
- Failures that wrote nothing to the log now write a line (issue 42, F0):
  a secret of the notifications that does not open, a notification that
  gives up after its last try, a file that a record names and that the
  store does not give, a file that does not reach the store, a fault of
  libvips after it opened a photo, a calendar feed that the database did
  not read, a sign-in by link that failed on the server, and each failure
  of the usage counts. A failed send of the usage counts was a line at
  `info` that did not say it failed: it is now a warning.
- A file of a transfer that the store of the sender lost, and the last
  failed try of a copy of the files, are now errors in the log, not
  warnings: the transfer fails, and its work is lost (issue 42, F0).
- A reply of Ruby that does not start because its member lost the power,
  or Ruby was turned off, is no longer an error in the log: it is a line
  at `info` (issue 42, F0).
- `bin/backup` no longer leaves a partial dump in the directory of the
  backups when pg_dump fails or the backup stops, and deletes one that a
  crash left a day ago or more (issue 38, F5).
- Web Push no longer forgets a device when the server cannot open its
  secret, as after a change of `RESCORD_KEY_SECRET` without
  `bin/rotate-vault`: the device stays, the message tries again, and the
  check `vault` at `/root/health` names the fault (issue 38, F6).

- A routine of a prescription now ends with the prescription: it takes
  the last day of the prescription when it starts or changes, and makes
  no task after that day, though the prescription ended earlier after the
  routine started (issue 38, F4).

- The warning of an expiry on the lists page said "1 days" for a value of
  one day, and a location with room for one resident said "1 of 1
  residents".
- Done on a task that leaves the list of the day no longer moves the focus
  to the button of another task, where a second Enter acted on that task.
  The focus goes to the heading of the list. After a measurement, a
  journal entry, a movement of stock, the button Clear of a filter and
  the links to another day, the focus now stays near, and no longer goes
  to the top of the page (ADR 0111).
- A weight, a measurement or a quantity of stock typed with a comma, such
  as "1,2", is now refused. Before, the browser dropped the comma and the
  value was 12. An arrow key no longer changes such a number (ADR 0111).
- The skip link now gives the focus to the content, and the menu of a
  phone closes when the Tab key leaves it. Before, the open menu hid the
  link that had the focus (ADR 0111).
- The table "Owed to members" of the expense report put every person who
  had left in one row "A person who left". Each payer has their own row
  now (ADR 0105).
- The name of a location now keeps its capitals where it starts a line of
  the inventory: in the levels of a lot, the history of an item, the
  reorder levels and the stock to order. Before, only its first letter
  stayed a capital, so "ICU ward B" read "Icu ward b".
- The focus of the keyboard now stays where a person works. After a
  press on a button that then goes, such as Done of a task, the focus
  stays in the same row. After a link to another page, the focus goes to
  the heading of the new page, which a screen reader then reads. Before,
  the focus went to the top of the page each time (ADR 0090).
- A receipt that is a file, and not a picture, is now a link with a name
  for a screen reader: the name of the file and its kind. Before, the
  link had no name (ADR 0090).
- The name that a screen reader and voice control get for a button now
  starts with the words that show on the button, so a person who says
  "Take off" or "Pause" to the device reaches it. This is so for the
  buttons of the receipts, the attachments, the photos, the routines,
  the tasks, the families and the root users (ADR 0090).
- An administrator who removes a resident that was recorded by mistake
  now ends its placement too, and takes the resident out of each task and
  each routine that named it. Before, those records still named a resident
  that was not there. A task that is due and named only that resident is
  skipped, with the reason "The resident was removed", and a member can
  open it again. A task with another resident, a group or a location
  stays due, and a routine goes on for its other residents.
- The filters and the pages of a list now work with a keyboard and a
  screen reader. The button of a filter with choices says its choice
  and if its list is open. The arrow keys move through the choices, and
  Enter or Escape closes the list. Before, the list closed at each
  press and the focus went to the top of the page. The buttons that
  clear a filter and that change the page have words for their names,
  the pages are a landmark, a table has a name, and a screen reader
  says the new count after a filter or a search (ADR 0087).
- A table that scrolls sideways can now be scrolled with a keyboard: the
  Tab key stops on it and the arrow keys move it, with a ring of focus
  around it. A screen reader names it as a region, such as "The table of
  the groups". This is the table of the groups, of the suppliers, of the
  lots of an item, of the routines, of the partnerships and the transfers,
  and of the use of the assistant.

### Security

- Swoosh is updated to 1.32.1 for GHSA-h2cw-f72r-p5w9 (moderate), where a
  value with a line break in a custom address header could add headers to a
  message. Rescord sets no custom address header, so no email of Rescord
  could be changed this way. `mix.exs` now asks for this version. No step is
  needed at the upgrade, and no migration comes with it.
- Erlang/OTP is updated to 29.2.1 in the image, the tarball, the Nix
  package and the toolchain, for the security fixes of OTP 29.2. Among them
  are CVE-2026-129343 (critical), where a sub-authority of a certificate
  authority could issue a certificate for a name that it was constrained
  out of; CVE-2026-123639 (high), where a certificate chain out of order
  made TLS use much CPU; and CVE-2026-133565 (high), in the parsing of
  packets. The image is built on Debian trixie of 18 December 2026. The
  Nix package and devenv take OTP from a newer `nixpkgs`, which also moves
  libvips to 8.19.0.
- Mint is updated to 1.12.2 for CVE-2026-155482 (GHSA-342q-p7p7-qqcm,
  medium), where a server that Rescord calls could make it use much CPU
  with a very long `content-length`. Also moved: Ash 3.43.2, AshPostgres
  2.16.1, Localize 1.18.0, MDEx 0.16.1 with mdex_native 0.5.1, ReqLLM 1.34.0
  and a few more. No step is needed at the upgrade, and no migration comes
  with these versions.
- The dependencies are updated for the seven advisories that `mix hex.audit`
  found on 28 December 2026. Ash 3.43.1 fixes six: CVE-2026-133554 (high),
  where a caller with no actor could read what a `forbid_if` or
  `authorize_unless` policy forbids, and CVE-2026-155842, CVE-2026-147603,
  CVE-2026-147785, CVE-2026-140865 and CVE-2026-154312, where values that a
  field policy hides, or private attributes, could be disclosed. AshJsonApi
  1.9.0 fixes CVE-2026-154051, in routes that Rescord does not serve.
- Plug is updated to 1.21.0 for CVE-2026-155471 (GHSA-98gh-x2cw-f3v8, low),
  where another user of the same computer could read a file while it was
  uploaded, in the temporary directory of Plug.
- The dependencies are updated for the three advisories that `mix hex.audit`
  found on 21 December 2026. Each is fixed in the new version: Oban Web
  2.13.4 for CVE-2026-146897 (GHSA-hfx3-3q4m-rqmw), a stored HTML injection
  through the highlighted search suggestions of the Oban Web dashboard, which
  root users reach at `/root/oban`, and for CVE-2026-152186
  (GHSA-w6r9-q7f6-fcc4), a secret key base written into the standalone image
  of Oban Web, which Rescord does not use; and Cinder 0.18.2 for
  CVE-2026-152221 (GHSA-2f46-hq37-qp9j), where the filters, searches and
  sorts of a Cinder list could disclose what the Ash policies restrict.
  `mix.exs` now asks for these versions. Also moved: Gettext 1.1.0 (Cinder
  0.18.2 no longer holds it back), ex_money 6.5.0, MDEx 0.15.3 with
  mdex_native 0.4.0, Hammer 7.6.1, Peep 6.1.0, ReqLLM 1.33.0, Vix 0.46.0
  and a few more. No step is needed at the upgrade, and no migration comes
  with these versions.
- The dependencies are updated for the four advisories and the retired
  package that `mix hex.audit` found on 15 December 2026. Each is fixed in
  the new version: Ash 3.42.1 for CVE-2026-141257 (GHSA-rgqh-jxx7-cpm4),
  an `authorize?` option of `nil` that turned authorization off, and for
  CVE-2026-137151 (GHSA-qmj4-g995-rwcp), a bulk update or destroy on a
  query built for a read action that changed and returned records the
  policies do not allow; Phoenix LiveView 1.2.18 for CVE-2026-147458
  (GHSA-2q9v-377w-w77r), swapped session and static tokens that skipped
  the `on_mount` hooks of a `live_session`, and for CVE-2026-144882
  (GHSA-f9gv-6744-g3xg), a join parameter from the client that skipped the
  shutdown on `push_navigate/2`; and Postgrex 0.23.1, because 0.23.0 was
  retired for a security issue in SCRAM authentication. `mix.exs` now asks
  for these versions. Also moved: AshPhoenix 2.3.27, Localize 1.14.3, Mint
  1.12.1 and Xema 0.17.11. No step is needed at the upgrade, and no
  migration comes with these versions.
- The dependencies are updated for the 15 advisories that `mix hex.audit`
  found on 14 December 2026. Each is fixed in the new version: Phoenix
  1.8.19 for CVE-2026-121807 (GHSA-mp48-9ff3-7rrv), a socket message that
  takes much memory to decode; Phoenix LiveView 1.2.16 for
  CVE-2026-144442 (GHSA-j3px-pm98-mpw3), script injection through the tag
  name of `Phoenix.Component.dynamic_tag/1`; Ash 3.42.0 for
  CVE-2026-118894 (GHSA-xv53-f8w2-j667), a calculation that read
  relationships with no policy after a load through an embedded value,
  and CVE-2026-141127 (GHSA-c5mm-c94g-vcg5), a bulk update that fell back
  from atomic to stream and skipped the read policies; AshAuthentication
  4.15.4 for CVE-2026-142372 (GHSA-w35m-cw7f-6fpm), an OAuth sign-in that
  matched an account by its upsert identity (Rescord has no OAuth
  strategy); Mint 1.12.0 for six advisories of its HTTP client
  (CVE-2026-144982, -134902, -144881, -143856, -142018 and -140329), the
  client under Req; HPAX 1.1.1 for CVE-2026-129527,
  -139970 and -144493, three faults of HTTP/2 header compression; and
  Decimal 3.2.1 for CVE-2026-137152 (GHSA-qmqp-j3wm-3563), a long run of
  zeros that made `Decimal.parse/1` take the processor. `mix.exs` now asks
  for the new Ash, AshAuthentication, Phoenix and Phoenix LiveView.
  Also moved: vix 0.45.0, mdex 0.15.2, Plug 1.20.6, Bandit 1.16.0, Ecto 3.15,
  Localize 1.14.2, ExMoney 6.4.0, Oban 2.24.3, Oban Web 2.13.3, Swoosh
  1.31.1, ReqLLM 1.32.0, Spark 2.7.12 and others of the lock. No step is
  needed at the upgrade, and no migration comes with these versions.
- Four dependencies are updated for advisories that `mix hex.audit` found on
  6 December 2026: Ash 3.39.2 for CVE-2026-140867 (GHSA-x7q7-6hpv-55jq),
  aggregates that skipped the read policies of the records they read;
  AshSql 0.9.2 for CVE-2026-128360 (GHSA-3496-vm79-25q9), an aggregate
  given a tenant that was read in the tenant of the query around it;
  AshAuthentication 4.15.2 for CVE-2026-139967 (GHSA-m7jx-358r-4v58), API
  keys in plain text in its audit log; and YamlElixir 2.13.0 for
  CVE-2026-140436 (GHSA-598v-rvxm-fcp8), YAML aliases that could take all
  the memory. No step is needed at the upgrade.
- Ash is now 3.39.0. Versions from 3.4.44 to 3.38.1 have three advisories
  of 3 December 2026 in the policies, each fixed in 3.39.0:
  CVE-2026-135701 (GHSA-85xv-49qm-66hh), a runtime check that decides on
  attributes it was not given, after a narrowed select or on an update or
  destroy; CVE-2026-126333 (GHSA-82c8-2w33-xggc), `forbid_if` and
  `authorize_unless` with a runtime check that allow the records the check
  should forbid; and CVE-2026-137159 (GHSA-hg4m-9gg5-r5hj), an atomic bulk
  update or destroy whose filter looks at related records that the actor
  cannot read, and so tells which of them exist by the rows it changes.
  `mix.exs` now asks for Ash 3.39 or later. No step is needed at the
  upgrade.
- MDEx, the library that reads the Markdown of comments and of the
  answers of Ruby, is now 0.15.0. Version 0.14.9 had ten advisories
  (EEF-CVE-2026-129522, -131906, -134915, -134916, -135699, -135775,
  -136129, -136130, -136268, -137162), most of them a text that makes the
  parse or a conversion take a very long time. Four of them are in the
  closing of Markdown left open, which the answers of Ruby use: an answer
  with such a text could hold the server's processor for a long time. The
  others are in outputs that Rescord does not use (Slack, Quill Delta and
  `MDEx.stream/2`). No step is needed at the upgrade.
- The photos of a transfer file from another server are written again
  from their pixels after the import, with no metadata and nothing after
  the image, as each photo that a person sends already is, and its PDFs
  go to the virus scan when it is on. Until that check ends, its files do
  not open, and the page says so. A file that fails keeps each file of
  the copy closed, with the reason; the receiver can decline the
  transfer, or check the files again after the scan did not answer
  (issue 37, ADR 0113).
- A journal photo that Rescord 0.1.0 kept as it was sent, with its EXIF
  block and the GPS position where it was taken, is cleaned after the
  upgrade by a job, as each photo has been since 0.2.0: the file is
  written again with no metadata, and its copies in the transfers on the
  server too. See the upgrade notes for what the job cannot reach
  (issue 34).
- Each page now has a strict Content-Security-Policy (ADR 0115): a page
  runs only the scripts of the site and loads only its styles, fonts and
  images, and a form sends only to the site. The words that people write
  were escaped already; the policy is a second wall behind that, so a
  script or an image of another site that got into a page does not run
  or load. Each page also has a Permissions-Policy that turns off the
  camera, the microphone, the location, payment and USB for scripts. A
  photo from the camera of a phone still works: that is a file of the
  form.
  Oban Web, for root users, gets a nonce for its own script and allows
  the `style` attributes of its bars.
- One person sends 10 comments in a minute and 50 invitations in an hour
  at most (ADR 0115), so a member cannot send notifications or email
  without end. The limit of sign-in links for one client now counts an
  IPv6 network of 64 bits as one client, as one home or server has. The
  socket of the pages takes a message of 1 MB at most.
- Each rate limit now counts the calls of the last period, at each call
  (ADR 0115). Before, the count started again at the turn of each
  period, so twice the limit could pass in a few seconds across the turn.
- The history of a record is closed to each request that asks for it by
  itself. Rescord keeps each change of a record as a version, and the
  versions had no rule of their own about who reads them. A page shows the
  history of a resident only after the resident has passed the rules of
  the role of the person, and that stays so. No page read the versions
  another way: this closes the gap before a page or an interface could use
  it. No step is needed at the upgrade.
- The log no longer holds what a person typed when a page stops with a
  fault. Before, the line of such a fault held the last message of the
  page: the fields of the form that the person had sent, or a record
  that the page was told about. Now it holds the shape of that message,
  and still the function and the line of the fault. Two lines of the log
  about the routines, and the page of the export, could show the message
  of an error, which can name a value of a record. They now name the
  kind of the error. A log from before this version can hold such lines:
  keep it as private as the database, or delete it. No step is needed at
  the upgrade.

## [0.2.0] - 2026-11-28

### Upgrade notes

- **Migrations.** The first start of this version runs each of these by
  itself. Make a backup first, as `docs/self-hosting.md` says. These
  notes first said "a migration of the database": this release has none.
  - `20261125120000_give_administrators_the_export`, in each
    organisation: gives the role of the administrators the power
    `export`, for the export of the data. No other row changes.
  - `20261126230812_photos`, in each organisation: adds the tables of the
    photos, the albums and the profile pictures, and a column for the
    thumbnail of a file of the journal. It changes no row.
- No new setting is needed. `RESCORD_PHOTO_SLOTS` and
  `RESCORD_BACKUP_KEEP_DAYS` are new, and each has a default.
- To get the backups of each day: with Docker Compose, take the new
  `compose.yaml` and `backup.sh` of `deploy/compose`; from the tarball,
  install the two units `rescord-backup` of `deploy/systemd`. The NixOS
  module turns them on by itself. `docs/self-hosting.md`, "Back up", has
  the steps.

### Added

- `bin/move-storage disk s3`, or `s3 disk`, copies the files of a server
  from its directory into a bucket of S3, or back, for a server that
  changes `RESCORD_STORAGE`. It reads each copy back and compares it,
  copies only what is missing when it runs again, and deletes nothing.
  `docs/self-hosting.md` has the steps.
- The tab of a browser shows the mark of Rescord, in the colour of the
  light or of the dark scheme, and a home screen shows it too.
- A transfer of a resident can carry its photos, its albums and its
  profile picture, as a part that the sender ticks, on one server and in a
  transfer file. The refuge that receives sees them on the page of the
  copy.
- Each resident has photos, with a caption and a date, in albums, and a
  profile picture that its page and the list of the residents show. The
  photos of its journal entries are among them, with a link to each entry.
  Rescord removes the metadata of each photo, the GPS position with the
  rest, turns it as the camera recorded, and makes a thumbnail, with
  libvips through the package `image`. A photo attached to a journal entry
  gets the same treatment. Rescord works on two photos at the same time,
  and the others wait for their turn, so a batch of large photos does not
  fill the memory of a small server. `RESCORD_PHOTO_SLOTS` sets the number.
- An administrator exports the data of an organisation as one ZIP of CSV
  files, as it stood at the end of a chosen day, with a README. The power
  `export` can go to another role.
- `bin/check` says whether a server is ready: the database, the
  migrations, the store, the SMTP server, and a test email.
- Backups each day in each way of installing, and `bin/restore` to put one
  back.
- `bin/check` and the page of a root user say which version of Rescord the
  server runs.

### Changed

- Rescord is mobile first (ADR 0061). On a phone the site menu is one bar
  with the button "Menu", which opens the menu below it, and the bar stays
  at the top of the screen. The menu took five lines of each page before.
  On a wide screen the menu is two rows: the name of the site and the
  account, then the parts of the organisation, so a long email address no
  longer wraps it. The menu marks the part that the page is in. A field
  for a number asks a phone for its keyboard of digits.
- On a phone each row of a table is a card, with the name of the column
  before each value, and no page scrolls sideways at a width of 320px.
  Each button, field, summary and tick box is 44px high or more, on each
  screen, and the text of a field is 16px, so Safari on a phone does not
  make the page larger at a focus. The photos of a resident are two
  columns on a phone, a flash message is at the foot of the screen there,
  and the button of a form is as wide as the form.
- The versions of Rescord follow Semantic Versioning, and this file follows
  Keep a Changelog, with the notes of an upgrade first (ADR 0060). A
  release now runs the tests too, before it publishes anything.
- Each release now tests an upgrade from the last release, with its data,
  before it publishes anything.
- CI fails on a dependency with a security advisory, and Dependabot
  proposes updates each week.
- The dependencies are at their newest versions of 24 November 2026:
  Ash 3.38, Phoenix LiveView 1.2.15, Postgrex 0.23, PostgreSQL 18.7, and
  Debian 13 of 23 November 2026 in the image.

### Security

- Phoenix LiveView 1.2.14. In 1.2.13, a join of a page without a URL
  skipped the `on_mount` hooks of its `live_session`, which find the member
  and the role on the pages of an organisation.
- Erlang/OTP 29.1.3 in the image, the tarball and the Nix package, for nine
  CVEs, three of them in `binary_to_term`. db_connection 2.10.3 for
  EEF-CVE-2026-133555, and Ash 3.38.1 for EEF-CVE-2026-120299, which
  Rescord did not reach.

## [0.1.0] - 2026-11-20

The first release, for a rescue that runs Rescord on a server of its own.

### Added

- The sign-in by a link in an email, with no password. A link works one
  time, the answer to a request does not say whether an address has an
  account, and each address and each client has a limit.
- A root user, made by a command when Rescord is first deployed. A root user
  makes organisations and invites their administrators, and an administrator
  invites the members.
- Each organisation keeps its data in a schema of its own, and defines its
  roles, with the powers of each.
- The residents, with their history: names, breeds, colours, temperaments,
  desex status, families and groups.
- The housing as a tree of locations, and the placement of each resident or
  group.
- The journal of each resident, with medical entries, and photos and PDFs
  attached to an entry.
- The tasks and the routines that make them, and the inventory: items, lots,
  suppliers, stock movements, units and reorder levels.
- The timeline of a resident.
- Transfers of a resident between partner refuges, on one server or between
  two servers by a signed and encrypted file.
- A Docker image for amd64 and arm64, with a Compose file of PostgreSQL 18,
  Rescord and Caddy.
- A Nix flake with a package and a NixOS module.
- A tarball for amd64 and arm64, with a systemd unit.
- The mail goes through any SMTP server, and the files go to a directory or
  to a service that is compatible with S3, with the bucket in the path or
  in the host.
- Rescord counts the limits of the sign-in by the address of the client
  behind a trusted reverse proxy.
- `docs/self-hosting.md` lists each setting, and says how to back up and
  upgrade.

[Unreleased]: https://github.com/rellen/rescord/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/rellen/rescord/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/rellen/rescord/releases/tag/v0.1.0
