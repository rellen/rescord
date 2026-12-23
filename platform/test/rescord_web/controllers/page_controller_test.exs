defmodule RescordWeb.PageControllerTest do
  use RescordWeb.ConnCase
  use RescordWeb.Roles

  test "GET / renders the home page inside the layout's landmarks", %{conn: conn} do
    conn
    |> visit(~p"/")
    |> assert_has(main() |> heading(level: 1), text: "Rescord")
    |> assert_has(link("Skip to content"), count: 1)
    |> assert_has(banner() |> navigation("Site"), count: 1)
    |> assert_has(contentinfo() |> navigation("About Rescord") |> link("Colophon"))
    |> refute_has("[class]")
  end

  defp site, do: banner() |> navigation("Site")
  defp about, do: contentinfo() |> navigation("About Rescord")
  defp page(conn, path), do: conn |> get(path) |> html_response(200)

  defp signed_in(conn),
    do: Rescord.AccountsFixtures.sign_in(conn, Rescord.AccountsFixtures.user!())

  # The title of the document, which the tab of the browser shows.
  defp title(html),
    do:
      html
      |> LazyHTML.from_document()
      |> LazyHTML.query("title")
      |> LazyHTML.text()
      |> String.trim()

  test "the site menu of a person who is signed in is a popover that a button opens", %{
    conn: conn
  } do
    user = Rescord.AccountsFixtures.user!()
    html = conn |> Rescord.AccountsFixtures.sign_in(user) |> page(~p"/")

    # The button names the menu, and the menu is a popover (ADR 0061).
    menu = attribute(html, site() |> button("Menu"), "popovertarget")
    assert menu == "site-menu"

    assert html |> LazyHTML.from_document() |> LazyHTML.query("##{menu}[popover]") |> Enum.count() ==
             1

    assert text(html, site() |> item(to_string(user.email))) == to_string(user.email)
    assert href(html, site() |> link("Sign out")) == "/sign-out"
    # The page is in no part of an organisation, so the menu marks none.
    assert Enum.flat_map(all(html, site() |> link(nil)), &LazyHTML.attribute(&1, "aria-current")) ==
             []
  end

  test "a person who is not signed in has the link to sign in, and no menu", %{conn: conn} do
    html = page(conn, ~p"/")

    assert href(html, site() |> link("Sign in")) == "/sign-in"
    # The words of the page are a link too: "Sign in to go on."
    assert href(html, main() |> link("Sign in")) == "/sign-in"
    refute has?(html, site() |> button("Menu"))
    refute has?(html, site() |> link("Sign out"))
  end

  describe "the site footer and the colophon (ADR 0090)" do
    test "each page has a footer with the way to the colophon, and a title of its own", %{
      conn: conn
    } do
      html = page(conn, ~p"/")

      assert href(html, about() |> link("Colophon")) == "/colophon"
      assert href(html, about() |> link("Accessibility")) == "/accessibility"
      assert title(html) == "Home · Rescord"
    end

    test "the footer says the version to a person who is signed in, and to no other", %{
      conn: conn
    } do
      version = "Rescord #{Application.spec(:rescord, :vsn)}"

      refute text(page(conn, ~p"/"), contentinfo()) =~ version
      assert conn |> signed_in() |> page(~p"/") |> text(contentinfo()) =~ version
    end

    test "each person can read the statement about accessibility", %{conn: conn} do
      html = page(conn, ~p"/accessibility")

      assert text(html, main() |> heading(level: 1)) == "Accessibility"
      assert title(html) == "Accessibility · Rescord"
      assert text(html, main() |> region("What does not work yet")) =~ "care calendar"
      refute html =~ ~r/\sclass=/
    end

    test "each person can read the colophon", %{conn: conn} do
      html = page(conn, ~p"/colophon")

      assert text(html, main() |> heading(level: 1)) == "Colophon"
      assert title(html) == "Colophon · Rescord"
      assert text(html, main() |> region("Your data")) =~ "off until"

      refute html =~ ~r/\sclass=/
      # A visitor does not see the version of libvips (issue 37).
      refute text(html, photos()) =~ "This server runs libvips"
    end

    test "a person who is signed in sees the version of libvips (issue 37)", %{conn: conn} do
      html = conn |> signed_in() |> page(~p"/colophon")

      assert text(html, photos()) =~
               "This server runs libvips #{Rescord.Images.libvips_version()}."
    end
  end

  defp built, do: main() |> region("Built with")
  defp photos, do: built() |> definition("Photos")
end
