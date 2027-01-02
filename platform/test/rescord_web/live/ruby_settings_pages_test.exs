defmodule RescordWeb.RubySettingsPagesTest do
  @moduledoc """
  Holds the page of the settings of the assistant in an organisation, and
  its part of the settings page (ADR 0069): who sets Ruby, each control of
  the form, each place where Ruby stands, and the agreement to the place
  of the records. The tests find what a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others.
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest,
    only: [form: 3, render_async: 1, render_submit: 1, render_submit: 3]

  import Rescord.AccountsFixtures
  import Rescord.RubyFixtures

  alias Rescord.Ruby
  alias RescordWeb.{RoleWords, RubyWords}

  @labels [
    allowance: "Allowance for a month, in US dollars",
    member_allowance: "Share of one member for a month, in US dollars",
    retention_days: "Days that a conversation is kept"
  ]

  @switch "Ruby answers the members of Wattle Creek"

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, user} = member!(organisation, :member, administrator)

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     user: user,
     admin: [actor: administrator, tenant: organisation],
     path: ~p"/o/#{organisation.short_name}/settings/ruby",
     settings_path: ~p"/o/#{organisation.short_name}/settings",
     conn: sign_in(context.conn, administrator)}
  end

  defp offered!(root, values \\ %{}) do
    root |> provider!(values) |> Ruby.change_provider!(%{offered: true}, actor: root)
  end

  defp gateway!(root, name \\ "The gateway", address \\ "https://llm.example.org/v1") do
    offered!(root, %{name: name, kind: :openai_compatible, model: "a-model", base_url: address})
  end

  defp open(conn, path), do: conn |> visit(path) |> loaded()
  defp loaded(session), do: unwrap(session, &render_async/1)

  defp place, do: main() |> region("Where the records go")
  defp does, do: main() |> region("What Ruby does here")
  defp services, do: place() |> group("The service of Ruby")
  defp switch, do: does() |> field(@switch)
  defp on?(session), do: checked?(session, switch())
  defp field_of(key), do: does() |> field(Keyword.fetch!(@labels, key))
  defp value_of(session, key), do: value(session, field_of(key))
  defp invalid?(session, key), do: attribute(session, field_of(key), "aria-invalid") == "true"
  defp stopped, do: place() |> alert()
  defp ruby_part, do: main() |> region("Ruby, the assistant")

  # Where Ruby stands, on the settings page.
  defp standing(session), do: text(session, ruby_part() |> definition("Ruby"))

  # The sentence of the one place, as the page quotes it, or nil.
  defp quoted(session) do
    case session |> one(place()) |> LazyHTML.query("blockquote") |> Enum.to_list() do
      [] -> nil
      [quote] -> visible_text(quote)
    end
  end

  # Sets the switch and fills the fields of the form by their labels, and
  # saves it.
  defp save(session, fields) do
    fields
    |> Enum.reduce(session, fn
      {:enabled, true}, session -> check(session, @switch)
      {:enabled, false}, session -> uncheck(session, @switch)
      {key, words}, session -> fill_in(session, Keyword.fetch!(@labels, key), with: words)
    end)
    |> click(does() |> button("Save the settings"))
    |> loaded()
  end

  # Chooses a service and sends the form: the radio buttons sit in the part
  # of the place, outside the form, which PhoenixTest does not follow.
  defp choose_and_save(session, provider) do
    session
    |> unwrap(fn view ->
      view
      |> form("#ruby-settings", ruby: %{provider_id: provider.id, enabled: "true"})
      |> render_submit()
    end)
    |> loaded()
  end

  defp turn_on!(context, provider) do
    [offer] = Enum.filter(Ruby.offers(context.admin), &(&1.id == provider.id))

    {:ok, settings} =
      Ruby.save_settings(
        %{enabled: true, provider_id: provider.id, agreed_to: offer.place_key},
        context.admin
      )

    settings
  end

  describe "who opens the page" do
    test "no user of another organisation, and nobody with no sign-in", context do
      other = organisation!(context.root, "Other")
      {_, outsider} = member!(other, :administrator, context.root)

      build_conn() |> sign_in(outsider) |> visit(context.path) |> assert_path("/")
      build_conn() |> visit(context.path) |> assert_path("/")
    end

    test "a member with no power settings reads that they cannot, and nothing else", context do
      provider = offered!(context.root, %{name: "A name that no member reads"})
      turn_on!(context, provider)

      session =
        context.conn
        |> recycle()
        |> sign_in(context.user)
        |> open(context.path)
        |> assert_has(main(), text: "“#{RoleWords.power(:settings)}” sets Ruby up")
        |> assert_has(main(), text: "It is on.")
        |> refute_has(main(), text: provider.name)
        |> refute_has(main(), text: "Anthropic")
        |> refute_has(main() |> form(nil))
        |> refute_has(place())

      # An event that the page does not offer changes nothing.
      unwrap(session, fn view ->
        render_submit(view, "save", %{
          "ruby" => %{"enabled" => "false", "retention_days" => "1"}
        })

        render_submit(view, "agree", %{})
      end)

      assert %{enabled: true, retention_days: 90} = Ruby.settings(context.organisation)
    end

    test "a root user who is no member sets Ruby", context do
      offered!(context.root)

      session =
        context.conn
        |> recycle()
        |> sign_in(context.root)
        |> open(context.path)
        |> save(enabled: true)
        |> assert_has(status(), text: "The settings of Ruby are saved. Ruby is on.")

      assert on?(session)
    end
  end

  describe "a server that offers no provider" do
    test "has nothing to turn on, and no form", context do
      # A provider that the root user does not offer is none.
      provider!(context.root)

      context.conn
      |> open(context.path)
      |> assert_has(main() |> region("Nothing to turn on"),
        text: "Ruby is not set up on this server"
      )
      |> assert_has(main(), text: "It is not set up on this server.")
      |> refute_has(main() |> form(nil))
      |> refute_has(main() |> field(@switch))

      context.conn
      |> open(context.settings_path)
      |> assert_has(ruby_part(), text: "Ruby is not set up on this server")
      |> refute_has(ruby_part() |> link("The settings of Ruby"))
    end
  end

  describe "a server that offers one provider" do
    setup context do
      {:ok, provider: offered!(context.root)}
    end

    test "shows the place, and Ruby is off at first", context do
      session =
        context.conn
        |> open(context.path)
        |> assert_has(main(),
          text: "It is off until a person who can change the settings turns it on."
        )
        |> refute_has(place(), text: "agreed to this place")
        |> refute_has(services())
        |> refute_has(stopped())

      assert quoted(session) ==
               "Records go to Anthropic, in the United States and other countries."

      refute on?(session)
      # The allowance starts at the amount of the provider, and the days at 90.
      assert value_of(session, :allowance) == "20"
      assert value_of(session, :retention_days) == "90"

      assert href(session, does() |> link("See the roles")) ==
               "/o/#{context.organisation.short_name}/roles"

      # Nothing of the provider but its place: no name of a model, no key.
      refute_has(session, main(), text: context.provider.model)
      refute_has(session, main(), text: key())
    end

    test "the box turns Ruby on, and writes the agreement", context do
      session =
        context.conn
        |> open(context.path)
        |> save(enabled: true)
        |> assert_has(status(), text: "The settings of Ruby are saved. Ruby is on.")
        |> assert_has(main(), text: "It is on.")
        |> assert_has(place(), text: "Wattle Creek agreed to this place on")

      assert on?(session)

      settings = Ruby.settings(context.organisation)
      assert settings.enabled
      assert settings.provider_id == context.provider.id
      assert settings.agreed_destination == "anthropic"
      assert settings.allowance == 2_000
      assert Ruby.status(context.organisation) == :on

      # The box turns it off again.
      session =
        session
        |> save(enabled: false)
        |> assert_has(status(), text: "The settings of Ruby are saved. Ruby is off.")
        |> refute_has(place(), text: "agreed to this place")

      refute on?(session)
      assert Ruby.status(context.organisation) == :off
    end

    test "the allowance and the days are saved, also with Ruby off", context do
      session =
        context.conn
        |> open(context.path)
        |> save(allowance: "12.50", retention_days: "30")

      assert value_of(session, :allowance) == "12.50"
      assert value_of(session, :retention_days) == "30"

      assert %{enabled: false, allowance: 1_250, retention_days: 30} =
               Ruby.settings(context.organisation)

      # An empty allowance takes the amount of the provider again.
      session = save(session, allowance: "")
      assert value_of(session, :allowance) == "20"
    end

    # ADR 0154: fewer days delete the older conversations of each member.
    test "fewer days say how many conversations go, and ask first", context do
      ruby_on!(context.root, context.admin)
      conversation = Ruby.start_conversation!(%{}, context.admin)

      {:ok, _conversation} =
        conversation
        |> Ash.Changeset.for_update(
          :touch,
          %{last_message_at: DateTime.add(DateTime.utc_now(), -40, :day)},
          tenant: context.organisation,
          authorize?: false
        )
        |> Ash.update()

      step = does() |> details("These settings delete conversations")
      days = fn -> Ruby.settings(context.organisation).retention_days end

      session =
        context.conn
        |> open(context.path)
        |> save(retention_days: "60")
        |> refute_has(step)

      assert days.() == 60

      session =
        session
        |> save(retention_days: "30")
        |> assert_has(step, text: "This cannot be undone.")
        |> assert_has(step, text: "deletes 1 conversation of the members of Wattle Creek")

      assert days.() == 60

      session
      |> click(step |> button("Save, and delete 1 conversation"))
      |> loaded()
      |> assert_has(status(), text: "The settings of Ruby are saved.")
      |> refute_has(step)

      assert days.() == 30
    end

    test "the share of one member is empty at first, saved, and counts who used it (ADR 0117)",
         context do
      session = open(context.conn, context.path)
      assert value_of(session, :member_allowance) == ""

      assert description(session, field_of(:member_allowance)) ==
               "Leave it empty to let one member use the whole allowance."

      session =
        session
        |> refute_has(does(), text: "used their share")
        |> save(member_allowance: "2.50")
        |> assert_has(does(), text: "0 members have used their share this month.")

      assert value_of(session, :member_allowance) == "2.50"
      assert Ruby.settings(context.organisation).member_allowance == 250

      session = save(session, member_allowance: "some")

      assert description(session, field_of(:member_allowance)) =~
               "give an amount in US dollars, such as 5 or 0.50"

      assert invalid?(session, :member_allowance)
      assert value_of(session, :member_allowance) == "some"

      # An empty field takes the share away.
      session
      |> save(member_allowance: "")
      |> refute_has(does(), text: "used their share")

      assert Ruby.settings(context.organisation).member_allowance == nil
    end

    test "a value that is none is refused beside its field, and the form keeps it", context do
      session =
        context.conn
        |> open(context.path)
        |> save(enabled: true, allowance: "a lot")

      assert description(session, field_of(:allowance)) =~
               "give an amount in US dollars, such as 20 or 0.50"

      assert invalid?(session, :allowance)
      assert value_of(session, :allowance) == "a lot"
      assert on?(session)

      for days <- ["0", "4000"] do
        session = save(session, allowance: "20", retention_days: days)
        assert invalid?(session, :retention_days)
        assert value_of(session, :retention_days) == days
      end

      assert Ruby.status(context.organisation) == :off
      assert Ash.read!(Ruby.Settings, tenant: context.organisation, authorize?: false) == []
    end

    test "a forged provider is none: the page takes the provider from what it showed", context do
      hidden = provider!(context.root, %{name: "Not offered"})

      context.conn
      |> open(context.path)
      |> unwrap(
        &render_submit(&1, "save", %{
          "ruby" => %{"enabled" => "true", "provider_id" => hidden.id, "retention_days" => "90"}
        })
      )
      |> assert_has(place() |> alert(), text: "Ruby is not on: choose the service first.")

      assert Ruby.status(context.organisation) == :off
    end

    test "the settings page says where Ruby stands, with a link for who can set it", context do
      session = open(context.conn, context.settings_path)
      assert standing(session) == "Off"
      assert href(session, ruby_part() |> link("The settings of Ruby")) == context.path

      turn_on!(context, context.provider)
      assert context.conn |> open(context.settings_path) |> standing() == "On"

      session =
        context.conn
        |> recycle()
        |> sign_in(context.user)
        |> open(context.settings_path)
        |> refute_has(ruby_part() |> link("The settings of Ruby"))

      assert standing(session) == "On"
    end
  end

  describe "a server that offers more than one provider" do
    setup context do
      {:ok, anthropic: offered!(context.root), gateway: gateway!(context.root)}
    end

    test "gives a choice, each with its place, and none is chosen at first", context do
      session = open(context.conn, context.path)
      assert quoted(session) == nil

      for provider <- [context.anthropic, context.gateway] do
        radio = services() |> field(provider.name)
        assert attribute(session, radio, "form") == "ruby-settings"
        refute checked?(session, radio)
        assert description(session, radio) == "Records go to #{Ruby.place(provider)}."
      end

      # With no service, Ruby does not go on.
      session
      |> unwrap(&render_submit(&1, "save", %{"ruby" => %{"enabled" => "true"}}))
      |> assert_has(place() |> alert(), text: "Ruby is not on: choose the service first.")

      assert Ruby.status(context.organisation) == :off
    end

    test "the chosen service is the one that the organisation agrees to", context do
      session =
        context.conn
        |> open(context.path)
        |> choose_and_save(context.gateway)

      assert checked?(session, services() |> field(context.gateway.name))
      refute checked?(session, services() |> field(context.anthropic.name))

      settings = Ruby.settings(context.organisation)
      assert settings.provider_id == context.gateway.id
      assert settings.agreed_destination == "address:https://llm.example.org/v1"
      assert Ruby.status(context.organisation) == :on
    end
  end

  describe "the place of the provider changed" do
    setup context do
      provider = gateway!(context.root)
      first = turn_on!(context, provider)

      {:ok, moved} =
        Ruby.change_provider(provider, %{base_url: "https://elsewhere.example.org/v1"},
          actor: context.root
        )

      {:ok, provider: moved, first: first}
    end

    test "the page says so, shows the new place, and the button agrees", context do
      session =
        context.conn
        |> open(context.path)
        |> assert_has(stopped(), text: "changed where the records go")
        |> assert_has(main(), text: "It is off until a person who can change the settings agrees")
        |> refute_has(place(), text: "agreed to this place")

      assert quoted(session) =~ "elsewhere.example.org"
      # The box says what a member gets: nothing.
      refute on?(session)

      session =
        session
        |> click(place() |> button("Agree, and turn Ruby on"))
        |> loaded()
        |> assert_has(status(), text: "The settings of Ruby are saved. Ruby is on.")
        |> refute_has(stopped())
        |> refute_has(place() |> button("Agree, and turn Ruby on"))
        |> assert_has(place(), text: "agreed to this place")

      assert on?(session)

      settings = Ruby.settings(context.organisation)
      assert settings.agreed_destination == "address:https://elsewhere.example.org/v1"
      assert DateTime.after?(settings.agreed_at, context.first.agreed_at)
      assert Ruby.status(context.organisation) == :on
    end

    test "with a choice of services, the person agrees in the form", context do
      offered!(context.root)

      session =
        context.conn
        |> open(context.path)
        |> assert_has(stopped())
        # The button would agree to a service that the person did not choose.
        |> refute_has(place() |> button("Agree, and turn Ruby on"))

      assert checked?(session, services() |> field(context.provider.name))
      refute on?(session)

      session
      |> save(enabled: true)
      |> refute_has(stopped())

      assert Ruby.settings(context.organisation).agreed_destination ==
               "address:https://elsewhere.example.org/v1"
    end

    test "a person who saves another field agrees to nothing", context do
      session =
        context.conn
        |> open(context.path)
        |> save(allowance: "5")

      refute on?(session)
      settings = Ruby.settings(context.organisation)
      refute settings.enabled
      assert settings.allowance == 500
      assert settings.agreed_destination == context.first.agreed_destination
    end

    test "the settings page says that Ruby is off", context do
      assert context.conn |> open(context.settings_path) |> standing() ==
               RubyWords.state({:stopped, :place})
    end
  end

  describe "the place changes while the page is open" do
    test "nobody agrees to a place that the page did not show", context do
      provider = gateway!(context.root)
      session = open(context.conn, context.path)
      assert quoted(session) =~ "llm.example.org"

      {:ok, _moved} =
        Ruby.change_provider(provider, %{base_url: "https://elsewhere.example.org/v1"},
          actor: context.root
        )

      session =
        session
        |> save(enabled: true)
        |> assert_has(place() |> alert(),
          text: "Ruby is not on: the place of the records is another one now"
        )

      # The page shows the place as it is now, and Ruby is still off.
      assert quoted(session) =~ "elsewhere.example.org"
      assert Ruby.status(context.organisation) == :off

      # The person read it, and saves again.
      session
      |> save(enabled: true)
      |> assert_has(status(), text: "Ruby is on.")

      assert Ruby.settings(context.organisation).agreed_destination ==
               "address:https://elsewhere.example.org/v1"
    end
  end

  describe "the server takes the provider away" do
    test "with no other one, the page has no form", context do
      provider = offered!(context.root)
      turn_on!(context, provider)
      {:ok, _provider} = Ruby.change_provider(provider, %{offered: false}, actor: context.root)

      context.conn
      |> open(context.path)
      |> assert_has(main() |> region("Nothing to turn on") |> alert(),
        text: "it offers no other one"
      )
      |> refute_has(main() |> form(nil))
    end

    test "with another one, the person reads its place and turns Ruby on", context do
      provider = offered!(context.root)
      turn_on!(context, provider)
      :ok = Ruby.remove_provider(provider, actor: context.root)
      other = gateway!(context.root)

      session =
        context.conn
        |> open(context.path)
        |> assert_has(stopped(), text: "does not offer the service")
        |> refute_has(place() |> button("Agree, and turn Ruby on"))

      assert quoted(session) =~ "llm.example.org"
      refute on?(session)

      session
      |> save(enabled: true)
      |> refute_has(stopped())

      settings = Ruby.settings(context.organisation)
      assert settings.provider_id == other.id
      assert Ruby.status(context.organisation) == :on
    end
  end

  describe "the page of a provider, for a root user" do
    test "says how many organisations have Ruby on with it", context do
      provider = offered!(context.root)
      conn = context.conn |> recycle() |> sign_in(context.root)
      records = main() |> region("Where the records go")

      conn
      |> open(~p"/root/ruby/#{provider.id}")
      |> assert_has(records, text: RubyWords.organisations(0))

      turn_on!(context, provider)

      conn
      |> open(~p"/root/ruby/#{provider.id}")
      |> assert_has(records, text: "1 organisation has Ruby on")
      |> assert_has(records, text: "turns Ruby off")

      # A new provider has no organisation, and the page says none.
      conn
      |> open(~p"/root/ruby/new")
      |> refute_has(records, text: "has Ruby on")
      |> refute_has(records, text: "turns Ruby off")
    end
  end
end
