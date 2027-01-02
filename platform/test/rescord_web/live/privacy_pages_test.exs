defmodule RescordWeb.PrivacyPagesTest do
  @moduledoc """
  Holds the pages of privacy (ADR 0105): a member asks for the erasure of
  their data, an administrator records a request, erases from it, extends
  or refuses one, and keeps the settings; a member sees only their own
  requests; only a root user erases an administrator. The tests find what
  a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest, only: [render_async: 1]
  import Rescord.AccountsFixtures
  import Rescord.StorageFixtures

  alias Rescord.{Accounts, Privacy}

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    disk_store!(tmp_dir)
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {member_row, member} = member!(organisation, :member, administrator)
    send_invitations()

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     member: member,
     member_row: member_row,
     path: ~p"/o/#{organisation.short_name}/privacy"}
  end

  defp open(conn, user, path), do: conn |> sign_in(user) |> visit(path) |> loaded()
  defp loaded(session), do: unwrap(session, &render_async/1)

  defp part(name), do: main() |> region(name)
  defp ask, do: "Ask Wattle Creek to erase my data"
  defp typed_address, do: "Type the email address of the person whose data you erase"
  defp today(context), do: Date.to_iso8601(Accounts.today(context.organisation))

  # Fills the fields of a part of the page by their labels, and sends it.
  defp send_in(session, name, fields, button) do
    session
    |> within(part(name), fn form ->
      fields
      |> Enum.reduce(form, fn {label, words}, form -> fill_in(form, label, with: words) end)
      |> click_button(button)
    end)
    |> loaded()
  end

  test "a member asks for the erasure of their data, and sees only their own requests", context do
    context.conn
    |> open(context.member, context.path)
    |> refute_has(part("Your data") |> table(nil))
    |> refute_has(part("Requests that wait"))
    |> refute_has(part("Record a request"))
    |> click(part("Your data") |> details(ask()) |> button(ask()))
    |> assert_has(part("Your data") |> table(nil), text: "Waits")
    |> refute_has(part("Your data") |> details(ask()))

    {:ok, [request]} = Privacy.requests(tenant: context.organisation, authorize?: false)
    assert request.user_id == context.member.id
    assert request.how_received == :own_page
    assert request.due_on == Date.shift(Accounts.today(context.organisation), month: 1)
  end

  test "an administrator records a request, and erases from it", context do
    email = to_string(context.member.email)
    erase = part("Erase")

    session =
      context.conn
      |> open(context.administrator, context.path <> "?member=#{context.member_row.id}")
      |> assert_has(part("Requests that wait"), text: "No request waits.")

    assert value(session, part("Record a request") |> field("Whose data")) =~ email

    session
    |> within(part("Record a request"), fn form ->
      form
      |> select("How it came", option: "By email")
      |> fill_in("How you checked who asked", with: "Answered from the address of the account")
      |> fill_in("The day it came", with: today(context))
      |> click_button("Record the request")
    end)
    |> loaded()
    |> assert_has(main() |> heading(level: 1), text: "A request to erase data")
    |> assert_has(erase |> heading(level: 3), text: "What goes")
    |> assert_has(erase, text: "No money record needs their email.")
    # The box must be ticked.
    |> within(erase, &click_button(&1, "Erase the data of #{email}"))
    |> assert_has(main() |> alert(), text: "Tick the box")
    # And the address is the one of the person.
    |> within(erase, fn form ->
      form
      |> check("I understand that an erasure cannot be undone")
      |> fill_in(typed_address(), with: to_string(context.administrator.email))
      |> click_button("Erase the data of #{email}")
    end)
    |> assert_has(main() |> alert(), text: "is not the one of this person")
    |> within(erase, fn form ->
      form
      |> choose("Delete their comments")
      |> check("I understand that an erasure cannot be undone")
      |> fill_in(typed_address(), with: " #{String.upcase(email)} ")
      |> click_button("Erase the data of #{email}")
    end)
    |> loaded()
    |> assert_has(main(), text: "Former member 1")
    |> refute_has(erase |> form(nil))

    assert Accounts.labels(actor: context.administrator, tenant: context.organisation)[
             context.member.id
           ] == "Former member 1"
  end

  test "an administrator extends and refuses a request", context do
    {:ok, request} =
      Privacy.record_request(
        %{member_id: context.member_row.id, how_received: :letter, identity: "Signed letter"},
        actor: context.administrator,
        tenant: context.organisation
      )

    extend = fn months ->
      [
        {"The new day it is due", Date.to_iso8601(Date.shift(request.due_on, month: months))},
        {"Why", "Many requests"},
        {"The day you told the person", today(context)}
      ]
    end

    context.conn
    |> open(context.administrator, context.path <> "/#{request.id}")
    |> send_in("Extend", extend.(3), "Extend the request")
    |> assert_has(main() |> alert(), text: "more than two months")
    |> send_in("Extend", extend.(1), "Extend the request")
    |> assert_has(main() |> definition("Extended, because"), text: "Many requests")
    |> send_in("Refuse", [{"Why you refuse", "Manifestly unfounded"}], "Refuse the request")
    |> assert_has(main() |> definition("State"), text: "Refused")
    |> refute_has(part("Erase") |> form(nil))
  end

  test "only a root user erases an administrator", context do
    {admin_row, _other} = member!(context.organisation, :administrator, context.root)

    {:ok, request} =
      Privacy.record_request(
        %{member_id: admin_row.id, how_received: :email, identity: "By email"},
        actor: context.administrator,
        tenant: context.organisation
      )

    path = context.path <> "/#{request.id}"

    context.conn
    |> open(context.administrator, path)
    |> assert_has(main(), text: "Only a root user erases")
    |> refute_has(main() |> button(~r"^Erase the data"))

    context.conn
    |> open(context.root, path)
    |> assert_has(part("Erase") |> button(~r"^Erase the data"))
  end

  test "an administrator saves the settings of privacy", context do
    context.conn
    |> open(context.administrator, context.path)
    |> send_in(
      "Settings of privacy",
      [
        {"Years that the money records keep the email of an erased person", "5"},
        {"Years that a closed request stays, as the proof of what was done", "3"},
        {"Who answers about privacy", "Jo"},
        {"Where a person writes about privacy", "privacy@example.org"},
        {"The authority that a person can complain to", "OAIC"}
      ],
      "Save the settings"
    )
    |> assert_has(status(), text: "The settings of privacy are saved.")

    assert Privacy.settings(context.organisation).money_years == 5
  end

  # ADR 0154: one field pseudonymised each person who had left, with no word.
  test "settings that erase people say who, and ask first", context do
    {gone_row, gone} = member!(context.organisation, :member, context.root)
    :ok = Accounts.remove_member(gone_row, actor: context.root, tenant: context.organisation)
    left_ago!(context.organisation, gone_row, 100)

    months = "Months after which a former member is pseudonymised with no request (empty: never)"
    step = part("Settings of privacy") |> details("These settings erase data")
    saved = fn -> Privacy.settings(context.organisation).pseudonymise_after_months end

    # Nobody left so long ago: nothing to ask.
    session =
      context.conn
      |> open(context.administrator, context.path)
      |> send_in("Settings of privacy", [{months, "12"}], "Save the settings")
      |> assert_has(status(), text: "The settings of privacy are saved.")
      |> refute_has(step)

    assert saved.() == 12

    session =
      session
      |> send_in("Settings of privacy", [{months, "2"}], "Save the settings")
      |> assert_has(step, text: "This cannot be undone.")
      |> assert_has(step,
        text: "replaces the name of 1 former member who left more than 2 months ago"
      )
      |> assert_has(step, text: to_string(gone.email))

    assert saved.() == 12

    # More people by then: the page asks again.
    {more_row, _more} = member!(context.organisation, :member, context.root)
    :ok = Accounts.remove_member(more_row, actor: context.root, tenant: context.organisation)
    left_ago!(context.organisation, more_row, 90)

    session =
      session
      |> click(step |> button("Save, and pseudonymise 1 former member"))
      |> loaded()
      |> assert_has(step, text: "replaces the name of 2 former members")

    assert saved.() == 12

    session
    |> click(step |> button("Save, and pseudonymise 2 former members"))
    |> loaded()
    |> assert_has(status(), text: "The settings of privacy are saved.")
    |> refute_has(step)

    assert saved.() == 2
    assert %{pseudonymised: 2} = Privacy.daily(context.organisation)
  end

  test "the members page links each member to a request to erase, for an administrator",
       context do
    members = ~p"/o/#{context.organisation.short_name}/members"
    erase = main() |> link("Erase on request the data of #{context.member.email}")

    session = open(context.conn, context.administrator, members)
    assert href(session, erase) == context.path <> "?member=#{context.member_row.id}"

    context.conn
    |> open(context.member, members)
    |> refute_has(main() |> link(~r/^Erase on request/))
  end
end
