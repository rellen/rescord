defmodule Rescord.Journal.AllergyCategory do
  @moduledoc """
  What a resident reacts to (issue 44, ADR 0133): a medication, a vaccine,
  a food, something of its surroundings such as a flea collar or straw, or
  other. A fixed list (ADR 0025).
  """

  use Ash.Type.Enum, values: [:medication, :vaccine, :food, :environment, :other]
end
