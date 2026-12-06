defmodule Rescord.Tasks.Changes.StopRun do
  @moduledoc """
  After a run of a plan stops (ADR 0141), cancels each of its tasks that is
  due after now, in the same transaction. A task that is done, skipped, or
  due before now stays: a member finishes or skips it.
  """

  use Ash.Resource.Change

  alias Rescord.Tasks.Task

  require Ash.Query

  @impl true
  def change(changeset, _opts, context) do
    Ash.Changeset.after_action(changeset, fn changeset, run ->
      internal = [
        actor: context.actor,
        tenant: changeset.tenant,
        context: Rescord.Correlation.context(changeset),
        authorize?: false
      ]

      now = run.stopped_at

      Task
      |> Ash.Query.filter(plan_run_id == ^run.id and state == :due and due_at > ^now)
      |> Ash.read!(internal)
      |> Enum.reduce_while({:ok, run}, fn task, ok ->
        case Ash.destroy(task, [action: :cancel] ++ internal) do
          :ok -> {:cont, ok}
          {:error, error} -> {:halt, {:error, error}}
        end
      end)
    end)
  end
end
