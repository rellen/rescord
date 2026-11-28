defmodule Rescord.Repo.Migrations.KeyboardShortcuts do
  @moduledoc """
  Adds the setting of the keyboard shortcuts of each user (issue 40): on
  by default, so each user that is there has them on. A constant default
  adds the column with no rewrite of the table. It changes no other value.
  """

  use Ecto.Migration

  def up do
    alter table(:users) do
      add :keyboard_shortcuts, :boolean, null: false, default: true
    end
  end

  def down do
    alter table(:users) do
      remove :keyboard_shortcuts
    end
  end
end
