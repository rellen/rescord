defmodule RescordWeb.LogRouteTest do
  @moduledoc """
  The route template in the fields of the log (ADR 0125): a request and a
  page put the template of their route there, never their path or their
  query string, and the next request of the same process starts with none.
  """

  use RescordWeb.ConnCase, async: false

  import Phoenix.LiveViewTest, only: [live: 2]
  import Rescord.AccountsFixtures

  setup do
    before = Logger.metadata()
    Logger.reset_metadata()
    on_exit(fn -> Logger.reset_metadata(before) end)
  end

  test "a request has the template of its route, and the next one starts with none" do
    test = self()

    :telemetry.attach(
      "log-route-test",
      [:phoenix, :router_dispatch, :stop],
      fn _event, _measurements, _metadata, _config ->
        send(test, {:route, Logger.metadata()[:route]})
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach("log-route-test") end)

    _conn = get(build_conn(), "/o/wattle-creek/calendar.ics?token=t0ken")
    assert_received {:route, "/o/:organisation/calendar.ics"}

    RescordWeb.LogRoute.handle([:phoenix, :endpoint, :start], %{}, %{}, nil)
    assert Logger.metadata()[:route] == nil
  end

  test "a page has the template of the address of the page", %{conn: conn} do
    test = self()

    :telemetry.attach(
      "log-route-test-page",
      [:phoenix, :live_view, :mount, :stop],
      fn _event, _measurements, %{socket: socket}, _config ->
        if Phoenix.LiveView.connected?(socket),
          do: send(test, {:route, Logger.metadata()[:route]})
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach("log-route-test-page") end)

    root = root!()

    {:ok, _view, _html} =
      conn |> sign_in(root) |> live(~p"/root/faults/#{Ecto.UUID.generate()}?x=secret")

    assert_received {:route, "/root/faults/:id"}
  end
end
