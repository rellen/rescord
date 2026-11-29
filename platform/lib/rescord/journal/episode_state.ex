defmodule Rescord.Journal.EpisodeState do
  @moduledoc """
  Whether a condition of a resident is over (ADR 0083): `ongoing` while it
  has no last day, and `resolved` after. A condition whose newest diagnosis
  rules it out is `ruled_out` (ADR 0131). A fixed list (ADR 0025).
  """

  use Ash.Type.Enum, values: [:ongoing, :resolved, :ruled_out]
end
