defmodule Rescord.Residents.Actions.PutInGroup do
  @moduledoc """
  Puts each resident that a person chose in one group (issue 49,
  ADR 0137): the action `:put_in_group` of `Rescord.Residents.GroupMember`.

  Each resident joins with `:join`, the act of the page of a group, so the
  policies, the paper trail and the checks are those of one resident. The
  joins are one transaction with one correlation id (ADR 0101), and all or
  nothing: a refused resident stops them, and the error names it
  (`Rescord.Residents.Errors.ResidentRefused`). A resident that is in the
  group already is left as it is, and counted. An id that names no
  resident that the actor can read does nothing.

  Returns `%{put: n, already: m}`.
  """

  use Ash.Resource.Actions.Implementation

  alias Rescord.{Accounts, Residents}
  alias Rescord.Residents.Errors.ResidentRefused
  alias Rescord.Residents.{GroupMember, Resident}

  require Ash.Query

  @impl true
  def run(input, _opts, context) do
    group_id = Ash.ActionInput.get_argument(input, :group_id)
    ids = input |> Ash.ActionInput.get_argument(:resident_ids) |> Enum.uniq()

    opts =
      context
      |> Ash.Context.to_opts()
      |> Keyword.take([:actor, :tenant, :authorize?])
      |> Keyword.put(:context, Map.take(input.context, [:shared]))
      |> Rescord.Correlation.start()

    Ash.transact(GroupMember, fn -> put(group_id, ids, opts) end, tenant: opts[:tenant])
    |> case do
      {:ok, {:ok, result}} -> {:ok, result}
      {:error, error} -> {:error, error}
    end
  end

  defp put(group_id, ids, opts) do
    with {:ok, %{} = group} <- group(group_id, opts),
         {:ok, residents} <- residents(ids, opts),
         {:ok, members} <- members(group.id, ids, opts) do
      already = MapSet.new(members, & &1.resident_id)
      {in_it, others} = Enum.split_with(residents, &MapSet.member?(already, &1.id))

      others
      |> Enum.reduce_while({:ok, 0}, fn resident, {:ok, count} ->
        case Residents.join_group(%{resident_id: resident.id, group_id: group.id}, opts) do
          {:ok, _member} ->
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
      |> case do
        {:ok, count} -> {:ok, %{put: count, already: length(in_it)}}
        {:error, error} -> {:error, error}
      end
    end
  end

  defp group(id, opts) do
    case Residents.group(id, opts) do
      {:ok, nil} ->
        {:error, Ash.Error.Query.NotFound.exception(resource: Rescord.Residents.Group)}

      other ->
        other
    end
  end

  # The residents that the actor can read, in the order of their names, so
  # that a refusal names the first one that a person sees in the list.
  defp residents(ids, opts) do
    Resident
    |> Ash.Query.filter(id in ^ids)
    |> Ash.Query.load(:name)
    |> Ash.read(opts)
    |> case do
      {:ok, residents} -> {:ok, Enum.sort_by(residents, &(&1.name || ""))}
      {:error, error} -> {:error, error}
    end
  end

  defp members(group_id, ids, opts) do
    GroupMember
    |> Ash.Query.filter(group_id == ^group_id and resident_id in ^ids)
    |> Ash.read(opts)
  end
end
