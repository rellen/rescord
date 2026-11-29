defmodule Rescord.Journal.Certainty do
  @moduledoc """
  How sure the vet or the refuge is of a condition (issue 44, ADR 0131): a
  fixed list (ADR 0025).

    * `suspected`: isolation starts on suspicion, as for ringworm until the
      culture comes back;
    * `confirmed`: a test or a vet confirmed it. Each diagnosis from before
      this list says this;
    * `ruled_out`: the resident does not have it. A ruled-out condition is
      history, and no count of the conditions counts it.

  A diagnosis has one, and a condition of a resident (`Episode`) has the
  one of its newest diagnosis.
  """

  use Ash.Type.Enum, values: [:suspected, :confirmed, :ruled_out]
end
