defmodule Rescord.Tasks.Validations.TasksOfPlan do
  @moduledoc """
  Refuses a plan whose steps make more tasks than `most` for one resident
  (ADR 0141): the sum of the days in a row of each step.
  """

  use Ash.Resource.Validation

  @impl true
  def init(opts), do: {:ok, opts}

  @impl true
  def validate(changeset, opts, _context) do
    steps = Ash.Changeset.get_attribute(changeset, :steps) || []
    count = steps |> Enum.map(&(&1.days || 1)) |> Enum.sum()

    if count <= opts[:most] do
      :ok
    else
      {:error,
       Ash.Error.Changes.InvalidAttribute.exception(
         field: :steps,
         message: "make %{count} tasks, and a plan makes %{most} at most",
         vars: [count: count, most: opts[:most]]
       )}
    end
  end
end
