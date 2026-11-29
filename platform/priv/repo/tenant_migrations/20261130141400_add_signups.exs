defmodule Rescord.Repo.TenantMigrations.AddSignups do
  @moduledoc """
  Adds the sign-ups of the roster: a person on one occurrence of a shift
  (ADR 0139), with the table of their history. Both are new and empty: it
  changes no row.
  """

  use Ecto.Migration

  def up do
    create table(:signups, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :day, :date, null: false
      add :user_id, :uuid, null: false

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :shift_id,
          references(:shifts,
            column: :id,
            name: "signups_shift_id_fkey",
            type: :uuid,
            prefix: prefix()
          ), null: false

      add :archived_at, :utc_datetime_usec
    end

    create unique_index(:signups, [:shift_id, :day, :user_id],
             name: "signups_one_signup_index",
             where: "(archived_at IS NULL)"
           )

    create index(:signups, [:shift_id, :day])

    create index(:signups, [:user_id, :day])

    create table(:signups_versions, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :version_action_type, :text, null: false
      add :version_action_name, :text, null: false
      add :correlation_id, :uuid
      add :operation_id, :uuid
      add :causation_id, :uuid

      add :version_source_id,
          references(:signups,
            column: :id,
            name: "signups_versions_version_source_id_fkey",
            type: :uuid,
            prefix: prefix()
          ), null: false

      add :changes, :map

      add :version_inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :version_updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :user_id,
          references(:users,
            column: :id,
            name: "signups_versions_user_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :nothing,
            on_update: :update_all
          )
    end

    create index(:signups_versions, [:correlation_id], where: "correlation_id IS NOT NULL")
  end

  def down do
    drop_if_exists index(:signups_versions, [:correlation_id])

    drop constraint(:signups_versions, "signups_versions_user_id_fkey")

    drop constraint(:signups_versions, "signups_versions_version_source_id_fkey")

    drop table(:signups_versions, prefix: prefix())

    drop_if_exists index(:signups, [:user_id, :day])

    drop_if_exists index(:signups, [:shift_id, :day])

    drop constraint(:signups, "signups_shift_id_fkey")

    drop_if_exists unique_index(:signups, [:shift_id, :day, :user_id],
                     name: "signups_one_signup_index"
                   )

    drop table(:signups, prefix: prefix())
  end
end
