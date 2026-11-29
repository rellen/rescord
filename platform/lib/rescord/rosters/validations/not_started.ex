defmodule Rescord.Rosters.Validations.NotStarted do
  @moduledoc """
  A person comes off an occurrence of a shift only before it starts: the
  sign-ups of the occurrences that started say who came (ADR 0139).
  """

  use Ash.Resource.Validation

  alias Rescord.Rosters

  @impl true
  def validate(changeset, _opts, _context) do
    signup = changeset.data
    tenant = changeset.tenant

    case Rosters.shift(signup.shift_id, tenant: tenant, authorize?: false) do
      {:ok, %{} = shift} ->
        {starts, _ends} = Rosters.span(shift, signup.day, tenant)

        if DateTime.compare(starts, DateTime.utc_now()) == :gt,
          do: :ok,
          else: {:error, field: :day, message: "has started already"}

      # A shift that was removed keeps the sign-ups of its past days alone.
      _none ->
        {:error, field: :day, message: "has started already"}
    end
  end
end
