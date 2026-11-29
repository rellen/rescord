defmodule RescordWeb.ErrorHTMLTest do
  @moduledoc """
  Holds the page of an error (ADR 0090): it is a page as each other one,
  with a language, a title, the landmarks and a heading, for a request that
  no route takes and for a file that a controller refuses.
  """

  use RescordWeb.ConnCase, async: true
  use RescordWeb.Roles

  import Phoenix.Template, only: [render_to_string: 4]

  defp count(source, locator), do: source |> all(locator) |> length()
  defp render(status), do: render_to_string(RescordWeb.ErrorHTML, status, "html", [])

  # What a locator of the document cannot find: the language, the title and
  # the style sheet.
  defp in_head(html, selector), do: html |> LazyHTML.from_document() |> LazyHTML.query(selector)

  test "the page of a status has the landmarks, a heading and a way back" do
    html = render("404")

    assert text(html, main() |> heading(level: 1)) == "Rescord has no page at this address"
    assert href(html, link("Skip to content")) == "#main"
    assert count(html, banner() |> navigation(~r/./)) == 1
    assert count(html, contentinfo() |> navigation(~r/./)) == 1
    assert href(html, main() |> link("Go to the first page of Rescord")) == "/"
  end

  test "a fault of the server and each other status have words of their own" do
    for {template, title} <- [
          {"500", "Something went wrong"},
          {"503", "Something went wrong"},
          {"403", "Forbidden"},
          {"499", "Error 499"}
        ] do
      assert template |> render() |> text(main() |> heading(level: 1)) == title
    end
  end

  test "an address with no page gets a whole document, with its title", %{conn: conn} do
    conn = get(conn, "/no-such-page")
    html = html_response(conn, 404)
    assert html |> in_head(~s(html[lang="en-AU"])) |> Enum.count() == 1

    assert html |> in_head("title") |> LazyHTML.text() |> String.trim() ==
             "Rescord has no page at this address · Rescord"

    assert count(html, main() |> heading(level: 1)) == 1
    assert html |> in_head(~s(link[rel="stylesheet"])) |> Enum.count() == 1
  end
end
