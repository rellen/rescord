defmodule Rescord.Repo.TenantMigrations.AddAnIndexOfTheSubjectsOfAResident do
  @moduledoc """
  Adds an index on `task_subjects (resident_id)`, for the tasks of one
  resident on its page (issue 43).

  It changes no row. The index takes a `SHARE` lock on the table until the
  migration of the organisation commits, before the server answers; it is
  built in each organisation, in one pass over its subjects.

  `down` drops the index.
  """

  use Ecto.Migration

  def up do
    create index(:task_subjects, [:resident_id])
  end

  def down do
    drop_if_exists index(:task_subjects, [:resident_id])
  end
end
