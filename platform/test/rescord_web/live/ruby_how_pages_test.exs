defmodule RescordWeb.RubyHowPagesTest do
  @moduledoc """
  Holds "How Ruby works" (ADR 0069): the start of Ruby links to it, it says
  where the questions of this organisation go in the words that its
  administrator agreed to, and how long a conversation stays; and only a
  person who can ask Ruby opens it. The tests find what a person finds
  (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others.
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Rescord.AccountsFixtures
  import Rescord.RubyFixtures

  alias Rescord.{Accounts, Ruby}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    admin = [actor: administrator, tenant: organisation]

    # A carer may ask Ruby.
    {:ok, carer} = Accounts.define_role(%{name: "Carer", powers: [:ruby]}, admin)
    {ana_member, ana} = member!(organisation, :member, administrator)
    {:ok, _member} = Accounts.set_member_role(ana_member, carer.id, admin)

    ruby_on!(root, admin)
    ruby = ~p"/o/#{organisation.short_name}/ruby"

    {:ok,
     organisation: organisation,
     administrator: administrator,
     admin: admin,
     ruby: ruby,
     how: ruby <> "/how-it-works",
     conn: sign_in(context.conn, ana)}
  end

  test "the start links to it, and it says where the questions go", context do
    context.conn
    |> visit(context.ruby)
    |> click(region("A new conversation") |> link("How Ruby works"))
    |> assert_path(context.how)
    |> assert_has(main() |> heading(level: 1), text: "How Ruby works")
    |> assert_has(main() |> region("Where your questions go"),
      text:
        "The administrators of Wattle Creek chose where it runs: Anthropic, in the United States"
    )
    |> assert_has(main() |> region("What Rescord keeps"),
      text: "Rescord keeps a conversation for 90 days after its last message"
    )
    |> assert_has(main() |> region("What Rescord keeps"),
      text: "The administrators of Wattle Creek, whose role can change its settings, can read"
    )
    |> click(navigation("Breadcrumb") |> link("Ruby"))
    |> assert_path(context.ruby)
  end

  test "the days are those of the settings", context do
    # The page of the settings sends the place that it showed with each save.
    [offer] = Ruby.offers(context.admin)

    {:ok, _settings} =
      Ruby.save_settings(%{retention_days: 30, agreed_to: offer.place_key}, context.admin)

    context.conn
    |> visit(context.how)
    |> assert_has(main() |> region("What Rescord keeps"),
      text: "Rescord keeps a conversation for 30 days after its last message"
    )
  end

  test "nobody else, and nobody while Ruby is off", context do
    {_, other} = member!(context.organisation, :member, context.administrator)

    assert_raise RescordWeb.NotFound, fn ->
      build_conn() |> sign_in(other) |> visit(context.how)
    end

    # Nor for a member who could ask Ruby, once it is off.
    {:ok, _settings} = Ruby.save_settings(%{enabled: false}, context.admin)

    assert_raise RescordWeb.NotFound, fn -> visit(context.conn, context.how) end
  end
end
