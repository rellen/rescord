defmodule Rescord.Rosters.Changes.DropSignups do
  @moduledoc """
  After a change of a shift, takes each person off a day that the shift no
  longer has, and after its removal off each day (ADR 0139), in the same
  transaction. Only the occurrences that start after now: the ones that
  started say who came.

  ## Options

    * `all?` - `true` takes each person off each day after now, for the
      removal of a shift.
  """

  use Ash.Resource.Change

  require Ash.Query

  alias Rescord.Rosters
  alias Rescord.Rosters.Signup

  @impl true
  def change(changeset, opts, _context) do
    before = changeset.data

    Ash.Changeset.after_action(changeset, fn changeset, shift ->
      internal = [
        tenant: changeset.tenant,
        context: Rescord.Correlation.context(changeset),
        authorize?: false
      ]

      drop(before, shift, opts[:all?] == true, changeset.tenant, internal)
      |> case do
        :ok -> {:ok, shift}
        {:error, error} -> {:error, error}
      end
    end)
  end

  defp drop(before, shift, all?, tenant, internal) do
    yesterday = tenant |> Rescord.Accounts.today() |> Date.add(-1)
    now = DateTime.utc_now()

    Signup
    |> Ash.Query.filter(shift_id == ^shift.id and day >= ^yesterday)
    |> Ash.read!(Keyword.delete(internal, :context))
    |> Enum.filter(fn signup ->
      {starts, _ends} = Rosters.span(before, signup.day, tenant)

      DateTime.compare(starts, now) == :gt and
        (all? or not Rosters.day_of?(shift, signup.day))
    end)
    |> Enum.reduce_while(:ok, fn signup, :ok ->
      case signup |> Ash.Changeset.for_destroy(:drop, %{}, internal) |> Ash.destroy() do
        :ok -> {:cont, :ok}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end
end
