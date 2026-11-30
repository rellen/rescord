defmodule Rescord.Repo.TenantMigrations.AddMorningList do
  @moduledoc """
  Adds the morning list (issue 46, ADR 0143): the hour of a preference of
  notifications, and the day on which the job last made the list. Each
  new column takes null, and a preference that is there is of another
  kind, so the migration changes no row.

  `down` deletes the morning lists and their notifications first: the
  release before knows no such kind.
  """

  use Ecto.Migration

  def up do
    alter table(:notification_preferences, prefix: prefix()) do
      add :hour, :bigint
      add :last_sent_on, :date
    end
  end

  def down do
    execute("DELETE FROM \"#{prefix()}\".\"notifications\" WHERE kind = 'digest'")

    execute(
      "DELETE FROM \"#{prefix()}\".\"notification_preferences\" WHERE kind = 'digest'"
    )

    alter table(:notification_preferences, prefix: prefix()) do
      remove :last_sent_on
      remove :hour
    end
  end
end
