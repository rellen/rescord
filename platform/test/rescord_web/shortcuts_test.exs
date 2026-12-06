defmodule RescordWeb.ShortcutsTest do
  @moduledoc """
  Holds the list of the keyboard shortcuts (issue 40) to the markup of the
  pages: each shortcut of the list has a control that states it, and the
  list names each key that a control states.
  """

  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  doctest RescordWeb.Shortcuts

  # The keys of each shortcut of the list, as `data-shortcut` writes them.
  defp listed do
    for shortcut <- RescordWeb.Shortcuts.all(), shortcut.letter?, into: MapSet.new() do
      Enum.join(shortcut.keys, " ")
    end
  end

  # Each `data-shortcut` of the code of the pages.
  defp stated do
    for path <- Path.wildcard("lib/rescord_web/**/*.{ex,heex}"),
        [_, keys] <- Regex.scan(~r/data-shortcut="([^"]+)"/, File.read!(path)),
        into: MapSet.new(),
        do: keys
  end

  test "each letter shortcut of the list has a control, and each control is in the list" do
    # The search of a collection gets "/" in the browser (cinder_tables.ts).
    assert MapSet.equal?(listed(), MapSet.put(stated(), "/"))
  end

  test "a shortcut of one key states it for a screen reader too" do
    # A sequence such as "g t" has none: ARIA reads a space as a choice.
    for path <- Path.wildcard("lib/rescord_web/**/*.{ex,heex}"),
        match <-
          Regex.scan(
            ~r/data-shortcut="([^" ]+)"(?:\s+aria-keyshortcuts="([^"]*)")?/,
            File.read!(path)
          ) do
      [_whole, keys | aria] = match

      assert aria == [keys],
             "#{path}: data-shortcut=\"#{keys}\" has no aria-keyshortcuts=\"#{keys}\" after it"
    end
  end

  test "the list says each key in a kbd, and a sequence key by key" do
    assigns = %{}
    html = rendered_to_string(~H"<RescordWeb.Shortcuts.list />")

    text =
      html
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("tbody th")
      |> Enum.map(&(&1 |> LazyHTML.text() |> String.split() |> Enum.join(" ")))

    assert "?" in text
    assert "g then t" in text
    assert html |> LazyHTML.from_fragment() |> LazyHTML.query("kbd") |> Enum.count() > 13
  end
end
