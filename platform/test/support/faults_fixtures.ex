defmodule Rescord.FaultsFixtures do
  @moduledoc """
  Helpers for the tests of the faults (ADR 0125): a fault in the store,
  with a route, a request and a frame.
  """

  # Test support may use any boundary, and any test may use it (ADR 0009).
  use Boundary, top_level?: true, check: [in: false, out: false]

  alias Rescord.Faults
  alias Rescord.Log.Fault

  @doc "Stores a fault with `words`, and gives its row."
  def fault!(words, level \\ :error) do
    fault = %Fault{
      Fault.new(level, words, :refused, "RescordWeb.SomePage.mount/3", [
        {RescordWeb.SomePage, :mount, 3, [file: ~c"lib/rescord_web/live/some_page.ex", line: 9]}
      ])
      | route: "/o/:organisation/residents/:id",
        request_id: "F1request"
    }

    {:ok, _change} = Faults.store(fault)
    Enum.find(Faults.faults(authorize?: false), &(&1.words == words))
  end
end
