defmodule RescordWeb.ShortcutPagesTest do
  @moduledoc """
  Holds the keyboard shortcuts on the pages (issue 40): the switch of a
  person on the page of their notifications, the state of the switch on
  each page, the dialog of the list, and the controls that state a
  shortcut.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Rescord.AccountsFixtures

  alias Rescord.Accounts

  setup %{conn: conn} do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)

    {:ok, member: member, base: ~p"/o/#{organisation.short_name}", conn: sign_in(conn, member)}
  end

  test "each page has the dialog of the shortcuts, its button, and the switch on", context do
    context.conn
    |> visit(context.base <> "/tasks")
    |> assert_has("main[data-shortcuts=on]")
    |> assert_has(
      "footer button[command=show-modal][commandfor=shortcuts][aria-keyshortcuts='?']",
      text: "Keyboard shortcuts"
    )
    |> assert_has("dialog#shortcuts[phx-update=ignore] h2", text: "Keyboard shortcuts")
    |> assert_has("#site-menu a[data-shortcut='g t']", text: "Tasks")
    |> assert_has("summary[aria-keyshortcuts=n]", text: "New task")
    |> assert_has("a[aria-keyshortcuts='[']", text: "The day before")
  end

  test "a person turns the letter shortcuts off and on again", context do
    session =
      context.conn
      |> visit(context.base <> "/notifications")
      |> assert_has(region("Keyboard shortcuts"))
      |> uncheck("Letter shortcuts, such as n for a new record")
      |> assert_has(status(), text: "The keyboard shortcuts are off.")
      |> assert_has("main[data-shortcuts=off]")

    refute Accounts.user_by_email!(context.member.email, authorize?: false).keyboard_shortcuts?

    # Each page reads the setting of the person.
    session
    |> visit(context.base <> "/tasks")
    |> assert_has("main[data-shortcuts=off]")
    |> visit(context.base <> "/notifications")
    |> check("Letter shortcuts, such as n for a new record")
    |> assert_has(status(), text: "The keyboard shortcuts are on.")
    |> assert_has("main[data-shortcuts=on]")
  end

  test "a forged value of the switch changes nothing", context do
    context.conn
    |> visit(context.base <> "/notifications")
    |> unwrap(
      &Phoenix.LiveViewTest.render_change(&1, "shortcuts", %{"shortcuts" => %{"on" => "maybe"}})
    )
    |> assert_has("main[data-shortcuts=on]")

    assert Accounts.user_by_email!(context.member.email, authorize?: false).keyboard_shortcuts?
  end

  test "the page of accessibility lists the shortcuts" do
    build_conn()
    |> visit(~p"/accessibility")
    |> assert_has("h2#keyboard-shortcuts", text: "Keyboard shortcuts")
    |> assert_has("main table kbd", text: "?")
  end
end
