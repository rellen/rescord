defmodule Rescord.Journal.Validations.NextDue do
  @moduledoc """
  The day the next vaccination is due (ADR 0134) is after the day of the
  entry, in the time zone of the organisation, and at most five years after
  it, a limit of what a person types as ADR 0115 sets others. An entry
  with no such day passes.
  """

  use Ash.Resource.Validation

  alias Rescord.Accounts

  # Five years, with a leap day.
  @most_days 5 * 365 + 1

  @impl true
  def temporal_safe?(_opts), do: true

  @impl true
  def validate(changeset, _opts, _context) do
    with {:ok, %Date{} = due} <- Ash.Changeset.fetch_argument(changeset, :next_due_on),
         %DateTime{} = at <- Ash.Changeset.get_attribute(changeset, :happened_at) do
      day = Accounts.local_date(changeset.tenant, at)

      cond do
        Date.compare(due, day) != :gt ->
          {:error, field: :next_due_on, message: "must be after the day of the vaccination"}

        Date.diff(due, day) > @most_days ->
          {:error,
           field: :next_due_on, message: "must be at most five years after the vaccination"}

        true ->
          :ok
      end
    else
      _no_day -> :ok
    end
  end
end
