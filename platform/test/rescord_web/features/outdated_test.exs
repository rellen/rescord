defmodule RescordWeb.Features.OutdatedTest do
  @moduledoc """
  Holds in a real browser that a page that stayed open across an upgrade
  loads again (ADR 0152), and waits while a person has words in a field.

  The test makes the files of the server differ from those of the tab, as an
  upgrade does, in the configuration of the endpoint. That is one value for
  the whole server, and the test creates an organisation, so it does not run
  beside others.
  """

  use RescordWeb.FeatureCase, async: false
  use RescordWeb.Roles, browser: true

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_member, user} = member!(organisation, :administrator, root)
    flush_emails()

    {:ok, address: to_string(user.email), home: "/o/#{organisation.short_name}"}
  end

  test "a page from before an upgrade loads again, unless a person wrote on it", context do
    session =
      context.conn
      |> sign_in_with_link(context.address)
      |> visit(context.home)
      |> assert_connected()
      |> mark_tab()

    upgrade()

    session
    |> click(site() |> link("Tasks"))
    |> assert_has(main() |> heading(level: 1), text: "Tasks")
    |> assert_loaded_again()
    # A second load so soon would not help, so the tab is not loaded in a loop.
    |> mark_tab()
    |> click(site() |> link("Residents"))
    |> assert_has(main() |> heading(level: 1), text: "Residents")
    |> assert_same_tab()
    # With the note of the last load gone, the next page loads again.
    |> forget_the_load()
    |> click_button("More")
    |> click(site() |> link("Members"))
    |> assert_has(main() |> heading(level: 1), text: "Members")
    |> assert_loaded_again()
    # A field with words holds the page.
    |> forget_the_load()
    |> fill_in("Email address", with: "friend@example.org")
    |> mark_tab()
    |> evaluate("window.dispatchEvent(new CustomEvent('phx:rescord:outdated'))")
    |> assert_same_tab()
  end

  defp site, do: banner() |> navigation("Site")

  # The files of the server are no longer the files that the tab loaded.
  defp upgrade do
    key = :cache_static_manifest_latest
    before = RescordWeb.Endpoint.config(key)
    Phoenix.Config.put(RescordWeb.Endpoint, key, %{"assets/new.css" => "assets/new-1.css"})
    on_exit(fn -> Phoenix.Config.put(RescordWeb.Endpoint, key, before) end)
  end

  # An attribute of the root element ends with a load of the page, and a live
  # navigation keeps it.
  defp mark_tab(session),
    do: evaluate(session, "document.documentElement.setAttribute('data-before-load', '')")

  defp assert_loaded_again(session) do
    session
    |> assert_has("html:not([data-before-load])")
    |> assert_connected()
  end

  # A load that is to come needs a moment, so wait before the look.
  defp assert_same_tab(session) do
    session
    |> assert_connected()
    |> pause()
    |> assert_has("html[data-before-load]")
  end

  # After the page that loaded again has had the event of its own join.
  defp forget_the_load(session) do
    session
    |> pause()
    |> evaluate("window.sessionStorage.clear()")
    |> mark_tab()
  end

  defp pause(session), do: evaluate(session, "new Promise((done) => setTimeout(done, 500))")
end
