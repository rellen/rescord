defmodule Rescord.Rosters.Validations.DayOfShift do
  @moduledoc """
  The day of a sign-up is one of its shift, its occurrence starts after
  now, and it is 26 weeks ahead at most (ADR 0139). The shift is read as
  the actor, so a shift that the person cannot read is no shift.
  """

  use Ash.Resource.Validation

  alias Ash.Changeset
  alias Rescord.Rosters

  # The weeks ahead in which a person can sign up.
  @weeks 26

  @doc "The most weeks ahead of today for a sign-up."
  def weeks, do: @weeks

  @impl true
  def validate(changeset, _opts, context) do
    shift_id = Changeset.get_attribute(changeset, :shift_id)
    day = Changeset.get_attribute(changeset, :day)

    with %Date{} <- day,
         {:ok, %{} = shift} <-
           Rosters.shift(shift_id, actor: context.actor, tenant: changeset.tenant) do
      check(shift, day, changeset.tenant)
    else
      {:ok, nil} -> {:error, field: :shift_id, message: "is not a shift of the roster"}
      {:error, _error} -> {:error, field: :shift_id, message: "is not a shift of the roster"}
      # Ash refuses a day that is missing.
      _no_day -> :ok
    end
  end

  defp check(shift, day, tenant) do
    {starts, _ends} = Rosters.span(shift, day, tenant)
    today = Rescord.Accounts.today(tenant)

    cond do
      not Rosters.day_of?(shift, day) ->
        {:error, field: :day, message: "is not a day of the shift"}

      DateTime.compare(starts, DateTime.utc_now()) != :gt ->
        {:error, field: :day, message: "has started already"}

      Date.diff(day, today) > @weeks * 7 ->
        {:error, field: :day, message: "is more than #{@weeks} weeks ahead"}

      true ->
        :ok
    end
  end
end
