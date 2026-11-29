defmodule Rescord.SavedViewsTest do
  @moduledoc """
  Holds the saved view of a list (issue 49, ADR 0137): a member keeps one
  view for each list, with only the names of the address that the list
  allows, and reads and forgets only their own. The erasure of a member is
  in `Rescord.Privacy.ErasureTest`.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures

  alias Rescord.Accounts
  alias Rescord.Accounts.SavedView

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    {reader_record, reader} = member!(organisation, :member, administrator)
    admin = [actor: administrator, tenant: organisation]
    {:ok, no_power} = Accounts.define_role(%{name: "Reader", powers: []}, admin)
    {:ok, _} = Accounts.set_member_role(reader_record, no_power.id, admin)

    {:ok,
     organisation: organisation,
     root: root,
     admin: admin,
     options: [actor: member, tenant: organisation],
     reader: [actor: reader, tenant: organisation]}
  end

  describe "saving a view" do
    test "keeps only the names of the list, each with a value", context do
      params = %{
        "who" => "mine",
        "state" => "done",
        "search" => "",
        "page" => "3",
        "day" => "2026-11-29",
        "view" => "all",
        "species_id" => "x"
      }

      view = Accounts.save_view!(:tasks, params, context.options)

      assert view.params == %{"who" => "mine", "state" => "done"}
      assert {:ok, %{id: id}} = Accounts.saved_view(:tasks, context.options)
      assert id == view.id
      assert {:ok, nil} = Accounts.saved_view(:residents, context.options)
    end

    test "replaces the view of the same list, and keeps one row", context do
      first = Accounts.save_view!(:residents, %{"sex" => "female"}, context.options)
      second = Accounts.save_view!(:residents, %{"status" => "active"}, context.options)

      assert second.id == first.id
      assert second.params == %{"status" => "active"}

      assert [_one] =
               Ash.read!(SavedView, tenant: context.organisation, authorize?: false)
    end

    test "is open to each role, one with no power too", context do
      assert Accounts.save_view!(:tasks, %{"who" => "mine"}, context.reader)
      assert {:ok, %{params: %{"who" => "mine"}}} = Accounts.saved_view(:tasks, context.reader)
    end

    test "refuses more than 20 names, or a value of more than 200 characters", context do
      many = Map.new(1..21, &{"name#{&1}", "x"})

      assert {:error, %Ash.Error.Invalid{} = error} =
               Accounts.save_view(:tasks, many, context.options)

      assert Exception.message(error) =~ "at most 20 names"

      assert {:error, %Ash.Error.Invalid{} = error} =
               Accounts.save_view(
                 :tasks,
                 %{"search" => String.duplicate("a", 201)},
                 context.options
               )

      assert Exception.message(error) =~ "at most 200 characters"
    end

    test "refuses a list that has no view", context do
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.save_view(:journal, %{"search" => "hay"}, context.options)
    end

    test "is refused with no person", context do
      assert {:error, %Ash.Error.Forbidden{}} =
               Accounts.save_view(:tasks, %{"who" => "mine"}, tenant: context.organisation)
    end
  end

  describe "the views of others" do
    test "a person reads and forgets only their own, a root user too", context do
      own = Accounts.save_view!(:tasks, %{"who" => "mine"}, context.options)
      Accounts.save_view!(:tasks, %{"state" => "done"}, context.admin)

      assert [%{id: id}] = Ash.read!(SavedView, context.options)
      assert id == own.id
      assert {:ok, %{params: %{"state" => "done"}}} = Accounts.saved_view(:tasks, context.admin)

      root = [actor: context.root, tenant: context.organisation]
      assert {:ok, nil} = Accounts.saved_view(:tasks, root)
      assert {:error, %Ash.Error.Forbidden{}} = Accounts.forget_view(own, root)
      assert {:error, %Ash.Error.Forbidden{}} = Accounts.forget_view(own, context.admin)

      assert :ok = Accounts.forget_view(own, context.options)
      assert {:ok, nil} = Accounts.saved_view(:tasks, context.options)
      assert {:ok, %{}} = Accounts.saved_view(:tasks, context.admin)
    end
  end
end
