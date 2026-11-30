defmodule Rescord.Repo.TenantMigrations.AddTaskPlans do
  @moduledoc """
  Adds the plans of care (issue 46, ADR 0141): the table `task_plans` of
  the plans, the table `plan_runs` of a plan applied to one resident, a
  table of versions for each, and the column `plan_run_id` of a task with
  its index. Each table is new and each new column takes null, so the
  migration changes no row.
  """

  use Ecto.Migration

  def up do
    create table(:plan_runs, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :resident_id, :uuid, null: false
      add :starts_on, :date, null: false
      add :plan_name, :text, null: false
      add :steps, {:array, :map}, null: false
      add :stopped_at, :utc_datetime_usec

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :plan_id, :uuid, null: false
    end

    create index(:plan_runs, [:resident_id])

    create table(:task_plans, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
    end

    alter table(:plan_runs, prefix: prefix()) do
      modify :plan_id,
             references(:task_plans,
               column: :id,
               name: "plan_runs_plan_id_fkey",
               type: :uuid,
               prefix: prefix()
             )
    end

    alter table(:task_plans, prefix: prefix()) do
      add :name, :text, null: false
      add :note, :text
      add :steps, {:array, :map}, null: false

      add :inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :archived_at, :utc_datetime_usec
    end

    create table(:plan_runs_versions, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :version_action_type, :text, null: false
      add :version_action_name, :text, null: false
      add :correlation_id, :uuid
      add :operation_id, :uuid
      add :causation_id, :uuid

      add :version_source_id,
          references(:plan_runs,
            column: :id,
            name: "plan_runs_versions_version_source_id_fkey",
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
            name: "plan_runs_versions_user_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :nothing,
            on_update: :update_all
          )
    end

    create index(:plan_runs_versions, [:correlation_id], where: "correlation_id IS NOT NULL")

    alter table(:tasks, prefix: prefix()) do
      add :plan_run_id,
          references(:plan_runs,
            column: :id,
            name: "tasks_plan_run_id_fkey",
            type: :uuid,
            prefix: prefix()
          )
    end

    create index(:tasks, [:plan_run_id])

    create table(:task_plans_versions, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :version_action_type, :text, null: false
      add :version_action_name, :text, null: false
      add :correlation_id, :uuid
      add :operation_id, :uuid
      add :causation_id, :uuid

      add :version_source_id,
          references(:task_plans,
            column: :id,
            name: "task_plans_versions_version_source_id_fkey",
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
            name: "task_plans_versions_user_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :nothing,
            on_update: :update_all
          )
    end

    create index(:task_plans_versions, [:correlation_id], where: "correlation_id IS NOT NULL")
  end

  def down do
    drop_if_exists index(:task_plans_versions, [:correlation_id])

    drop constraint(:task_plans_versions, "task_plans_versions_user_id_fkey")

    drop constraint(:task_plans_versions, "task_plans_versions_version_source_id_fkey")

    drop table(:task_plans_versions, prefix: prefix())

    drop_if_exists index(:tasks, [:plan_run_id])

    drop constraint(:tasks, "tasks_plan_run_id_fkey")

    alter table(:tasks, prefix: prefix()) do
      remove :plan_run_id
    end

    drop_if_exists index(:plan_runs_versions, [:correlation_id])

    drop constraint(:plan_runs_versions, "plan_runs_versions_user_id_fkey")

    drop constraint(:plan_runs_versions, "plan_runs_versions_version_source_id_fkey")

    drop table(:plan_runs_versions, prefix: prefix())

    alter table(:task_plans, prefix: prefix()) do
      remove :archived_at
      remove :inserted_at
      remove :steps
      remove :note
      remove :name
    end

    drop constraint(:plan_runs, "plan_runs_plan_id_fkey")

    alter table(:plan_runs, prefix: prefix()) do
      modify :plan_id, :uuid
    end

    drop table(:task_plans, prefix: prefix())

    drop_if_exists index(:plan_runs, [:resident_id])

    drop table(:plan_runs, prefix: prefix())
  end
end
