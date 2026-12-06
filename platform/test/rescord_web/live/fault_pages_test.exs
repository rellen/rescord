defmodule RescordWeb.FaultPagesTest do
  @moduledoc """
  The page of the faults, `/root/faults` (ADR 0125): who opens it, the
  list and one fault with resolve and mute, the reporters, the DSN that
  no page shows again, "Send a test", and the line of `/root`. The tests
  find what a person finds (ADR 0107).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest, only: [live: 2, render_async: 2]
  import Rescord.AccountsFixtures
  import Rescord.FaultsFixtures

  alias Rescord.Faults

  setup %{conn: conn} do
    root = root!()
    {:ok, root: root, conn: sign_in(conn, root)}
  end

  test "only a root user opens it", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/"}}} = live(build_conn(), ~p"/root/faults")

    assert {:error, {:redirect, %{to: "/"}}} =
             build_conn() |> sign_in(user!()) |> live(~p"/root/faults")

    assert {:ok, _view, _html} = live(conn, ~p"/root/faults")
  end

  test "a new server has no fault, and keeps them in the store", %{conn: conn} do
    conn
    |> visit(~p"/root/faults")
    |> assert_has(main() |> heading(level: 1), text: "Faults")
    |> assert_has(region("Faults"), text: "The store has no fault.")
    |> assert_has(region("Where the faults go"), text: "Fault store")

    conn |> visit(~p"/root") |> assert_has(main(), text: "Faults: none open")
  end

  test "a fault in the list, opened, resolved and muted", %{conn: conn} do
    fault = fault!("A page did not open")

    conn |> visit(~p"/root") |> assert_has(main(), text: "Faults: 1 open, an error")

    conn
    |> visit(~p"/root/faults")
    |> assert_has(region("Faults") |> row(~r/A page did not open/),
      text: "/o/:organisation/residents/:id"
    )
    |> click_link("A page did not open")
    |> assert_has(main() |> heading(level: 2), text: "A page did not open")
    |> assert_has(main(), text: "RescordWeb.SomePage.mount/3")
    |> assert_has(main(), text: ~s("transaction": "/o/:organisation/residents/:id"))
    |> click_button("Resolve")
    |> assert_has(main(), text: "Resolved")
    |> click_button("Mute")
    |> assert_has(main(), text: "Muted")
    |> click_button("Open again")
    |> assert_has(main(), text: "Open")

    assert Faults.fault(fault.id, authorize?: false).state == :open
  end

  test "a root user turns a reporter off, and sets the days", %{conn: conn, root: root} do
    conn
    |> visit(~p"/root/faults")
    |> uncheck("Fault store")
    |> fill_in("Days to keep a fault that does not come back", with: "0")
    |> within(region("Where the faults go"), &click_button(&1, "Save"))
    |> assert_has(region("Where the faults go"), text: "must be greater than or equal to 1")
    |> fill_in("Days to keep a fault that does not come back", with: "60")
    |> uncheck("Alert the root users who watch the server of a new fault")
    |> within(region("Where the faults go"), &click_button(&1, "Save"))
    |> assert_has(status(), text: "The settings of faults are saved.")

    assert %{reporters: [], keep_days: 60, alert?: false} = Faults.settings(actor: root)
  end

  test "a DSN is saved, never shown again, tested, and deleted", %{conn: conn} do
    Req.Test.set_req_test_to_shared()
    on_exit(&Req.Test.set_req_test_to_private/0)
    Req.Test.stub(Rescord.Faults.Reporters.Sentry, &Plug.Conn.send_resp(&1, 200, ""))

    session =
      conn
      |> visit(~p"/root/faults")
      |> fill_in("A new DSN", with: "http://k3y@faults.example.org/7")
      |> click_button("Save the DSN")
      |> assert_has(region("The sender in the format of Sentry"),
        text: "a DSN goes only to an address with https://"
      )
      |> fill_in("A new DSN", with: "https://k3yofthepage@faults.example.org/7")
      |> click_button("Save the DSN")
      |> assert_has(status(), text: "The DSN is saved.")
      |> assert_has(region("The sender in the format of Sentry"),
        text: "faults.example.org, project 7"
      )
      |> refute_has(main(), text: "k3yofthepage")

    {:ok, view, _html} = live(conn, ~p"/root/faults")

    view
    |> Phoenix.LiveViewTest.element("button", "Send a test")
    |> Phoenix.LiveViewTest.render_click()

    assert render_async(view, 5_000) =~ "The receiver took it (200)"
    refute render_async(view, 5_000) =~ "k3yofthepage"

    session
    |> visit(~p"/root/faults")
    |> click_button("Delete the DSN")
    |> assert_has(status(), text: "The DSN is deleted.")
    |> assert_has(region("The sender in the format of Sentry"), text: "None")
  end
end
