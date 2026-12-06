defmodule RescordWeb.RubyReadPagesTest do
  @moduledoc """
  Holds what an administrator reads of the conversations of a member with
  Ruby (ADR 0069): the way in from the table of the use, the list of one
  member, and one conversation as the member's page draws it, with no form
  and no button; and that nobody else opens them, a root user who is no
  member neither. The tests find what a person finds (ADR 0107).

  The reply runs with the scripted model: no test calls a provider.

  Each test creates an organisation, so the tests do not run beside others.
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Rescord.AccountsFixtures
  import Rescord.ClockFixtures
  import Rescord.RubyFixtures

  alias Rescord.{Accounts, Ruby}
  alias Rescord.Ruby.ScriptedModel

  setup context do
    # The use is of a month of UTC: the rows of a test are of its day.
    clear_of_edge(to_timeout(day: 1))

    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    admin = [actor: administrator, tenant: organisation]

    # A carer may ask Ruby, and may not change the settings.
    {:ok, carer} = Accounts.define_role(%{name: "Carer", powers: [:ruby]}, admin)
    {ana_member, ana} = member!(organisation, :member, administrator)
    {:ok, ana_member} = Accounts.set_member_role(ana_member, carer.id, admin)
    as_ana = [actor: ana, tenant: organisation]

    ruby_on!(root, admin)

    # A conversation of Ana with a whole answer, which writes her use.
    conversation = Ruby.start_conversation!(%{}, as_ana)
    Ruby.say!(conversation.id, "What is running low?", as_ana)
    ScriptedModel.script([{:text, "Nothing is low."}])
    Oban.drain_queue(queue: :ruby, with_safety: false)
    conversation = Ruby.rename_conversation!(conversation, "Hay for December", as_ana)

    settings = ~p"/o/#{organisation.short_name}/settings/ruby"
    list = settings <> "/members/#{ana.id}"

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     admin: admin,
     ana: ana,
     ana_member: ana_member,
     as_ana: as_ana,
     conversation: conversation,
     ana_name: to_string(ana.email),
     settings: settings,
     list: list,
     one: list <> "/" <> conversation.id,
     conn: sign_in(context.conn, administrator)}
  end

  defp reply_of(context) do
    {:ok, messages} = Ruby.messages(context.conversation.id, context.as_ana)
    Enum.find(messages, &(&1.source == :ruby))
  end

  test "from the table of the use to one conversation, to read and not to change", context do
    {:ok, _reply} = Ruby.rate_reply(reply_of(context), :up, context.as_ana)

    session =
      context.conn
      |> visit(context.settings)
      |> click(
        main()
        |> table("The replies and the cost of each member")
        |> link(context.ana_name)
      )
      |> assert_path(context.list)
      |> assert_has(main() |> heading(level: 1), text: "The conversations of #{context.ana_name}")
      |> assert_has(main(), text: "You cannot add to them, change them or remove them.")
      |> click(main() |> region("Their conversations") |> link(~r/^Hay for December /))
      |> assert_path(context.one)
      |> assert_has(main() |> heading(level: 1), text: "Hay for December")
      |> assert_has(main() |> heading(level: 2), text: "#{context.ana_name} said")
      |> assert_has(main(), text: "Nothing is low.")
      |> assert_has(main(), text: "#{context.ana_name} said that this answer was right.")
      |> assert_has(navigation("Breadcrumb") |> link(context.ana_name))

    # The page of an administrator changes nothing: no form, and no button.
    session
    |> refute_has("main button")
    |> refute_has("main form")
    |> refute_has(main() |> field("Message to Ruby"))
  end

  test "an answer on its way is one line", context do
    Ruby.say!(context.conversation.id, "And the oats?", context.as_ana)

    context.conn
    |> visit(context.one)
    |> assert_has(main(), text: "And the oats?")
    |> assert_has(main(),
      text: "Ruby is answering #{context.ana_name} now. Open the page again to read the answer."
    )
  end

  test "the list and the conversation are of that member only", context do
    {_, ben} = member!(context.organisation, :administrator, context.root)
    theirs = Ruby.start_conversation!(%{}, actor: ben, tenant: context.organisation)

    # Ben's conversation is not one of Ana's.
    assert_raise RescordWeb.NotFound, fn ->
      visit(context.conn, context.list <> "/" <> theirs.id)
    end

    for path <- [
          context.settings <> "/members/" <> Ecto.UUID.generate(),
          context.settings <> "/members/not-an-id",
          context.list <> "/" <> Ecto.UUID.generate(),
          context.list <> "/not-an-id"
        ] do
      assert_raise RescordWeb.NotFound, fn -> visit(context.conn, path) end
    end
  end

  # A second question of Ana in her conversation, and its reply as the
  # script makes it.
  defp asked!(context, words, script) do
    Ruby.say!(context.conversation.id, words, context.as_ana)
    ScriptedModel.script(script)
    ExUnit.CaptureLog.capture_log(fn -> Oban.drain_queue(queue: :ruby, with_safety: false) end)
  end

  test "a failed answer is a past fact, with no way on and no alert", context do
    asked!(context, "And the oats?", [{:error, :timeout}])

    context.conn
    |> visit(context.one)
    |> assert_has(main(),
      text: "Ruby did not answer: the service that Ruby thinks with did not respond."
    )
    |> refute_has(main(), text: "Try again")
    |> refute_has("main [role=alert]")
    |> refute_has("main button")
  end

  test "an answer cut short asks the administrator for nothing", context do
    asked!(context, "And the oats?", [{:cut, "Tomorrow"}])

    context.conn
    |> visit(context.one)
    |> assert_has(main(), text: "The answer was cut short.")
    |> refute_has(main(), text: "Ask for the rest")
    |> refute_has("main button")
  end

  test "what was wrong stays the member's until they send it", context do
    {:ok, reply} = Ruby.rate_reply(reply_of(context), :down, context.as_ana)
    {:ok, reply} = Ruby.report_reply(reply, %{rating_note: "We have oats."}, context.as_ana)

    session =
      context.conn
      |> visit(context.one)
      |> assert_has(main(), text: "#{context.ana_name} said that this answer was not right.")
      |> refute_has(main(), text: "We have oats.")

    {:ok, _reply} =
      Ruby.report_reply(reply, %{rating_note: "We have oats.", send: true}, context.as_ana)

    session
    |> visit(context.one)
    |> assert_has(main(),
      text: "#{context.ana_name} sent this answer to the administrators: \"We have oats.\""
    )
  end

  test "a former member has no link, and their conversations are not there", context do
    :ok = Accounts.remove_member(context.ana_member, context.admin)

    context.conn
    |> visit(context.settings)
    |> refute_has(
      main()
      |> table("The replies and the cost of each member")
      |> link(~r/#{Regex.escape(context.ana_name)}/)
    )

    assert_raise RescordWeb.NotFound, fn -> visit(context.conn, context.list) end
  end

  test "a member who cannot change the settings, and a root user, read nothing", context do
    for user <- [context.ana, context.root], path <- [context.list, context.one] do
      assert_raise RescordWeb.NotFound, fn ->
        build_conn() |> sign_in(user) |> visit(path)
      end
    end
  end
end
