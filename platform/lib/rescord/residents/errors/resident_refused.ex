defmodule Rescord.Residents.Errors.ResidentRefused do
  @moduledoc """
  The act on one resident of several that a person chose was refused, so
  none of them changed (issue 49, ADR 0137): `Rescord.Residents.put_in_group/3`
  and `Rescord.Locations.place_residents/4` return it. It names the
  resident, and says why in the words of `Rescord.Accounts.error_messages/1`.
  """

  use Splode.Error, fields: [resident: nil, reasons: []], class: :invalid

  @impl true
  def message(%{resident: resident, reasons: reasons}) do
    name = resident || "A resident with no name"

    case reasons do
      [] -> "#{name} could not be changed, so no resident changed"
      reasons -> "#{name}: #{Enum.join(reasons, ". ")}. No resident changed"
    end
  end
end
