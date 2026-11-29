# ADR 0138: Delete an organisation and all its data

Status: accepted. Issue 50 is the design. The maintainer kept each of its
ten judgement calls as written, and confirmed call 6, on 28 November
2026. Each part is built, in the six steps of the issue. It replaces the line of ADR 0011 on the removal of an organisation,
and adds to ADR 0042, ADR 0050, ADR 0054 and ADR 0105.

## Context

A refuge closes, merges with another, moves to a server of its own, or
tried Rescord and left. Its records name people and animals, and the
operator must be able to remove them all when the refuge asks. ADR 0011
said "To remove an organisation and its data, drop its schema", and
nothing did it. The data of one organisation is in its schema, in shared
tables, in the store of files, in the jobs and in the backups. A schema
dropped by hand leaves rows that block on a foreign key, private keys
with no owner, files that no record names, and transfers that the
partner still reads. AshPostgres makes the schema of an organisation on
a create (`manage_tenant`), and does nothing to it on a destroy.

## Decision

1. **One command of the release, for a root user, and no page.**
   `bin/delete-organisation <short name or id> --as <root user>` runs
   `Rescord.Release.delete_organisation/2`; the NixOS module installs it
   as `rescord-delete-organisation`. `--as` names a root user of this
   server, and any other address is refused.
2. **A dry run first, and its code.** With no `--delete`, the command
   changes nothing and prints counts, and no name of a person or a
   resident (`Rescord.Deletion.plan/1`): the rows of each table of the
   schema, the members and the accounts that go, the rows of each shared
   table that go and that stay, the files under the id and their size,
   the jobs by worker, the partners on this server by short name with the
   transfers that stay with them, the partners on other servers, and what
   stays in the backups. It ends with a code: the first 8 hex digits of
   the SHA-256 of the id and each count. `--delete <code>` must give that
   code, and the command asks for it again inside the transaction, so a
   record that changed in between makes it refuse.
3. **An export first.** `--delete` needs `--export-to DIR` or
   `--no-export`. The command writes the ZIP of ADR 0054 as of today, as
   the root user, and copies each file under the id into `DIR/files/`,
   each with mode 0600, into a directory that is empty or new. A failed
   export stops the deletion. There is no dump: the image has a `pg_dump`
   that cannot read PostgreSQL 18 (ADR 0050).
4. **One transaction for the database**, in `Ash.transact/3` with one
   correlation id (ADR 0101): lock the row of the organisation; refuse
   when a job of the organisation runs; delete each other job whose
   arguments hold the id; settle the partnerships and the transfers
   (point 5); delete the remote partners, their versions and the refuge
   keys, and the fault samples of the organisation; take the id off the
   faults; erase the accounts of point 6; `DROP SCHEMA org_<id> CASCADE`;
   delete the versions of the organisation and its row with the new
   action `destroy` of `Organisation`, which has the root bypass and no
   other policy, and writes no version. `health_results` cascades.
5. **Partners and transfers, from the other side.** Each partnership of
   the organisation goes. A transfer between it and a refuge of this
   server that the other refuge accepted stays: the copy is the record of
   the partner (ADR 0042). Its id of the refuge that left becomes empty,
   and `from_name` or `to_name` keeps the name.
   `RescordWeb.TransferWords.other/2` says "Wattle Creek (no longer on
   this server)". Each other transfer goes: waiting, sending, failed,
   declined, withdrawn, exports and imports.
6. **The accounts.** A user whose only member rows, current or former,
   are in this organisation, and who is no root user, loses the account
   as in ADR 0105 (`Rescord.Privacy.forget_account/2`). A row that an
   erasure in another organisation left does not count: it holds no data
   of the person. Each other user keeps the account. No email goes.
7. **The files.** After the commit, the command writes the marker
   `<id>/deleted` (the id, the day and the id of the root user, no name)
   and deletes each other key under `<id>/`. A second run with the id in
   place of the short name finishes a run that stopped. `Storage.Compare`
   counts the marker as named.
8. **Backups.** A dump from before holds the organisation until it is
   older than `RESCORD_BACKUP_KEEP_DAYS`. With `RESCORD_BACKUP_DIR` set
   and writable, the command deletes `files/<id>/` there; otherwise it
   prints the path. A bucket of S3 keeps old versions as long as its
   provider does. `bin/restore` runs `bin/reapply-deletions` before
   `bin/reapply-erasures`: for each marker whose organisation the
   restored database holds, it runs points 4 and 7 again with no export.
9. **What Rescord cannot reach** is named by the command and the docs:
   downloaded exports and reports, transfer files on other servers,
   hosted calendars that copied a feed, the provider of Ruby, the mail
   provider, and the log, which holds ids only (ADR 0077).
10. **A guard.** `Rescord.Deletion.shared_tables/0` names each table of
    the schema `public` that holds rows of an organisation, with how
    point 4 deletes them, and `other_tables/0` each table that holds
    none, with why. `Rescord.DeletionTest` fails for a table in neither,
    so a new shared table needs a decision.

## Consequences

- A deletion cannot be undone. The export is what the refuge keeps, and
  the law may make it keep its money records (ADR 0105): the export
  holds them.
- The partner keeps its copy of each accepted transfer, with its files
  under its own id, and reads the old name of the refuge.
- The tables of the faults (ADR 0125) hold an organisation too, though
  issue 50 did not list them: the samples of the organisation go, and a
  fault keeps its count with no organisation.
- The NixOS test runs the dry run. A deletion itself is tested in
  `Rescord.DeletionTest`, as the tests of `bin/reapply-erasures` are.
