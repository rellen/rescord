defmodule RescordWeb.OutdatedTest do
  @moduledoc """
  Holds that a page hears that the files of its tab are old (ADR 0152). The
  files of the server are one value of the configuration of the endpoint,
  and the test creates an organisation, so it does not run beside others.
  """

  use RescordWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Rescord.AccountsFixtures

  setup %{conn: conn} do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    key = :cache_static_manifest_latest
    before = RescordWeb.Endpoint.config(key)

    Phoenix.Config.put(RescordWeb.Endpoint, key, %{
      "assets/css/app.css" => "assets/css/app-2.css"
    })

    on_exit(fn -> Phoenix.Config.put(RescordWeb.Endpoint, key, before) end)

    {:ok, conn: sign_in(conn, root), home: "/o/#{organisation.short_name}"}
  end

  test "a tab with the files of an earlier version is told", %{conn: conn, home: home} do
    old = "http://localhost/assets/css/app-1.css?vsn=d"

    for path <- [home, "/root"] do
      {:ok, view, _html} =
        conn |> put_connect_params(%{"_track_static" => [old]}) |> live(path)

      assert_push_event(view, "rescord:outdated", %{})
    end
  end

  test "a tab with the files of this server is not", %{conn: conn, home: home} do
    new = "http://localhost/assets/css/app-2.css?vsn=d"
    {:ok, view, _html} = conn |> put_connect_params(%{"_track_static" => [new]}) |> live(home)

    refute_push_event(view, "rescord:outdated", %{})
  end
end
