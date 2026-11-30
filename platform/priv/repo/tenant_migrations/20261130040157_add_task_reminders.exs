defmodule Rescord.Repo.TenantMigrations.AddTaskReminders do
  @moduledoc """
  Adds the reminder of a task (issue 46, ADR 0142): the lead
  `remind_before` of a routine and of a task, `reminded_at` of a task with
  a partial index of the reminders that wait, and a task as the subject of
  a notification, with a check that holds the subject to the kind. Each
  new column takes null, and each notification that is there names a
  comment and passes the check, so the migration changes no row.

  `down` deletes the reminders and their preferences first: a
  notification with no comment cannot stay when `comment_id` takes null no
  more, and the release before knows no kind `due`.
  """

  use Ecto.Migration

  def up do
    alter table(:routines, prefix: prefix()) do
      add :remind_before, :bigint
    end

    alter table(:tasks, prefix: prefix()) do
      add :remind_before, :bigint
      add :reminded_at, :utc_datetime_usec
    end

    create index(:tasks, [:due_at],
             name: "tasks_to_remind_index",
             where: "state = 'due' AND remind_before IS NOT NULL AND reminded_at IS NULL"
           )

    alter table(:notifications, prefix: prefix()) do
      add :task_id,
          references(:tasks,
            column: :id,
            name: "notifications_task_id_fkey",
            type: :uuid,
            prefix: prefix(),
            on_delete: :delete_all
          )

      modify :comment_id, :uuid, null: true
    end

    create constraint(:notifications, :notifications_subject_of_kind,
             check: """
               (kind IN ('told', 'comment') AND comment_id IS NOT NULL AND task_id IS NULL)
             OR (kind = 'due' AND task_id IS NOT NULL AND comment_id IS NULL)
             OR (kind = 'digest' AND comment_id IS NULL AND task_id IS NULL)

             """
           )

    create index(:notifications, [:task_id])
  end

  def down do
    execute("DELETE FROM \"#{prefix()}\".\"notifications\" WHERE comment_id IS NULL")

    execute(
      "DELETE FROM \"#{prefix()}\".\"notification_preferences\" WHERE kind = 'due'"
    )

    drop_if_exists index(:notifications, [:task_id])

    drop_if_exists constraint(:notifications, :notifications_subject_of_kind)

    drop constraint(:notifications, "notifications_task_id_fkey")

    alter table(:notifications, prefix: prefix()) do
      modify :comment_id, :uuid, null: false
      remove :task_id
    end

    drop_if_exists index(:tasks, [:due_at], name: "tasks_to_remind_index")

    alter table(:tasks, prefix: prefix()) do
      remove :reminded_at
      remove :remind_before
    end

    alter table(:routines, prefix: prefix()) do
      remove :remind_before
    end
  end
end
