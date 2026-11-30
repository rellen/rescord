defmodule Rescord.Rosters.Changes.DropSignups do
  @moduledoc """
  After a change of a shift, takes each person off a day that the shift no
  longer has, and after its removal off each day (ADR 0139), in the same
  transaction. Only the occurrences that start after now: the ones that
  started say who came.

  Then it emits `:shift_changed` (`Rescord.Rosters.Signals`) with each
  person that it took off, and, when the start or the end time changed,
  each person on a day after now too. A change that touches nobody emits
  nothing. The notifications listen, so this domain makes none itself.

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

      with {:ok, dropped, kept} <-
             drop(before, shift, opts[:all?] == true, changeset.tenant, internal),
           :ok <- tell(changeset, shift, told(before, shift, dropped, kept)) do
        {:ok, shift}
      end
    end)
  end

  # The people that the change took off, and the people that it kept on a
  # day after now when their times moved.
  defp told(before, shift, dropped, kept) do
    moved? = before.start_time != shift.start_time or before.end_time != shift.end_time
    people = if moved?, do: dropped ++ kept, else: dropped
    people |> Enum.map(& &1.user_id) |> Enum.uniq()
  end

  defp tell(_changeset, _shift, []), do: :ok

  defp tell(changeset, shift, user_ids) do
    Ash.Signals.emit(
      changeset,
      Rescord.Rosters.Signals,
      :shift_changed,
      %{shift_id: shift.id, user_ids: user_ids},
      actor: nil
    )
  end

  defp drop(before, shift, all?, tenant, internal) do
    yesterday = tenant |> Rescord.Accounts.today() |> Date.add(-1)
    now = DateTime.utc_now()

    ahead =
      Signup
      |> Ash.Query.filter(shift_id == ^shift.id and day >= ^yesterday)
      |> Ash.read!(Keyword.delete(internal, :context))
      |> Enum.filter(fn signup ->
        {starts, _ends} = Rosters.span(before, signup.day, tenant)
        DateTime.compare(starts, now) == :gt
      end)

    {dropped, kept} =
      Enum.split_with(ahead, &(all? or not Rosters.day_of?(shift, &1.day)))

    dropped
    |> Enum.reduce_while(:ok, fn signup, :ok ->
      case signup |> Ash.Changeset.for_destroy(:drop, %{}, internal) |> Ash.destroy() do
        :ok -> {:cont, :ok}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
    |> case do
      :ok -> {:ok, dropped, kept}
      {:error, error} -> {:error, error}
    end
  end
end
