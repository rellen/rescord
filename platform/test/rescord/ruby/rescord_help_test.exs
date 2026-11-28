defmodule Rescord.Ruby.RescordHelpTest do
  @moduledoc """
  Holds the tool `rescord_help` of Ruby (ADR 0069, job 10) through the loop
  of `AshAi`, as a reply runs it: the help of a topic, its page as a
  reference that the page of Ruby links, and whether the role of the
  member has each power of the steps. A wrong topic gets words, and a
  person who is no member gets nothing.

  The model answers from a script. No test calls a provider.

  The test creates an organisation, so it does not run beside others.
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.RubyFixtures

  alias Rescord.Accounts
  alias Rescord.Ruby
  alias Rescord.Ruby.{Help, ScriptedModel, Steps, Toolbox}
  alias Rescord.Ruby.Digests.RescordHelp
  alias Rescord.Ruby.LLM.Client

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    admin = [actor: administrator, tenant: organisation]
    {:ok, carer} = Accounts.define_role(%{name: "Carer", powers: [:journal]}, admin)
    {ana_member, ana} = member!(organisation, :member, administrator)
    {:ok, _member} = Accounts.set_member_role(ana_member, carer.id, admin)
    {:ok, profile} = Ruby.LLM.profile_of(provider!(root))

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     ana: ana,
     profile: profile}
  end

  # One call of the tool as the loop makes it, and the text that the model reads.
  defp call(context, user, arguments) do
    ScriptedModel.script([{:tool, "rescord_help", arguments}, {:text, "Read."}])

    assert {:ok, %{final_text: "Read."}} =
             AshAi.ToolLoop.run(
               [ReqLLM.Context.user("A question")],
               Toolbox.options(user, context.organisation, context.profile)
             )

    Client.take_requests()
    [_question, answer] = ScriptedModel.requests()
    %{role: :tool, content: [%{type: :text, text: text}]} = List.last(answer.messages)
    text
  end

  test "gives the help of a topic, its page, and the powers of the role", context do
    {:ok, journal} = Help.text("journal")
    result = context |> call(context.ana, %{"topic" => "journal"}) |> Jason.decode!()

    assert result["help"] == journal.words
    assert result["page"] == %{"ref" => "page:journal", "label" => journal.title}
    assert result["your_role_text"] == "Carer"

    has = Map.new(result["powers_needed"], &{&1["power"], &1["your_role_has_it"]})
    assert has["journal"] == true
    assert has["correct_journal"] == false

    # The page of Ruby links the reference to the page of the topic.
    assert %{"refs" => [%{"ref" => "page:journal"}]} =
             Steps.outline("rescord_help", {:ok, Jason.encode!(result)})

    assert RescordWeb.RubyMarkdown.path("page:journal", context.organisation) ==
             "/o/#{context.organisation.short_name}/#{journal.page}"

    assert RescordWeb.RubyMarkdown.path("page:no-such-topic", context.organisation) == nil
  end

  test "an administrator has each power of the steps", context do
    result = context |> call(context.administrator, %{"topic" => "journal"}) |> Jason.decode!()
    assert Enum.all?(result["powers_needed"], & &1["your_role_has_it"])
  end

  test "answers a topic that is not there in words", context do
    text = call(context, context.ana, %{"topic" => "flying"})
    assert text =~ "topic: give one of"
    assert text =~ "journal"
  end

  test "is no tool of a person who is no member", context do
    for user <- [context.root, user!()] do
      names =
        for {%ReqLLM.Tool{name: name}, _run} <-
              Toolbox.options(user, context.organisation, context.profile)[:extra_tools],
            do: name

      refute "rescord_help" in names

      assert RescordHelp.run(%{"topic" => "journal"}, %{actor: user, tenant: context.organisation}) ==
               {:error, "forbidden"}
    end
  end
end
