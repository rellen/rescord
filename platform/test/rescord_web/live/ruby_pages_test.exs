defmodule RescordWeb.RubyPagesTest do
  @moduledoc """
  Holds the pages of the providers of the assistant, for a root user
  (ADR 0069): who opens them, the fields of each service, a refusal beside
  its field, the test of a provider, and that no page and no log holds a
  key (ADR 0068). The tests find what a person finds (ADR 0107).

  One test changes the level of the log, so the tests do not run beside
  others.
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest, only: [render_async: 1, render_async: 2]
  import Rescord.AccountsFixtures
  import Rescord.RubyFixtures

  alias Rescord.Ruby
  alias Rescord.Ruby.{LLM, ScriptedModel}

  @secret "sk-test-a-key-that-no-page-shows"
  @allowance "Allowance of an organisation for a month, in US dollars, to start with"

  setup context do
    root = root!()
    {:ok, root: root, conn: sign_in(context.conn, root)}
  end

  defp open(conn, path), do: conn |> visit(path) |> loaded()
  defp loaded(session), do: unwrap(session, &render_async/1)

  # The whole page as HTML: a key is in no text and in no attribute.
  defp page(session), do: session |> PhoenixTest.Driver.render_html() |> LazyHTML.to_html()

  defp form_part, do: main() |> region("The provider")
  defp service, do: main() |> navigation("Service")
  defp providers, do: main() |> region("Providers")
  defp provider_row(name), do: providers() |> row(~r/^#{name}\b/)
  defp place, do: main() |> region("Where the records go")
  defp problem(session, label), do: description(session, form_part() |> field(label))

  @labels [
    name: "Name",
    model: "Model",
    api_key: "Key",
    base_url: "Address",
    max_output_tokens: "Tokens of one answer, at most",
    default_allowance: @allowance
  ]

  # Fills the form of a provider by its labels, and sends it.
  defp save(session, fields, button) do
    fields
    |> Enum.reduce(session, fn
      {:offered, true}, session -> check(session, "An organisation can choose this provider")
      {key, words}, session -> fill_in(session, Keyword.fetch!(@labels, key), with: words)
    end)
    |> click_button(button)
    |> loaded()
  end

  describe "who opens the pages" do
    test "only a root user", %{conn: conn, root: root} do
      provider = provider!(root)
      paths = [~p"/root/ruby", ~p"/root/ruby/new", ~p"/root/ruby/#{provider.id}"]

      for path <- paths do
        build_conn() |> visit(path) |> assert_path("/")
        build_conn() |> sign_in(user!()) |> visit(path) |> assert_path("/")
        conn |> visit(path) |> assert_path(path)
      end
    end

    test "a path with no provider goes back to the list", %{conn: conn} do
      for id <- [Ecto.UUID.generate(), "not-an-id"] do
        conn |> visit(~p"/root/ruby/#{id}") |> assert_path(~p"/root/ruby")
      end
    end
  end

  describe "the list" do
    test "of a new server gives the steps, and the root page says so", %{conn: conn} do
      session =
        conn
        |> open(~p"/root/ruby")
        |> assert_has(providers(),
          text: "This server has no provider yet, so no organisation sees Ruby."
        )
        |> refute_has(providers() |> table(nil))

      assert href(session, providers() |> link("Add a provider")) == "/root/ruby/new"

      session =
        conn
        |> open(~p"/root")
        |> assert_has(main(), text: "no provider yet")

      assert href(session, main() |> link("Ruby, the assistant")) == "/root/ruby"
    end

    test "has a row for each provider, with no key", %{conn: conn, root: root} do
      provider = provider!(root, %{api_key: @secret})
      provider!(root, %{name: "The shed server", kind: :ollama, model: "a-model", api_key: nil})
      set_on = RescordWeb.RubyWords.day(provider.key_set_at)

      session =
        conn
        |> open(~p"/root/ruby")
        |> assert_has(provider_row("Anthropic"),
          text: "claude-opus-5-5 Ends in hows, set on #{set_on} Not tested No"
        )
        |> assert_has(provider_row("The shed server"), text: "Takes no key")

      assert href(session, provider_row("Anthropic") |> link("Anthropic")) ==
               "/root/ruby/#{provider.id}"

      refute page(session) =~ @secret

      conn |> open(~p"/root") |> assert_has(main(), text: "2 providers, 0 offered")
    end
  end

  describe "a new provider" do
    test "has the fields of its service", %{conn: conn} do
      session = open(conn, ~p"/root/ruby/new")
      assert attribute(session, service() |> link("Anthropic"), "aria-current") == "true"
      assert value(session, form_part() |> field("Model")) == "claude-opus-5-5"
      assert attribute(session, form_part() |> field("Key"), "type") == "password"
      assert attribute(session, form_part() |> field("Key"), "autocomplete") == "new-password"

      session
      |> assert_has(form_part() |> field("Effort"))
      |> refute_has(form_part() |> field("Address"))
      |> refute_has(form_part() |> field("Region"))
      |> refute_has(form_part() |> field("An organisation can choose this provider"))
      |> assert_has(place(), text: "Anthropic, in the United States")

      conn
      |> open(~p"/root/ruby/new?kind=bedrock")
      |> assert_has(form_part() |> field("Region"))
      |> refute_has(form_part() |> field("Address"))

      session = open(conn, ~p"/root/ruby/new?kind=ollama")
      assert attribute(session, service() |> link("Ollama"), "aria-current") == "true"
      assert value(session, form_part() |> field("Address")) == "http://localhost:11434/v1"
      assert value(session, form_part() |> field("Tokens of one request, at most")) == "32000"

      session
      |> refute_has(form_part() |> field("Key"))
      |> refute_has(form_part() |> field("Effort"))
      |> assert_has(place(), text: "this server")

      conn
      |> open(~p"/root/ruby/new?kind=openai_compatible")
      |> assert_has(form_part() |> field("Address"))
      |> assert_has(form_part() |> field("Key"))
      |> assert_has(form_part() |> field("Price of a million tokens that go in, in US dollars"))

      # A kind that Rescord does not have is the first one.
      session = open(conn, ~p"/root/ruby/new?kind=another")
      assert attribute(session, service() |> link("Anthropic"), "aria-current") == "true"
    end

    test "a link changes the service, with no reload", %{conn: conn} do
      conn
      |> open(~p"/root/ruby/new")
      |> click(service() |> link("Ollama"))
      |> assert_path(~p"/root/ruby/new", query_params: %{kind: "ollama"})
      |> refute_has(form_part() |> field("Key"))
    end

    test "is added with its key, and no page shows the key", %{conn: conn, root: root} do
      session =
        conn
        |> open(~p"/root/ruby/new")
        |> save([name: "Anthropic", api_key: @secret], "Add the provider")
        |> assert_has(status(), text: "Anthropic is added.")
        |> assert_has(form_part(), text: "The key ends in hows and was set on")

      assert value(session, form_part() |> field("Key")) == ""
      refute page(session) =~ @secret

      assert [provider] = Ruby.providers!(actor: root)
      assert provider.kind == :anthropic
      assert provider.default_allowance == 2_000
      assert {:ok, %{api_key: @secret}} = LLM.profile_of(provider)
    end

    test "a refusal is beside its field, and the key does not come back", %{
      conn: conn,
      root: root
    } do
      session =
        conn
        |> open(~p"/root/ruby/new?kind=openai_compatible")
        |> save(
          [
            name: "The gateway of the network",
            base_url: "http://llm.example.org/v1",
            model: "a-model",
            api_key: @secret
          ],
          "Add the provider"
        )
        |> assert_has(place(), text: "the model at the address llm.example.org")

      assert attribute(session, form_part() |> field("Address"), "aria-invalid") == "true"

      assert problem(session, "Address") =~
               "a key goes only to an address that starts with https://"

      # What the person typed stays, but the key.
      assert value(session, form_part() |> field("Name")) == "The gateway of the network"
      assert value(session, form_part() |> field("Key")) == ""
      assert problem(session, "Key") =~ "Type it again"
      refute page(session) =~ @secret
      assert Ruby.providers!(actor: root) == []
    end

    test "a hosted service needs a key, and an amount is an amount", %{conn: conn} do
      session =
        conn
        |> open(~p"/root/ruby/new")
        |> save([name: "Anthropic"], "Add the provider")

      assert problem(session, "Key") =~ "this service needs a key"

      session =
        save(
          session,
          [name: "", api_key: @secret, default_allowance: "a lot"],
          "Add the provider"
        )

      assert problem(session, @allowance) =~ "give an amount in US dollars"
      # The part with the limits is open, so that the words are in view.
      assert open?(session, form_part() |> details("Limits and prices"))

      session =
        save(
          session,
          [name: "", api_key: @secret, max_output_tokens: "100", default_allowance: "12.50"],
          "Add the provider"
        )

      assert problem(session, "Name") =~ "give the provider a name"
      assert problem(session, "Tokens of one answer, at most") =~ "from 256 to 32,000"
    end
  end

  describe "one provider" do
    setup %{root: root} do
      %{provider: provider!(root, %{api_key: @secret})}
    end

    defp test_part, do: main() |> region("Test")

    test "shows its fields, the place of its records, and no key",
         %{conn: conn, provider: provider} do
      session =
        conn
        |> open(~p"/root/ruby/#{provider.id}")
        |> assert_has(main() |> heading(level: 1), text: "Anthropic")
        |> assert_has(place(), text: "Records go to Anthropic, in the United States")
        |> assert_has(test_part(), text: "Nobody tested this provider with its key yet.")
        |> assert_has(form_part(), text: "Rescord knows the prices of this model.")
        |> refute_has(form_part() |> field("Price of a million tokens that go in, in US dollars"))

      assert value(session, form_part() |> field("Model")) == "claude-opus-5-5"
      assert value(session, form_part() |> field(@allowance)) == "20"
      assert value(session, form_part() |> field("Key")) == ""
      refute checked?(session, form_part() |> field("An organisation can choose this provider"))
      refute page(session) =~ @secret
    end

    test "a change with an empty key field keeps the key",
         %{conn: conn, root: root, provider: provider} do
      session =
        conn
        |> open(~p"/root/ruby/#{provider.id}")
        |> save(
          [
            name: "Sonnet, for a trial",
            model: "claude-sonnet-5-5",
            offered: true,
            default_allowance: "12.50"
          ],
          "Save the provider"
        )
        |> assert_has(status(), text: "Sonnet, for a trial is saved.")

      assert checked?(session, form_part() |> field("An organisation can choose this provider"))

      assert [changed] = Ruby.providers!(actor: root)
      assert changed.model == "claude-sonnet-5-5"
      assert changed.offered
      assert changed.default_allowance == 1_250
      assert changed.key_set_at == provider.key_set_at
      assert {:ok, %{api_key: @secret}} = LLM.profile_of(changed)
    end

    test "a key that is typed takes the place of the old one",
         %{conn: conn, root: root, provider: provider} do
      session =
        conn
        |> open(~p"/root/ruby/#{provider.id}")
        |> save([api_key: "sk-test-the-next-key-9z9z"], "Save the provider")
        |> assert_has(form_part(), text: "The key ends in 9z9z")

      refute page(session) =~ "sk-test-the-next-key-9z9z"
      assert [changed] = Ruby.providers!(actor: root)
      assert {:ok, %{api_key: "sk-test-the-next-key-9z9z"}} = LLM.profile_of(changed)
    end

    test "a refused field saves nothing, also not the key that came with it",
         %{conn: conn, root: root, provider: provider} do
      session =
        conn
        |> open(~p"/root/ruby/#{provider.id}")
        |> save([model: "", api_key: "sk-test-the-next-key-9z9z"], "Save the provider")

      assert problem(session, "Model") =~ "name the model"
      assert problem(session, "Key") =~ "Type it again"
      refute page(session) =~ "sk-test-the-next-key-9z9z"

      assert [same] = Ruby.providers!(actor: root)
      assert same.key_set_at == provider.key_set_at
      assert {:ok, %{api_key: @secret}} = LLM.profile_of(same)
    end

    test "the test says that the provider answered", %{conn: conn, provider: provider} do
      ScriptedModel.script([{:text, "pong"}])

      session =
        conn
        |> open(~p"/root/ruby/#{provider.id}")
        |> click(test_part() |> button("Test"))
        # The first use of the model catalogue takes some seconds.
        |> unwrap(&render_async(&1, 20_000))
        |> assert_has(test_part() |> status(), text: "The provider answered, on")

      assert attribute(session, test_part() |> button("Test"), "disabled") == nil
      refute page(session) =~ @secret
      assert [%{opts: opts}] = ScriptedModel.requests()
      assert opts[:api_key] == @secret
    end

    test "the test says why it failed, and what to do", %{conn: conn, provider: provider} do
      ScriptedModel.script([{:error, %{status: 401, reason: "invalid x-api-key"}}])

      session =
        conn
        |> open(~p"/root/ruby/#{provider.id}")
        |> click(test_part() |> button("Test"))
        # The first use of the model catalogue takes some seconds.
        |> unwrap(&render_async(&1, 20_000))
        |> assert_has(test_part() |> alert(), text: "the service refused the key")

      refute page(session) =~ "invalid x-api-key"

      # The list says it too.
      conn
      |> open(~p"/root/ruby")
      |> assert_has(provider_row("Anthropic"), state: "alert", text: "Failed")
    end

    test "is removed, and the root page counts it no more",
         %{conn: conn, root: root, provider: provider} do
      conn
      |> open(~p"/root/ruby/#{provider.id}")
      |> click(
        main()
        |> region("Remove")
        |> details("Remove this provider")
        |> button("Remove Anthropic")
      )
      |> loaded()
      |> assert_has(status(), text: "Anthropic is removed, and Rescord deleted its key.")
      |> assert_has(providers(), text: "This server has no provider yet")

      assert Ruby.providers!(actor: root) == []
    end
  end

  describe "the log" do
    setup do
      level = Logger.level()
      on_exit(fn -> Logger.configure(level: level) end)
    end

    test "of a form with a key holds no key", %{conn: conn, root: root} do
      provider = provider!(root)
      session = open(conn, ~p"/root/ruby/#{provider.id}")

      log =
        capture_log(fn ->
          Logger.configure(level: :debug)
          save(session, [api_key: @secret], "Save the provider")
          Logger.configure(level: :warning)
        end)

      # The log did hold the event of the form, so the test looked at something.
      assert log =~ ~s(HANDLE EVENT "save")
      assert log =~ "[FILTERED]"
      refute log =~ @secret
    end
  end
end
