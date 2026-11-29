defmodule Rescord.Repo.TenantMigrations.AddTheCourseOfAPrescription do
  @moduledoc """
  Adds the course of a prescription (ADR 0132): the column `course` of
  `prescriptions`, short or long-term.

  It changes no row. The column is empty in each prescription that is
  there, which says that nobody said: the care check `open_courses` lists
  each of them with no last day that started more than 30 days ago.

  `down` removes the column, with each course that the members chose.
  """

  use Ecto.Migration

  def up do
    alter table(:prescriptions, prefix: prefix()) do
      add :course, :text
    end
  end

  def down do
    alter table(:prescriptions, prefix: prefix()) do
      remove :course
    end
  end
end
