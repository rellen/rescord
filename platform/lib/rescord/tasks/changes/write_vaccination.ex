defmodule Rescord.Tasks.Changes.WriteVaccination do
  @moduledoc """
  Writes a journal entry for the booster when a member completes a task
  that names a vaccination (ADR 0134), as `Rescord.Tasks.Changes.WriteDose`
  does for a dose. The entry is for the resident of the vaccination, with
  the same vaccine, at the time that the task was completed, so it answers
  the due day of the vaccination. It gives no next due day: the member
  corrects the entry when the vet gave one.

  The entry is written as the actor, who is its author. A fault in it stops
  the completion.
  """

  use Ash.Resource.Change

  alias Rescord.Journal
  alias Rescord.Tasks.Errors.NoVaccination

  @impl true
  def change(changeset, _opts, context) do
    Ash.Changeset.after_action(changeset, fn changeset, task ->
      case task.vaccination_id do
        nil -> {:ok, task}
        vaccination_id -> write(vaccination_id, task, changeset, context.actor)
      end
    end)
  end

  defp write(vaccination_id, task, changeset, actor) do
    # The entry and its details share the correlation id of the completion
    # (ADR 0101).
    options = [
      actor: actor,
      tenant: changeset.tenant,
      context: Rescord.Correlation.context(changeset)
    ]

    with {:ok, %{entry: %{} = entry} = vaccination} <-
           Journal.vaccination_with_entry(vaccination_id, options),
         {:ok, _booster} <-
           Journal.write_entry(
             %{
               resident_id: entry.resident_id,
               kind: :vaccination,
               vaccine: vaccination.vaccine,
               note: task.note || "From the task: #{task.title}",
               happened_at: task.finished_at
             },
             options
           ) do
      {:ok, task}
    else
      {:ok, _none} -> {:error, NoVaccination.exception()}
      {:error, error} -> {:error, error}
    end
  end
end
