defmodule Rescord.Repo.TenantMigrations.AddShiftsToCalendarFeeds do
  @moduledoc """
  Adds the part `shifts` to the calendar feeds (ADR 0139): which shifts of
  the roster a feed holds. Each feed that is there gets `none`, so it
  holds what it held before, and no other value of a row changes.
  """

  use Ecto.Migration

  def up do
    alter table(:calendar_feeds, prefix: prefix()) do
      add :shifts, :text, null: false, default: "none"
    end
  end

  def down do
    alter table(:calendar_feeds, prefix: prefix()) do
      remove :shifts
    end
  end
end
