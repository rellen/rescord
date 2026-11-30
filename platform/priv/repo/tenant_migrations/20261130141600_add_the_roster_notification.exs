defmodule Rescord.Repo.TenantMigrations.AddTheRosterNotification do
  @moduledoc """
  Adds a shift as what a notification is about (issue 47, ADR 0139): the
  notification `:roster`, "A shift that you signed up for changed", with
  its index, and the check that holds the subject to the kind with the
  new kind. The new column takes null, and each notification that is
  there names no shift and passes the check, so the migration changes no
  row.

  `down` deletes the notifications `:roster` and their preferences first:
  the release before knows no kind `roster`.
  """

  use Ecto.Migration

  def up do
    alter table(:notifications, prefix: prefix()) do
      add :shift_id,
          references(:shifts,
            column: :id,
            name: "notifications_shift_id_fkey",
            type: :uuid,
            prefix: prefix(),
            on_delete: :delete_all
          )
    end

    drop_if_exists constraint(:notifications, :notifications_subject_of_kind)

    create constraint(:notifications, :notifications_subject_of_kind,
             check: """
               (kind IN ('told', 'comment') AND comment_id IS NOT NULL AND task_id IS NULL AND shift_id IS NULL)
             OR (kind = 'due' AND task_id IS NOT NULL AND comment_id IS NULL AND shift_id IS NULL)
             OR (kind = 'roster' AND shift_id IS NOT NULL AND comment_id IS NULL AND task_id IS NULL)
             OR (kind = 'digest' AND comment_id IS NULL AND task_id IS NULL AND shift_id IS NULL)

             """
           )

    create index(:notifications, [:shift_id])
  end

  def down do
    execute("DELETE FROM \"#{prefix()}\".\"notifications\" WHERE kind = 'roster'")

    execute(
      "DELETE FROM \"#{prefix()}\".\"notification_preferences\" WHERE kind = 'roster'"
    )

    drop_if_exists index(:notifications, [:shift_id])

    drop_if_exists constraint(:notifications, :notifications_subject_of_kind)

    create constraint(:notifications, :notifications_subject_of_kind,
             check: """
               (kind IN ('told', 'comment') AND comment_id IS NOT NULL AND task_id IS NULL)
             OR (kind = 'due' AND task_id IS NOT NULL AND comment_id IS NULL)
             OR (kind = 'digest' AND comment_id IS NULL AND task_id IS NULL)

             """
           )

    drop constraint(:notifications, "notifications_shift_id_fkey")

    alter table(:notifications, prefix: prefix()) do
      remove :shift_id
    end
  end
end
