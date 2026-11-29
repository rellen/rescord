defmodule Rescord.Repo.TenantMigrations.AddSavedViews do
  @moduledoc """
  Adds the table `saved_views` of the organisation (ADR 0137): the view of
  the residents or of the tasks that each member keeps, with one row for a
  person and a list at most.

  It changes no row. The table is empty after the upgrade, so each list
  opens as before until a member saves a view.

  `down` removes the table, with each view that the members saved.
  """

  use Ecto.Migration

  def up do
    create table(:saved_views, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :user_id, :uuid, null: false
      add :list, :text, null: false
      add :params, :map, null: false, default: %{}

      add :updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
    end

    create unique_index(:saved_views, [:user_id, :list], name: "saved_views_one_list_index")
  end

  def down do
    drop_if_exists unique_index(:saved_views, [:user_id, :list],
                     name: "saved_views_one_list_index"
                   )

    drop table(:saved_views, prefix: prefix())
  end
end
