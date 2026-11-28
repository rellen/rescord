defmodule Rescord.Accounts.KeyboardShortcutsTest do
  @moduledoc """
  Holds the setting of the keyboard shortcuts of a person (issue 40): on by
  default, and each user turns only their own on or off.
  """

  use Rescord.DataCase, async: true

  import Rescord.AccountsFixtures

  alias Rescord.Accounts

  test "is on for a new user, and the user turns it off and on again" do
    user = user!()
    assert user.keyboard_shortcuts?

    assert {:ok, off} = Accounts.set_keyboard_shortcuts(user, false, actor: user)
    refute off.keyboard_shortcuts?
    refute Accounts.user_by_email!(user.email, authorize?: false).keyboard_shortcuts?

    assert {:ok, on} = Accounts.set_keyboard_shortcuts(off, true, actor: off)
    assert on.keyboard_shortcuts?
  end

  test "a user does not change the setting of another, and nobody changes one" do
    user = user!()
    other = user!()

    assert {:error, %Ash.Error.Forbidden{}} =
             Accounts.set_keyboard_shortcuts(other, false, actor: user)

    assert {:error, %Ash.Error.Forbidden{}} = Accounts.set_keyboard_shortcuts(other, false)
    assert Accounts.user_by_email!(other.email, authorize?: false).keyboard_shortcuts?
  end

  test "changes nothing else of the user" do
    user = user!()

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.update(user, %{email: "other@example.org", keyboard_shortcuts?: false},
               action: :set_keyboard_shortcuts,
               actor: user
             )
  end
end
