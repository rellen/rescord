defmodule Rescord.Tasks.Changes.ApplyPlan do
  @moduledoc """
  Applies a plan to a resident (ADR 0141): before the action it reads the
  plan and the resident as the actor, and copies the name and the steps of
  the plan into the run; after it, in the same transaction, it makes a task
  for each day of each step, through the action `from_plan` of the task.

  Day 0 is `starts_on` of the run. A step of day 3 at 08:00 with 2 days in
  a row makes a task at 08:00 on day 3 and on day 4, in the time zone of
  the organisation. Each task names the resident and the members of
  `assignee_ids`, or each member when there is none.
  """

  use Ash.Resource.Change

  alias Rescord.{Accounts, Residents}
  alias Rescord.Tasks.{Plan, Task}

  @impl true
  def change(changeset, _opts, context) do
    changeset
    |> Ash.Changeset.before_action(&copy_plan(&1, context))
    |> Ash.Changeset.after_action(&make_tasks(&1, &2, context))
  end

  defp copy_plan(changeset, context) do
    read = [
      actor: context.actor,
      tenant: changeset.tenant,
      context: Rescord.Correlation.context(changeset)
    ]

    plan_id = Ash.Changeset.get_argument(changeset, :plan_id)
    resident_id = Ash.Changeset.get_attribute(changeset, :resident_id)

    with {:plan, {:ok, %Plan{} = plan}} <-
           {:plan, Ash.get(Plan, plan_id, [not_found_error?: false] ++ read)},
         {:resident, {:ok, %{}}} <- {:resident, Residents.resident(resident_id, read)} do
      changeset
      |> Ash.Changeset.force_change_attribute(:plan_id, plan.id)
      |> Ash.Changeset.force_change_attribute(:plan_name, plan.name)
      |> Ash.Changeset.force_change_attribute(:steps, plan.steps)
    else
      {:plan, _none} ->
        Ash.Changeset.add_error(changeset, field: :plan_id, message: "is no plan")

      {:resident, _none} ->
        Ash.Changeset.add_error(changeset, field: :resident_id, message: "is no resident")
    end
  end

  defp make_tasks(changeset, run, context) do
    organisation = Accounts.organisation_of(changeset.to_tenant)
    assignee_ids = Ash.Changeset.get_argument(changeset, :assignee_ids) || []

    internal = [
      actor: context.actor,
      tenant: changeset.tenant,
      context: Rescord.Correlation.context(changeset),
      authorize?: false
    ]

    run.steps
    |> Enum.flat_map(fn step ->
      for offset <- 0..(step.days - 1), do: {step, Date.add(run.starts_on, step.day + offset)}
    end)
    |> Enum.reduce_while({:ok, run}, fn {step, day}, ok ->
      due_at = Accounts.local_instant(organisation, day, Time.truncate(step.time, :second))

      Task
      |> Ash.Changeset.for_create(
        :from_plan,
        %{
          plan_run_id: run.id,
          title: step.title,
          kind_id: step.kind_id,
          priority: step.priority,
          remind_before: step.remind_before,
          due_at: due_at,
          assignee_ids: assignee_ids,
          resident_ids: [run.resident_id]
        },
        internal
      )
      |> Ash.create()
      |> case do
        {:ok, _task} -> {:cont, ok}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end
end
