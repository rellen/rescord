defmodule RescordWeb.RootPrivacyPagesTest do
  @moduledoc """
  Holds the page where a root user erases an account (ADR 0105 and ADR
  0154): the page finds the account and shows whose it is before it has a
  form that erases, the root user types the address again, and the flash
  names the account. The tests find what a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Rescord.AccountsFixtures
  import Rescord.StorageFixtures

  alias Rescord.Accounts

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir, conn: conn} do
    disk_store!(tmp_dir)
    root = root!()
    creek = organisation!(root, "Wattle Creek")
    hill = organisation!(root, "Banksia Hill")

    {_, _} = member!(creek, :administrator, root)
    {_, kim} = member!(creek, :member, root, "kim@example.org")
    {left, _} = member!(hill, :member, root, "kim@example.org")
    :ok = Accounts.remove_member(left, actor: root, tenant: hill)

    {:ok,
     root: root,
     creek: creek,
     kim: kim,
     session: conn |> sign_in(root) |> visit(~p"/root/privacy")}
  end

  defp find(session, email) do
    within(session, main() |> region("Erase an account on request"), fn part ->
      part
      |> fill_in("The email address of the account", with: email)
      |> click_button("Find the account")
    end)
  end

  defp account, do: main() |> region(~r/^The account of/)
  defp email(user), do: Ash.get!(Accounts.User, user.id, authorize?: false).email

  # Fills the form of the erasure, and sends it.
  defp erase(session, typed, sure? \\ true) do
    within(session, account(), fn part ->
      part = fill_in(part, "How you checked who asked", with: "Answered from the address")

      part =
        if sure?, do: check(part, "I understand that an erasure cannot be undone"), else: part

      part
      |> fill_in("Type the email address of the account that you erase", with: typed)
      |> click_button("Erase the account of kim@example.org")
    end)
  end

  test "shows whose account it is before it can erase it", context do
    context.session
    |> refute_has(main() |> button(~r/^Erase the account/))
    |> find("  KIM@example.org ")
    |> assert_has(main() |> heading("The account of kim@example.org", level: 2))
    |> assert_has(account() |> definition("Wattle Creek"), text: "Member")
    |> assert_has(account() |> definition("Banksia Hill"), text: "Member, until they left")
    |> assert_has(account() |> details("Erase the account of kim@example.org"),
      text: "This cannot be undone."
    )
  end

  test "finds no account for an address that none has, and refuses a root user", context do
    context.session
    |> find("nobody@example.org")
    |> assert_has(main() |> alert(), text: "No account has that email address")
    |> refute_has(account())
    |> find(to_string(context.root.email))
    |> assert_has(main() |> alert(), text: "A root user is never erased")
    |> refute_has(account())
  end

  test "erases nothing with another address, or with no tick", context do
    session = find(context.session, "kim@example.org")

    session
    |> erase("kim@example.org", false)
    |> assert_has(main() |> alert(), text: "Tick the box")

    session
    |> erase("kin@example.org")
    |> assert_has(main() |> alert(), text: "is not the one of this account")

    assert to_string(email(context.kim)) == "kim@example.org"
  end

  test "erases the account in each organisation, and says whose", context do
    context.session
    |> find("kim@example.org")
    |> erase("Kim@example.org")
    |> assert_has(status(), text: "The account of kim@example.org is erased.")
    |> refute_has(account())

    assert is_nil(email(context.kim))

    assert Accounts.labels(actor: context.root, tenant: context.creek)[context.kim.id] ==
             "Former member 1"
  end
end
