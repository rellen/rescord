defmodule Rescord.Repo.TenantMigrations.AddTimelineIndexes do
  @moduledoc """
  Adds the indexes that the timeline of a resident reads with (issue 45):
  `journal_entries (resident_id, happened_at)`, for the newest entries of
  a resident, and `episodes (resident_id)` and `allergies (resident_id)`,
  for the versions of its conditions and its allergies.

  It changes no row. Each index takes a `SHARE` lock on its table until the
  migration of the organisation commits, before the server answers; each is
  built in each organisation, in one pass over its table.

  `down` drops the indexes.
  """

  use Ecto.Migration

  def up do
    create index(:episodes, [:resident_id])

    create index(:journal_entries, [:resident_id, :happened_at])

    create index(:allergies, [:resident_id])
  end

  def down do
    drop_if_exists index(:allergies, [:resident_id])

    drop_if_exists index(:journal_entries, [:resident_id, :happened_at])

    drop_if_exists index(:episodes, [:resident_id])
  end
end
