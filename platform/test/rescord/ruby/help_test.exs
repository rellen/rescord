defmodule Rescord.Ruby.HelpTest do
  @moduledoc """
  Holds the help texts of Rescord (ADR 0069, job 10) to the pages and the
  powers that they name: each page is a page of an organisation, each
  power is a power of a role, and the text of the roles names each power
  in the words of the page of the roles. A help text that names a page or
  a power that is gone fails here.
  """

  use ExUnit.Case, async: true

  alias Rescord.Accounts.Grants
  alias Rescord.Ruby.Help
  alias RescordWeb.RoleWords

  test "each topic has a title, a page of an organisation and its words" do
    refute Enum.empty?(Help.topics())

    for text <- Help.texts() do
      assert text.title != "", text.topic
      assert text.words != "", text.topic
      refute text.page =~ ~r/[:?#]/, "#{text.topic}: a page has no id and no query"

      assert %{phoenix_live_view: _view} =
               Phoenix.Router.route_info(RescordWeb.Router, "GET", "/o/wattle/" <> text.page, ""),
             "#{text.topic}: /o/<organisation>/#{text.page} is no page"
    end
  end

  test "each power of a text is a power of a role" do
    powers = Grants.power_keys() ++ Map.keys(Grants.powers())

    for text <- Help.texts(), power <- text.powers do
      assert power in powers, "#{text.topic}: #{power} is no power"
    end
  end

  test "the words are short plain text, with no link and no heading" do
    for text <- Help.texts() do
      refute text.words =~ ~r/\]\(|<[a-z]|^#/m, "#{text.topic}: a link, a tag or a heading"
      # The text of the roles lists each power, so it is longer.
      most = if text.topic == "roles", do: 600, else: 260
      words = text.words |> String.split() |> length()
      assert words <= most, "#{text.topic}: #{words} words, at most #{most}"
    end
  end

  # The words of the pages: the code of the web, and the migration that
  # names the first two roles. Not the code of Ruby, whose evaluation set
  # quotes the help.
  @platform Path.expand("../../..", __DIR__)
  @sources Path.wildcard(Path.join(@platform, "lib/rescord_web/**/*.{ex,heex}")) ++
             Path.wildcard(Path.join(@platform, "priv/repo/tenant_migrations/*.exs"))

  test "each word of a page that a text quotes is on a page" do
    words = Enum.map_join(@sources, "\n", &File.read!/1)

    missing =
      for text <- Help.texts(),
          [_quote, quoted] <- Regex.scan(~r/"([^"]+)"/, text.words),
          not String.contains?(words, quoted),
          do: "#{text.topic}: \"#{quoted}\""

    assert missing == [],
           "In no page. Change the help with the page:\n" <> Enum.join(missing, "\n")
  end

  test "the text of the roles names each power as the page of the roles does" do
    {:ok, roles} = Help.text("roles")

    for {area, powers} <- RoleWords.areas(), power <- powers do
      assert roles.words =~ RoleWords.power(power), "roles: #{area}, #{power}"
    end
  end

  test "the powers of a text are the powers that its words name, and no other" do
    for text <- Help.texts(), text.topic != "roles" do
      named =
        for {_area, powers} <- RoleWords.areas(),
            power <- powers,
            String.contains?(text.words, RoleWords.power(power)),
            do: power

      assert Enum.sort(text.powers) == Enum.sort(named),
             "#{text.topic}: the line of the powers says #{inspect(text.powers)}, " <>
               "and the words name #{inspect(named)}"
    end
  end

  test "a topic is a word of small letters, as the reference of its page holds it" do
    for topic <- Help.topics(), do: assert(topic =~ ~r/\A[a-z]+\z/, topic)
  end

  test "a topic that is not there is :error, and makes no atom" do
    assert Help.text("no-such-topic") == :error
    assert Help.text(:stock) == :error
    assert Help.page("no-such-topic") == nil
  end
end
