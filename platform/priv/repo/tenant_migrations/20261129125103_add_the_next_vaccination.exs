defmodule Rescord.Repo.TenantMigrations.AddTheNextVaccination do
  @moduledoc """
  Adds the booster of a vaccination (ADR 0134): the column `next_due_on` of
  `vaccinations`, the day the next one is due, and the column
  `vaccination_id` of `tasks`, the vaccination whose booster a task gives.

  It changes no row. Both columns are empty in each row that is there: no
  vaccination has a due day, so no booster is due after the upgrade.

  `down` removes both columns, with each due day and each link from a task
  to its vaccination.
  """

  use Ecto.Migration

  def up do
    alter table(:tasks, prefix: prefix()) do
      add :vaccination_id, :uuid
    end

    alter table(:vaccinations, prefix: prefix()) do
      add :next_due_on, :date
    end
  end

  def down do
    alter table(:vaccinations, prefix: prefix()) do
      remove :next_due_on
    end

    alter table(:tasks, prefix: prefix()) do
      remove :vaccination_id
    end
  end
end
