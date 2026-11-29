defmodule Rescord.Repo.TenantMigrations.AddShifts do
  @moduledoc """
  Adds the shifts of the roster (ADR 0139), and the table of their
  history. Both are new and empty: it changes no row.
  """

  use Ecto.Migration

  def up do
    create table(:shifts_versions, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :version_action_type, :text, null: false
      add :version_action_name, :text, null: false
      add :correlation_id, :uuid
      add :operation_id, :uuid
      add :causation_id, :uuid
      add :version_source_id, :uuid, null: false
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
            name: "shifts_versions_user_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :nothing,
            on_update: :update_all
          )
    end

    create table(:shifts, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
    end

    alter table(:shifts_versions, prefix: prefix()) do
      modify :version_source_id,
             references(:shifts,
               column: :id,
               name: "shifts_versions_version_source_id_fkey",
               type: :uuid,
               prefix: prefix()
             )
    end

    create index(:shifts_versions, [:correlation_id], where: "correlation_id IS NOT NULL")

    alter table(:shifts, prefix: prefix()) do
      add :name, :text, null: false
      add :note, :text
      add :location, :text
      add :pattern, :text, null: false
      add :every, :bigint
      add :weekdays, {:array, :bigint}, null: false, default: []
      add :starts_on, :date, null: false
      add :ends_on, :date
      add :start_time, :time, null: false
      add :end_time, :time, null: false
      add :needed, :bigint, null: false, default: 1
      add :archived_at, :utc_datetime_usec
    end
  end

  def down do
    alter table(:shifts, prefix: prefix()) do
      remove :archived_at
      remove :needed
      remove :end_time
      remove :start_time
      remove :ends_on
      remove :starts_on
      remove :weekdays
      remove :every
      remove :pattern
      remove :location
      remove :note
      remove :name
    end

    drop_if_exists index(:shifts_versions, [:correlation_id])

    drop constraint(:shifts_versions, "shifts_versions_user_id_fkey")

    drop constraint(:shifts_versions, "shifts_versions_version_source_id_fkey")

    alter table(:shifts_versions, prefix: prefix()) do
      modify :version_source_id, :uuid
    end

    drop table(:shifts, prefix: prefix())

    drop table(:shifts_versions, prefix: prefix())
  end
end
