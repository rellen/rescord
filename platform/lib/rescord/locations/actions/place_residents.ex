defmodule Rescord.Locations.Actions.PlaceResidents do
  @moduledoc """
  Moves each resident that a person chose to one location (issue 49,
  ADR 0137): the action `:place_residents` of `Rescord.Locations.Placement`.

  Each resident goes through `Rescord.Locations.settle/3`, the act of the
  page of a location: a resident with a placement moves, and one with none
  gets one, so a resident that lived with its group gets a place of its
  own and the group stays where it is. The policies, the paper trail and
  the checks are those of one placement. The moves are one transaction
  with one correlation id (ADR 0101), at the instant `at` when it is given
  (now when it is not), and all or nothing: a refused resident stops them,
  and the error names it (`Rescord.Residents.Errors.ResidentRefused`). An
  id that names no resident that the actor can read does nothing.

  Returns the number of residents that moved or got a place. A resident
  that lives in the location already is left as it is, and counted.
  """

  use Ash.Resource.Actions.Implementation

  alias Rescord.{Accounts, Locations, Residents}
  alias Rescord.Locations.Placement
  alias Rescord.Residents.Errors.ResidentRefused

  @impl true
  def run(input, _opts, context) do
    location_id = Ash.ActionInput.get_argument(input, :location_id)
    ids = input |> Ash.ActionInput.get_argument(:resident_ids) |> Enum.uniq()
    at = Ash.ActionInput.get_argument(input, :at)

    opts =
      context
      |> Ash.Context.to_opts()
      |> Keyword.take([:actor, :tenant, :authorize?])
      |> Keyword.put(:context, Map.take(input.context, [:shared]))
      |> Rescord.Correlation.start()

    write_opts = if at, do: [as_of: at] ++ opts, else: opts

    Ash.transact(Placement, fn -> place(ids, location_id, opts, write_opts) end,
      tenant: opts[:tenant]
    )
    |> case do
      {:ok, {:ok, count}} -> {:ok, count}
      {:error, error} -> {:error, error}
    end
  end

  defp place(ids, location_id, opts, write_opts) do
    with {:ok, %{} = location} <- location(location_id, opts),
         {:ok, residents} <- residents(ids, opts) do
      Enum.reduce_while(residents, {:ok, 0}, fn resident, {:ok, count} ->
        case Locations.settle({:resident, resident.id}, location.id, write_opts) do
          {:ok, _placement} ->
            {:cont, {:ok, count + 1}}

          {:error, error} ->
            {:halt,
             {:error,
              ResidentRefused.exception(
                resident: resident.name,
                reasons: Accounts.error_messages(error)
              )}}
        end
      end)
    end
  end

  defp location(id, opts) do
    case Locations.location(id, opts) do
      {:ok, nil} ->
        {:error, Ash.Error.Query.NotFound.exception(resource: Rescord.Locations.Location)}

      other ->
        other
    end
  end

  # The residents that the actor can read, in the order of their names, so
  # that a refusal names the first one that a person sees in the list.
  defp residents(ids, opts) do
    case Residents.residents([query: [filter: [id: [in: ids]]], load: [:name]] ++ opts) do
      {:ok, residents} -> {:ok, Enum.sort_by(residents, &(&1.name || ""))}
      {:error, error} -> {:error, error}
    end
  end
end
