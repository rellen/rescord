defmodule Rescord.Journal.Vaccination do
  @moduledoc """
  The vaccine that a journal entry of the kind `vaccination` records, and
  the day the next one is due when the vet gave one (ADR 0134).

  A due day is answered by a later vaccination of the same resident with
  the same vaccine, as text, ignoring case and the spaces at its ends
  (`Rescord.Journal.boosters_due/1`).
  """

  use Rescord.Journal.Detail, table: "vaccinations", accept: [:vaccine, :next_due_on]

  attributes do
    attribute :vaccine, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 120
    end

    attribute :next_due_on, :date do
      public? true
      description "The day the next vaccination is due, when the vet gave one"
    end
  end
end
