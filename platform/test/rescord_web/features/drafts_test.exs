defmodule RescordWeb.Features.DraftsTest do
  @moduledoc """
  Holds in a real browser that what a person typed survives (issue 48):

    * a lost connection, for a comment (a form of the first render), a
      reason to skip a task (a form in a row of the tasks, which Cinder
      draws after the page joins) and the correction of a journal entry
      (a form in an item of the journal);
    * a live navigation: the page asks first, "Stay on the page" keeps the
      words, and "Leave without sending it" goes;
    * a comment that is sent: the form is empty after it, also when the
      text area keeps the focus (Ctrl+Enter).

  `RescordWeb.ConsistencyTest` holds that each form of each page keeps its
  words on the server. The test creates an organisation, so it does not
  run beside others.
  """

  use RescordWeb.FeatureCase, async: false
  use RescordWeb.Roles, browser: true

  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Journal, Tasks}

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_member, user} = member!(organisation, :administrator, root)
    lists = lists!(organisation, root)
    options = [actor: root, tenant: organisation]
    biscuit = resident!(lists, options)

    Journal.write_entry!(
      %{resident_id: biscuit.id, kind: :general, note: "Ate all her hay."},
      options
    )

    today = Date.to_iso8601(Accounts.today(organisation))
    {:ok, due_at} = Accounts.local_instant(organisation, "#{today}T23:30")

    Tasks.plan_task!(
      %{
        title: "Weigh Biscuit",
        due_at: due_at,
        resident_ids: [biscuit.id]
      },
      options
    )

    flush_emails()
    home = "/o/#{organisation.short_name}"

    {:ok,
     address: to_string(user.email),
     home: home,
     resident: "#{home}/residents/#{biscuit.id}",
     journal: "#{home}/residents/#{biscuit.id}/journal",
     tasks: "#{home}/tasks"}
  end

  # The connection drops and comes back, as on a phone with a weak signal.
  # The page joins its view again: the join count of the main view grows.
  @reconnect """
  new Promise((done) => {
    const main = window.liveSocket.main;
    const joins = main.joinCount;
    window.liveSocket.disconnect(() => {
      window.liveSocket.connect();
      const wait = setInterval(() => {
        if (window.liveSocket.main.joinCount > joins && window.liveSocket.main.isConnected()) {
          clearInterval(wait);
          done(true);
        }
      }, 20);
    });
  })
  """

  defp reconnect(session) do
    session
    |> evaluate(@reconnect, &assert(&1 == true))
    |> assert_connected()
  end

  defp value_of(session, selector, expected) do
    evaluate(session, "document.querySelector('#{selector}').value", fn value ->
      assert value == expected
    end)
  end

  test "the words of a comment, a reason and a correction survive a lost connection",
       %{conn: session, address: address} = context do
    session = sign_in_with_link(session, address)

    session
    |> visit(context.resident)
    |> assert_connected()
    |> fill_in("Write a comment", with: "She limps on the left.")
    |> reconnect()
    |> value_of("#comment-form-comments textarea", "She limps on the left.")
    |> click_button("Write the comment")
    |> assert_has(main() |> article(nil), text: "She limps on the left.")
    |> value_of("#comment-form-comments textarea", "")

    session
    |> visit(context.tasks)
    |> assert_connected()
    |> assert_has("summary", text: "Skip")
    |> click("summary", "Skip")
    |> fill_in("Why you skip Weigh Biscuit", with: "The scales are away.")
    |> reconnect()
    |> value_of("input[name=\"skip[reason]\"]", "The scales are away.")

    session
    |> visit(context.journal)
    |> assert_connected()
    |> click("summary", "Correct this entry")
    |> fill_in("Note", with: "Ate half of her hay.", exact: true)
    |> reconnect()
    |> value_of("details[open] textarea[name=\"entry[note]\"]", "Ate half of her hay.")
  end

  test "the page asks before a person leaves words that they did not send",
       %{conn: session, address: address} = context do
    session
    |> sign_in_with_link(address)
    |> visit(context.resident)
    |> assert_connected()
    |> fill_in("Write a comment", with: "Do not lose me.")
    |> click(main() |> navigation("Breadcrumb") |> link("Residents"))
    |> assert_has("dialog#leave[open]", text: "You have not sent what you typed on this page.")
    |> click_button("Stay on the page")
    |> refute_has("dialog#leave[open]")
    |> value_of("#comment-form-comments textarea", "Do not lose me.")
    |> click(main() |> navigation("Breadcrumb") |> link("Residents"))
    |> click_button("Leave without sending it")
    |> assert_has(main() |> heading(level: 1), text: "Residents")
  end

  test "a comment sent with Ctrl+Enter leaves an empty form",
       %{conn: session, address: address} = context do
    session
    |> sign_in_with_link(address)
    |> visit(context.resident)
    |> assert_connected()
    |> fill_in("Write a comment", with: "Sent from the keyboard.")
    |> press("#comment-form-comments textarea", "Control+Enter")
    |> assert_has(main() |> article(nil), text: "Sent from the keyboard.")
    |> value_of("#comment-form-comments textarea", "")
  end
end
