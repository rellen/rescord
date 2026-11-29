defmodule Rescord.Tasks.Errors.NoVaccination do
  @moduledoc """
  A task that names a vaccination was completed, and the vaccination is
  not there for the member, so the booster has no entry in the journal
  (ADR 0134). The completion stops, as for a dose (ADR 0077, E2).
  """

  use Splode.Error, fields: [], class: :invalid

  @impl true
  def message(_error), do: "The vaccination of the task is not there"
end
