defmodule Rescord.Repo.TenantMigrations.AddAllergies do
  @moduledoc """
  Adds the allergies and the reactions of a resident (ADR 0133): the table
  `allergies`, with its versions as rows of the same table.

  It changes no row: the table starts empty, so its foreign key holds.

  `down` removes the table, with each allergy that the members recorded.
  """

  use Ecto.Migration

  def up do
    create table(:allergies, primary_key: false, prefix: prefix()) do
      add :causation_id, :uuid
      add :operation_id, :uuid
      add :correlation_id, :uuid
      add :changes, :map
      add :version_action_name, :text
      add :version_action_type, :text
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()")
      add :substance, :text, null: false
      add :category, :text, null: false
      add :reaction, :text
      add :severe, :boolean, null: false, default: false
      add :certainty, :text, null: false, default: "confirmed"
      add :last_reacted_on, :date
      add :user_id, :uuid
      add :resident_id, :uuid, null: false
      add :valid_at, :tstzrange, null: false
    end

    execute(
      "ALTER TABLE \"#{prefix()}\".\"allergies\" ADD PRIMARY KEY (id, valid_at WITHOUT OVERLAPS)"
    )

    alter table(:allergies, prefix: prefix()) do
      add :archived_at, :utc_datetime_usec
    end

    create index(:allergies, [:correlation_id], where: "correlation_id IS NOT NULL")

    execute(
      "ALTER TABLE \"#{prefix()}\".\"allergies\" ADD CONSTRAINT allergies_resident_id_fkey FOREIGN KEY (resident_id, PERIOD valid_at) REFERENCES \"#{prefix()}\".\"residents\" (id, PERIOD valid_at)"
    )
  end

  def down do
    execute("ALTER TABLE \"#{prefix()}\".\"allergies\" DROP CONSTRAINT allergies_resident_id_fkey")

    drop_if_exists index(:allergies, [:correlation_id])

    alter table(:allergies, prefix: prefix()) do
      remove :archived_at
    end

    drop table(:allergies, prefix: prefix())
  end
end
