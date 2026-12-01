defmodule RescordWeb.Features.RubyTest do
  @moduledoc """
  A conversation with Ruby in a real browser, on the screen of a small
  phone (ADR 0069 and ADR 0023): a member presses a thing to ask, sees the
  question and "is working", and reads the answer when the job has
  written it; then Enter, on a keyboard with a mouse, sends the next
  question from the field.

  The job of a reply runs in the test process, with the scripted model.
  No test calls a provider.

  The test creates an organisation, so it does not run beside others. Its
  member has an address of its own: an address gets a few sign-in links
  in a quarter of an hour.
  """

  use RescordWeb.FeatureCase, async: false
  use RescordWeb.Roles, browser: true

  import Rescord.ResidentsFixtures
  import Rescord.RubyFixtures

  alias Rescord.Ruby.ScriptedModel

  @address "a.member.who.asks.ruby@wattle-creek.example.org"
  @from_a_resident "a.member.who.asks.about.biscuit@wattle-creek.example.org"

  @small [viewport: %{width: 320, height: 640}, has_touch: true]

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root, @address)
    {_, _other} = member!(organisation, :administrator, root, @from_a_resident)
    admin = [actor: administrator, tenant: organisation]
    ruby_on!(root, admin)
    biscuit = resident!(lists!(organisation, root), admin, %{name: "Biscuit"})

    # The email of the invitation is not what the test looks at.
    flush_emails()

    {:ok,
     as: admin,
     ruby: "/o/#{organisation.short_name}/ruby",
     biscuit: "/o/#{organisation.short_name}/residents/#{biscuit.id}"}
  end

  defp work!, do: Oban.drain_queue(queue: :ruby, with_safety: false)

  defp chat, do: main() |> region("Conversation")
  defp question, do: chat() |> article("You said")
  defp reply, do: chat() |> article("Ruby")
  defp working, do: chat() |> article("Ruby is working")
  defp last, do: main() |> complementary("Your last conversations")
  defp card, do: main() |> link("About Biscuit")

  # The link of a conversation is named by its name and its time.
  defp shown?(session, name),
    do:
      within(session, last() |> link(~r/^#{name} /), &assert_has(&1, ":scope[aria-current=page]"))

  defp site, do: navigation("Site")

  # Where the browser draws the one element that a locator finds.
  defp box(session, locator) do
    unwrap(session, fn %{frame_id: frame} ->
      {:ok, box} =
        PlaywrightEx.Locator.evaluate(frame,
          selector: RescordWeb.Roles.playwright(locator),
          expression: "(element) => element.getBoundingClientRect().toJSON()",
          is_function: true,
          timeout: 5_000
        )

      send(self(), {:box, box})
    end)

    assert_received {:box, box}
    box
  end

  defp links_to(session, locator, path),
    do: within(session, locator, &assert_has(&1, ":scope[href=\"#{path}\"]"))

  # A conversation of the member with a question and its answer, and a name.
  defp conversation!(context, name) do
    conversation = Rescord.Ruby.start_conversation!(%{}, context.as)
    Rescord.Ruby.say!(conversation.id, "What is running low?", context.as)
    ScriptedModel.script([{:text, "Nothing is low."}])
    work!()
    {:ok, conversation} = Rescord.Ruby.rename_conversation(conversation, name, context.as)
    conversation
  end

  @tag browser_context_opts: @small
  test "a member asks a thing on a phone, and reads the answer", %{conn: session, ruby: ruby} do
    session =
      session
      |> sign_in_with_link(@address)
      |> visit(ruby)
      |> assert_has(main() |> heading(level: 1), text: "Ruby", exact: true)
      |> assert_connected()
      # The one line that a member must not miss, in the size of the others.
      |> assert_has(region("A new conversation"),
        text:
          "The administrators of Wattle Creek, whose role can change its settings, can read what you ask Ruby."
      )
      |> click_button("Who is on medication today?")
      |> assert_has(question(), text: "Who is on medication today?")
      |> assert_has(working())
      |> assert_has(main() |> button("Stop"))

    ScriptedModel.script([{:text, "Two residents are on **medication** today."}])
    work!()

    session
    |> within(reply(), &assert_has(&1, "strong", text: "medication"))
    |> refute_has(working())
    |> assert_has(main() |> button("Send"))
    |> assert_has(main() |> status(), text: "Ruby answered.")
  end

  test "Enter sends from the field on a keyboard with a mouse, and Shift+Enter does not",
       %{conn: session, ruby: ruby} do
    session
    |> sign_in_with_link(@address)
    |> visit(ruby)
    |> assert_connected()
    |> fill_in("Message to Ruby", with: "Who arrived this week?")
    |> press("#ruby-message", "Shift+Enter")
    |> refute_has(question())
    |> press("#ruby-message", "Enter")
    |> assert_has(question(), text: "Who arrived this week?")
    |> assert_has(working())
  end

  @tag browser_context_opts: @small
  test "from the page of a resident on a phone, a conversation about the resident",
       %{conn: session, biscuit: biscuit} do
    session
    |> sign_in_with_link(@from_a_resident)
    |> visit(biscuit)
    |> assert_has(banner() |> navigation("Site") |> link("Ruby"))
    |> click(main() |> link("Ask Ruby"))
    |> assert_has(main() |> heading(level: 1), text: "Ruby", exact: true)
    |> links_to(card(), biscuit)
    |> assert_connected()
    |> click_button("What happened to Biscuit this week?")
    |> assert_has(question(), text: "What happened to Biscuit this week?")
    |> links_to(card(), biscuit)
  end

  @tag browser_context_opts: [viewport: %{width: 1280, height: 800}]
  test "on a wide screen the link to Ruby is in the first row of the bar, once",
       %{conn: session, biscuit: biscuit} do
    session
    |> sign_in_with_link(@address)
    |> visit(biscuit)
    |> assert_connected()
    |> assert_has(site() |> link("Ruby"), count: 1)
    |> then(fn session ->
      ruby = box(session, site() |> link("Ruby"))
      bell = box(session, site() |> link(~r/^Notifications/))
      # The first link of the second row: the parts of the organisation.
      parts = box(session, site() |> link("Wattle Creek"))

      assert ruby["width"] > 0, "the link to Ruby is not in view"
      assert ruby["bottom"] <= parts["top"], "the link to Ruby is below the first row"
      assert ruby["right"] <= bell["left"], "the link to Ruby is after the bell"
      session
    end)
  end

  @tag browser_context_opts: [viewport: %{width: 1280, height: 800}]
  test "on a wide screen the last conversations are beside the open one",
       %{conn: session} = context do
    hay = conversation!(context, "Hay for December")
    pens = conversation!(context, "Who is in the pens")

    session
    |> sign_in_with_link(@address)
    |> visit(context.ruby <> "/" <> pens.id)
    |> assert_connected()
    |> shown?("Who is in the pens")
    |> then(fn session ->
      beside = box(session, last())
      log = box(session, chat())

      assert beside["width"] > 0, "the conversations are not in view"
      assert beside["right"] <= log["left"], "they are not beside it"
      session
    end)
    |> click(last() |> link(~r/^Hay for December /))
    |> assert_has(main() |> heading(level: 1), text: "Hay for December")
    |> shown?("Hay for December")
    |> assert_path(context.ruby <> "/" <> hay.id)
  end

  @tag browser_context_opts: @small
  test "a phone has no room for the conversations beside one", %{conn: session} = context do
    pens = conversation!(context, "Who is in the pens")

    session
    |> sign_in_with_link(@address)
    |> visit(context.ruby <> "/" <> pens.id)
    |> assert_connected()
    |> assert_has(main() |> heading(level: 1), text: "Who is in the pens")
    # Hidden, so neither in view nor a landmark that a screen reader names.
    |> refute_has(last())
  end
end
