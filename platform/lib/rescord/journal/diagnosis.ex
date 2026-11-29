defmodule Rescord.Journal.Diagnosis do
  @moduledoc """
  The condition that a journal entry of the kind `diagnosis` names, and how
  sure it is: suspected, confirmed or ruled out (ADR 0131).
  """

  use Rescord.Journal.Detail, table: "diagnoses", accept: [:condition_id, :certainty]

  attributes do
    attribute :certainty, Rescord.Journal.Certainty do
      allow_nil? false
      default :confirmed
      public? true
      description "How sure the diagnosis is: suspected, confirmed or ruled out"
    end
  end

  relationships do
    belongs_to :condition, Rescord.Lists.Condition do
      allow_nil? false
      public? true
      temporal_keys {:valid_at, :valid_at}
    end
  end
end
