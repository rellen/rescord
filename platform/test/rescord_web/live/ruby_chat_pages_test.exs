defmodule RescordWeb.RubyChatPagesTest do
  @moduledoc """
  Holds the page of Ruby (ADR 0069): who opens it, the start with the
  things to ask, a question and its answer as the page hears it, Stop, a
  reply that failed, and a conversation of another member. The tests find
  what a person finds (ADR 0107): each message is an article, named by who
  said it, and the answer on its way is "Ruby is working" or "Ruby is
  writing".

  The job of a reply runs in the test process, with the scripted model. No
  test calls a provider.

  Each test creates an organisation, so the tests do not run beside others.
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest, only: [render_async: 1, render_hook: 3]
  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures
  import Rescord.RubyFixtures

  alias Rescord.{Accounts, Ruby}
  alias Rescord.Ruby.{Events, ScriptedModel}

  @message "Message to Ruby"

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    admin = [actor: administrator, tenant: organisation]

    # A carer may ask Ruby, and has the powers of a member besides.
    {:ok, carer} = Accounts.define_role(%{name: "Carer", powers: [:ruby]}, admin)
    {ana_member, ana} = member!(organisation, :member, administrator)
    {:ok, _member} = Accounts.set_member_role(ana_member, carer.id, admin)

    ruby_on!(root, admin)
    lists = lists!(organisation, root)
    biscuit = resident!(lists, admin, %{name: "Biscuit"})

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     admin: admin,
     ana: ana,
     biscuit: biscuit,
     lists: lists,
     as_ana: [actor: ana, tenant: organisation],
     path: ~p"/o/#{organisation.short_name}/ruby",
     conn: sign_in(context.conn, ana)}
  end

  # Runs the jobs of the queue in this process. A fault fails the test.
  defp work!, do: Oban.drain_queue(queue: :ruby, with_safety: false)

  defp open(conn, path), do: conn |> visit(path) |> loaded()
  defp loaded(session), do: unwrap(session, &render_async/1)

  defp start, do: main() |> region("A new conversation")
  defp asks, do: start() |> list("Things to ask")
  defp chat, do: main() |> region("Conversation")
  defp question, do: chat() |> article("You said")
  defp reply, do: chat() |> article("Ruby")
  defp answer(doing), do: chat() |> article("Ruby #{doing}")
  defp composer, do: main() |> form(@message)
  defp records, do: reply() |> list("From the records")

  # What the page says to a screen reader, in its one quiet status.
  defp heard(session), do: text(session, main() |> status())

  defp count(session, locator), do: session |> all(locator) |> length()

  # The words of Ruby in bold, as the Markdown of a reply makes them.
  defp bold(session, locator) do
    session |> one(locator) |> LazyHTML.query("strong") |> Enum.map(&visible_text/1)
  end

  # The letter of a portrait: decoration, which a screen reader skips.
  defp portrait(session, locator) do
    session
    |> one(locator)
    |> LazyHTML.query(~s(span[aria-hidden="true"]))
    |> LazyHTML.text()
    |> String.trim()
  end

  # The HTML of main: what no attribute and no text may hold.
  defp main_html(session), do: session |> one(main()) |> LazyHTML.to_html()

  defp hrefs(session, locator),
    do: session |> all(locator) |> Enum.flat_map(&LazyHTML.attribute(&1, "href"))

  # Each way on of the reply: its buttons and its links.
  defp ways_on(session),
    do: names(session, reply() |> button(nil)) ++ names(session, reply() |> link(nil))

  # Asks a thing to ask on the start, and follows the page to the
  # conversation.
  defp ask(context, words) do
    context.conn |> open(context.path) |> click(asks() |> button(words))
  end

  defp say(session, words) do
    session
    |> within(composer(), &fill_in(&1, @message, with: words))
    |> click(composer() |> button("Send"))
  end

  describe "who opens the page" do
    test "a member who may ask Ruby, with no class in the markup", context do
      session =
        context.conn
        |> open(context.path)
        |> assert_has(main() |> heading(level: 1), text: "Ruby")
        |> assert_has(main(), text: "The assistant of Wattle Creek")
        |> assert_has(start(),
          text: "The administrators of Wattle Creek, whose role can change its settings"
        )
        |> assert_has(composer() |> field(@message))
        |> assert_has(composer() |> button("Send"))

      refute main_html(session) =~ ~r/\sclass=/
    end

    test "nobody else: the address is a page that is not there", context do
      # A member whose role does not have the power.
      {_, other} = member!(context.organisation, :member, context.administrator)

      assert_raise RescordWeb.NotFound, fn ->
        build_conn() |> sign_in(other) |> visit(context.path)
      end

      # A root user who is no member.
      assert_raise RescordWeb.NotFound, fn ->
        build_conn() |> sign_in(context.root) |> visit(context.path)
      end

      # Ruby is off for the organisation.
      {:ok, _settings} = Ruby.save_settings(%{enabled: false}, context.admin)

      assert_raise RescordWeb.NotFound, fn -> visit(context.conn, context.path) end
    end

    test "a conversation of another member goes back to the start", context do
      theirs = Ruby.start_conversation!(%{}, context.admin)

      context.conn
      |> visit(context.path <> "/" <> theirs.id)
      |> assert_path(context.path)
      |> assert_has(alert(), text: "There is no such conversation.")

      context.conn
      |> visit(context.path <> "/not-an-id")
      |> assert_path(context.path)
    end
  end

  describe "the start" do
    test "offers the things to ask that the role can read", context do
      session = open(context.conn, context.path)

      # The first four that the tools of the carer answer.
      assert count(session, asks() |> item(nil)) == 4

      for words <- ["What is still to do today?", "What is running low?"],
          do: assert_has(session, asks() |> button(words))

      # A thing to ask needs its tool, for this person.
      assert Ruby.reads?(context.ana, context.organisation, "care_overview")
      refute Ruby.reads?(context.ana, context.organisation, "no_such_tool")
      refute Ruby.reads?(user!(), context.organisation, "care_overview")
      refute Ruby.reads?(nil, context.organisation, "care_overview")
    end

    test "lists the last conversations of the person, at their newest message", context do
      conversation = Ruby.start_conversation!(%{}, context.as_ana)
      Ruby.start_conversation!(%{}, context.admin)

      recent = start() |> list("Your last conversations")
      session = open(context.conn, context.path)

      assert href(session, recent |> link(~r/^A new conversation\b/)) ==
               "#{context.path}/#{conversation.id}#newest"

      assert count(session, recent |> item(nil)) == 1
    end

    test "sends no blank message, and makes no conversation for one", context do
      context.conn
      |> open(context.path)
      |> say("   ")
      |> refute_has(chat())

      assert Ruby.conversations!(context.as_ana) == []
    end
  end

  describe "a conversation" do
    test "a question, the words as they arrive, and the answer", context do
      session = ask(context, "Who is on medication today?")
      [conversation] = Ruby.conversations!(context.as_ana)

      # The question is in the list, and Ruby is working.
      session
      |> assert_path(context.path <> "/" <> conversation.id)
      |> assert_has(question(), text: "Who is on medication today?")
      |> assert_has(answer("is working"))
      |> assert_has(composer() |> button("Stop"))
      |> refute_has(composer() |> button("Send"))

      assert heard(session) == "Ruby is working."

      # The words so far, as the job tells them: Markdown that is still
      # open is closed.
      Events.text(%{id: Ecto.UUID.generate(), conversation_id: conversation.id}, "**Biscuit")
      assert bold(session, answer("is writing")) == ["Biscuit"]
      assert heard(session) == "Ruby is writing the answer."

      ScriptedModel.script([{:text, "Biscuit gets a **sample antibiotic** today."}])
      work!()

      session
      |> refute_has(answer("is writing"))
      |> assert_has(composer() |> button("Send"))

      assert bold(session, reply()) == ["sample antibiotic"]
      assert heard(session) == "Ruby answered."

      # The conversation has the title that Ruby gave it, and the next
      # question goes on in it.
      title = Ruby.conversation!(conversation.id, context.as_ana).title
      assert_has(session, main() |> heading(level: 1), text: title)

      session = say(session, "And tomorrow?")

      assert names(session, chat() |> article(nil)) == [
               "You said",
               "Ruby",
               "You said",
               "Ruby is working"
             ]

      assert_has(session, question(), text: "And tomorrow?")
    end

    test "a page that opens again shows the conversation as it is", context do
      session = ask(context, "Who is on medication today?")
      ScriptedModel.script([{:text, "Nobody today."}])
      work!()

      session
      |> PhoenixTest.Driver.current_path()
      |> then(&open(context.conn, &1))
      |> assert_has(question(), text: "Who is on medication today?")
      |> assert_has(reply(), text: "Nobody today.")
      |> refute_has(answer("is working"))
      |> refute_has(answer("is writing"))
    end

    test "Stop ends the answer, and keeps the conversation", context do
      session =
        context
        |> ask("Who is on medication today?")
        |> click(composer() |> button("Stop"))

      ScriptedModel.script([{:text, "Never read."}])
      work!()

      session
      |> assert_has(reply(), text: "You stopped this answer.")
      |> refute_has(reply(), text: "Never read.")
      |> assert_has(composer() |> button("Send"))

      assert heard(session) == "You stopped the answer."
    end

    test "a reply that failed says so, and that nothing was recorded", context do
      session = ask(context, "Who is on medication today?")
      # Ruby is off by the time the job runs.
      {:ok, _settings} = Ruby.save_settings(%{enabled: false}, context.admin)
      capture_log(fn -> work!() end)

      assert_has(session, reply() |> alert(), text: "Nothing was recorded.")
      assert heard(session) == "Ruby could not answer."
    end
  end

  describe "the steps and the records of an answer" do
    test "a step while Ruby reads, and the step folded in the answer", context do
      session = ask(context, "Who is on medication today?")

      conversation_id =
        session |> PhoenixTest.Driver.current_path() |> String.split("/") |> List.last()

      reply = %{id: Ecto.UUID.generate(), conversation_id: conversation_id}
      steps = answer("is working") |> list("What Ruby does")

      step = %{
        "call_id" => "toolu_1",
        "tool" => "find_residents",
        "arguments" => %{},
        "state" => "running",
        "count" => nil,
        "refs" => []
      }

      Events.step(reply, step)
      assert names(session, steps |> item(nil)) == ["Looks for residents"]
      assert heard(session) == "Ruby looks for residents."

      Events.step(reply, %{step | "state" => "done", "count" => 3})
      assert names(session, steps |> item(nil)) == ["Looked for residents 3 residents"]

      # Once Ruby writes, the steps fold.
      Events.text(reply, "Three residents.")

      session
      |> refute_has(chat() |> list("What Ruby does"))
      |> assert_has(answer("is writing") |> details("What Ruby read: 1 step"))
    end

    test "a link and a card only for a record that a tool returned", context do
      biscuit = "resident:" <> context.biscuit.id
      stranger = "resident:" <> Ecto.UUID.generate()

      ScriptedModel.script([
        {:tool, "find_residents", %{}},
        {:text,
         "[Biscuit](#{biscuit}) is in care. [Clover](#{stranger}) is not. " <>
           "[Look](javascript:alert(1)) and [here](https://example.org/)."}
      ])

      session = ask(context, "Who is on medication today?")
      work!()

      page = ~p"/o/#{context.organisation.short_name}/residents/#{context.biscuit.id}"

      # One link in the words, and the card of the record below them.
      assert names(session, reply() |> link(nil)) == ["Biscuit", "Biscuit"]
      assert hrefs(session, reply() |> link("Biscuit")) == [page, page]
      assert names(session, records() |> link(nil)) == ["Biscuit"]
      assert portrait(session, records() |> link("Biscuit")) == "B"

      session
      |> assert_has(reply(), text: "Clover is not.")
      |> assert_has(reply(), text: "Look and here.")

      refute main_html(session) =~ "javascript:"
      refute main_html(session) =~ "example.org"

      # The step, folded.
      steps = reply() |> details("What Ruby read: 1 step")
      assert names(session, steps |> item(nil)) == ["Looked for residents 1 resident"]

      # A page that opens again draws the same.
      again = open(context.conn, PhoenixTest.Driver.current_path(session))
      assert hrefs(again, reply() |> link("Biscuit")) == [page, page]
      assert href(again, records() |> link("Biscuit")) == page
    end

    test "a link to a page of the help, and no card for it", context do
      ScriptedModel.script([
        {:tool, "rescord_help", %{"topic" => "stock"}},
        {:text, "Press \"I counted the stock\" on [Stock of the items](page:stock)."}
      ])

      session = ask(context, "What is running low?")
      work!()

      assert href(session, reply() |> link("Stock of the items")) ==
               ~p"/o/#{context.organisation.short_name}/inventory"

      refute_has(session, records())
    end
  end

  describe "a conversation about a record" do
    test "from a resident: the card, the things to ask about it, and the conversation", context do
      ref = "resident:" <> context.biscuit.id
      page = ~p"/o/#{context.organisation.short_name}/residents/#{context.biscuit.id}"
      card = main() |> link("About Biscuit")

      session = open(context.conn, context.path <> "?" <> URI.encode_query(about: ref))
      assert href(session, card) == page
      assert portrait(session, card) == "B"

      session =
        session
        |> assert_has(asks() |> button("What happened to Biscuit this week?"))
        |> refute_has(asks() |> button("What is running low?"))
        |> click(asks() |> button("What happened to Biscuit this week?"))

      [conversation] = Ruby.conversations!(context.as_ana)
      assert conversation.about == ref
      path = context.path <> "/" <> conversation.id
      assert_path(session, path)

      # The conversation keeps the card, and a page that opens it again shows it.
      assert href(session, card) == page
      assert href(open(context.conn, path), card) == page

      # The header of the first message tells Ruby the record, by its
      # reference and not by its name.
      ScriptedModel.script([{:text, "Biscuit was weighed on Monday."}])
      work!()

      [%{messages: messages} | _rest] = ScriptedModel.requests()

      sent =
        for %{role: :user, content: parts} <- messages, %{text: text} <- parts, into: "", do: text

      assert sent =~ "about: " <> ref
      assert sent =~ "What happened to Biscuit this week?"
    end

    test "from an item of the inventory", context do
      hay =
        Rescord.Inventory.add_item!(
          %{name: "Meadow hay", unit_id: context.lists.unit.bag},
          context.admin
        )

      # An id in capitals is the same id.
      about = URI.encode_query(about: "item:" <> String.upcase(hay.id))
      card = main() |> link("About Meadow hay")
      session = open(context.conn, context.path <> "?" <> about)

      assert href(session, card) == "/o/#{context.organisation.short_name}/inventory/#{hay.id}"
      assert portrait(session, card) == ""
      assert_has(session, asks() |> button("How much Meadow hay is left?"))
    end

    test "a reference that names no record of the person is a plain start", context do
      card = main() |> link(~r/^About\b/)

      for ref <- [
            "resident:" <> Ecto.UUID.generate(),
            "resident:not-an-id",
            "member:" <> context.ana.id,
            "Biscuit",
            "",
            String.duplicate("resident:", 1000)
          ] do
        context.conn
        |> open(context.path <> "?" <> URI.encode_query(about: ref))
        |> refute_has(card)
        |> assert_has(asks() |> button("What is running low?"))
      end

      # A list or a map in the place of the reference.
      for query <- ["about[]=x", "about[k]=v"] do
        context.conn
        |> open(context.path <> "?" <> query)
        |> refute_has(card)
        |> assert_has(asks() |> button("What is running low?"))
      end

      # A conversation about a record that is gone opens with no card.
      conversation =
        Ruby.start_conversation!(%{about: "resident:" <> Ecto.UUID.generate()}, context.as_ana)

      context.conn
      |> open(context.path <> "/" <> conversation.id)
      |> refute_has(card)
    end
  end

  describe "the links to Ruby" do
    test "in the bar, on the first page and on a resident, for who may ask",
         context do
      org = context.organisation.short_name
      ruby = ~p"/o/#{org}/ruby"
      bar = banner() |> navigation("Site")

      home = open(context.conn, ~p"/o/#{org}")
      assert href(home, bar |> link("Ruby")) == ruby
      # One link in the navigation of the site: none in the menu besides.
      assert count(home, banner() |> link("Ruby")) == 1

      # Ruby comes first of the parts of the organisation.
      parts = main() |> navigation("The parts of Wattle Creek")
      assert home |> names(parts |> link(nil)) |> List.first() == "Ask Ruby"
      assert href(home, parts |> link("Ask Ruby")) == ruby

      about = ruby <> "?" <> URI.encode_query(about: "resident:" <> context.biscuit.id)
      resident = open(context.conn, ~p"/o/#{org}/residents/#{context.biscuit.id}")
      assert href(resident, main() |> link("Ask Ruby")) == about

      tasks = open(context.conn, ~p"/o/#{org}/tasks")
      assert href(tasks, main() |> link("Ask Ruby")) == ruby

      # The page of Ruby is the current one in the bar.
      page = open(context.conn, ruby)
      assert attribute(page, bar |> link("Ruby"), "aria-current") == "true"
      assert attribute(home, bar |> link("Ruby"), "aria-current") == nil
    end

    test "a person who cannot ask Ruby finds no link", context do
      org = context.organisation.short_name
      {_, other} = member!(context.organisation, :member, context.administrator)
      conn = sign_in(build_conn(), other)

      for path <- [
            ~p"/o/#{org}",
            ~p"/o/#{org}/residents/#{context.biscuit.id}",
            ~p"/o/#{org}/tasks"
          ] do
        session =
          conn
          |> open(path)
          |> refute_has(banner() |> link("Ruby"))
          |> refute_has(main() |> link("Ask Ruby"))

        refute Enum.any?(hrefs(session, link(nil)), &String.starts_with?(&1, "/o/#{org}/ruby"))
      end

      # Nor does anybody while Ruby is off.
      {:ok, _settings} = Ruby.save_settings(%{enabled: false}, context.admin)

      context.conn
      |> open(~p"/o/#{org}/residents/#{context.biscuit.id}")
      |> refute_has(banner() |> link("Ruby"))
      |> refute_has(main() |> link("Ask Ruby"))
    end
  end

  describe "what goes wrong" do
    # Asks, and runs the job with the script: the answer fails for a reason.
    defp answered(context, script) do
      ScriptedModel.script(script)
      session = ask(context, "Who is on medication today?")
      capture_log(fn -> work!() end)
      session
    end

    defp failure(session), do: text(session, reply() |> alert())

    test "each failure of a reply says what happened, and its way on", context do
      overloaded = %{status: 529}

      for {script, words, way} <- [
            {[{:error, :timeout}], "the service that Ruby thinks with did not respond",
             "Try again"},
            {[{:error, overloaded}], "Ruby is busy. Nothing was recorded.", "Try again"},
            {[{:error, %{status: 400}}], "refused the request", "New conversation"},
            {[{:error, %{status: 401}}], "Ruby is not set up on this server", nil},
            {[{:error, %{status: 400, reason: "usage limits"}}],
             "the limit of this server for the month", nil},
            {List.duplicate({:tool, "find_residents", %{}}, 8), "took too many steps", nil}
          ] do
        session = answered(context, script)

        assert failure(session) =~ words
        assert failure(session) =~ "Nothing was recorded" or words =~ "too many steps"
        assert ways_on(session) == List.wrap(way)

        # The field stays, but after "New conversation".
        assert_has(session, composer() |> field(@message))
      end
    end

    test "Try again sends the message of the member again", context do
      session =
        context
        |> answered([{:error, :timeout}])
        |> click(reply() |> button("Try again"))

      assert count(session, question()) == 2
      assert_has(session, answer("is working"))
      # The way on of the reply before is gone while Ruby answers.
      assert ways_on(session) == []

      ScriptedModel.script([{:text, "Two residents."}])
      work!()
      assert_has(session, chat() |> article("Ruby"), text: "Two residents.")
    end

    test "Try again only for the last reply, and only where a second try can go better",
         context do
      session = answered(context, [{:error, :timeout}])
      [asked, _reply] = Ruby.messages!(conversation_of(context), context.as_ana)

      # A reply that was cut cannot be tried again by a crafted event.
      session = say(session, "And tomorrow?")
      ScriptedModel.script([{:cut, "Tomorrow"}])
      work!()

      session
      |> unwrap(&render_hook(&1, "again", %{"id" => asked.id}))
      |> refute_has(answer("is working"))

      assert count(session, question()) == 2
    end

    test "a message that comes too fast stays in the field, and Try again sends it", context do
      # Six messages in a minute are the most that a member sends.
      ScriptedModel.script(List.duplicate({:text, "Two."}, 6))
      session = ask(context, "Who is on medication today?")
      work!()

      session =
        Enum.reduce(2..6, session, fn n, session ->
          session = say(session, "And #{n}?")
          work!()
          session
        end)

      session =
        session
        |> say("And seven?")
        |> assert_has(main() |> alert(), text: "Wait a moment before you ask again.")

      assert value(session, composer() |> field(@message)) == "And seven?"
      # One Try again, which sends the form: the reply before has none
      # while the refusal shows.
      assert names(session, main() |> button("Try again")) == ["Try again"]
      assert attribute(session, main() |> button("Try again"), "form") == "ruby-say"
      assert count(session, question()) == 6
    end

    test "a refusal hides its words and closes the conversation", context do
      session = answered(context, [{:refusal, "I will not say this."}])
      closed = main() |> region("This conversation is closed.")

      assert failure(session) =~ "Ruby cannot help with that. Nothing was recorded."
      refute main_html(session) =~ "I will not say this."

      session
      |> refute_has(composer())
      |> assert_has(closed |> link("New conversation"))
    end

    test "an answer that was cut keeps its words, and asks for the rest", context do
      session =
        context
        |> answered([{:cut, "Biscuit and Clover are"}])
        |> assert_has(reply(), text: "Biscuit and Clover are")
        |> assert_has(reply(), text: "The answer was cut short. Ask for the rest.")
        |> refute_has(reply() |> alert())
        |> click(reply() |> button("Ask for the rest"))

      assert_has(session, question(), text: "Please go on with the rest of the answer.")
    end

    test "a message past the allowance is refused, with the way to the settings for who sets them",
         context do
      [offer] = Ruby.offers(context.admin)

      {:ok, _settings} =
        Ruby.save_settings(
          %{enabled: true, provider_id: offer.id, agreed_to: offer.place_key, allowance: 0},
          context.admin
        )

      settings = main() |> link("The settings of Ruby")

      context.conn
      |> open(context.path)
      |> click(asks() |> button("Who is on medication today?"))
      |> assert_has(main() |> alert(), text: "Ruby has no allowance for Wattle Creek")
      |> refute_has(main() |> button("Try again"))
      |> refute_has(settings)

      assert Ruby.conversations!(context.as_ana) == []

      # An administrator gets the link to the settings.
      session =
        build_conn()
        |> sign_in(context.administrator)
        |> open(context.path)
        |> click(asks() |> button("Who is on medication today?"))

      assert href(session, settings) == "/o/#{context.organisation.short_name}/settings/ruby"
    end

    test "a page that opens in the middle of an answer shows the words so far", context do
      conversation = Ruby.start_conversation!(%{}, context.as_ana)
      message = Ruby.say!(conversation.id, "Who is on medication today?", context.as_ana)
      {:ok, reply} = Rescord.Ruby.Replies.open(message, context.organisation)

      :ok =
        Rescord.Ruby.Replies.save(
          reply,
          %{text: "Biscuit gets **a sample**"},
          context.organisation
        )

      session = open(context.conn, context.path <> "/" <> conversation.id)
      assert bold(session, answer("is writing")) == ["a sample"]
      assert_has(session, composer() |> button("Stop"))
    end
  end

  defp conversation_of(context) do
    [conversation] = Ruby.conversations!(context.as_ana)
    conversation.id
  end
end
