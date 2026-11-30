defmodule Rescord.Repo.TenantMigrations.AddTaskPriority do
  @moduledoc """
  Adds the priority of a task and of a routine (issue 46, ADR 0140). Each
  row that is there gets `normal`, the value of every task before: no
  task changes its place on a page.
  """

  use Ecto.Migration

  def up do
    alter table(:routines, prefix: prefix()) do
      add :priority, :text, null: false, default: "normal"
    end

    alter table(:tasks, prefix: prefix()) do
      add :priority, :text, null: false, default: "normal"
    end
  end

  def down do
    alter table(:tasks, prefix: prefix()) do
      remove :priority
    end

    alter table(:routines, prefix: prefix()) do
      remove :priority
    end
  end
end
