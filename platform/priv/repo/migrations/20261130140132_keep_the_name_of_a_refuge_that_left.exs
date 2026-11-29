defmodule Rescord.Repo.Migrations.KeepTheNameOfARefugeThatLeft do
  @moduledoc """
  The deletion of an organisation (issue 50, ADR 0138): two empty columns
  of the transfers, `from_name` and `to_name`. When a refuge leaves the
  server, each transfer between it and a partner on this server that the
  partner accepted stays with the partner, with no id of the refuge that
  left and with its name in one of these columns. It changes no row: no
  organisation has been deleted before this version.

  The way back (`down`) drops the two columns, and the names of the
  refuges that left with them.
  """

  use Ecto.Migration

  def up do
    alter table(:transfers) do
      add :from_name, :text
      add :to_name, :text
    end
  end

  def down do
    alter table(:transfers) do
      remove :to_name
      remove :from_name
    end
  end
end
