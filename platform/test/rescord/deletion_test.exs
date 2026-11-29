defmodule Rescord.DeletionTest do
  @moduledoc """
  Holds the deletion of an organisation (issue 50, ADR 0138):

    * each table of the schema `public` is in `shared_tables/0` or in
      `other_tables/0`, so a new shared table needs a decision;
    * the dry run changes nothing, prints counts and no name of a person
      or a resident, and ends with a code that changes with the data;
    * the command is refused to an address that is no root user.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import ExUnit.CaptureIO
  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures
  import Rescord.StorageFixtures

  alias Rescord.{Deletion, Photos, Release, Repo, Storage}

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    disk_store!(tmp_dir)
    root = root!("root-#{System.unique_integer([:positive])}@example.org")
    wattle = organisation!(root, "Wattle Creek")
    {_, admin} = member!(wattle, :administrator, root, "kim@example.org")
    options = [actor: admin, tenant: wattle]
    biscuit = resident!(lists!(wattle, root), options)

    photo =
      Photos.add_photo!(
        %{resident_id: biscuit.id, content: photo(), caption: "Biscuit on the sofa"},
        options
      )

    {:ok, root: root, wattle: wattle, admin: admin, options: options, photo: photo}
  end

  defp tables do
    %{rows: rows} =
      Repo.query!("""
      SELECT table_name FROM information_schema.tables
      WHERE table_schema = 'public' AND table_type = 'BASE TABLE'
      """)

    rows |> List.flatten() |> MapSet.new()
  end

  describe "the guard of the shared tables" do
    test "holds each table of the database to one of the two lists" do
      shared = Deletion.shared_tables() |> Map.keys() |> MapSet.new()
      other = Deletion.other_tables() |> Map.keys() |> MapSet.new()

      assert MapSet.disjoint?(shared, other)

      unknown = MapSet.difference(tables(), MapSet.union(shared, other))

      assert MapSet.size(unknown) == 0, """
      These tables of the database are in neither list of Rescord.Deletion:
      #{Enum.join(unknown, ", ")}

      Add each one to shared_tables/0, with how the deletion of an
      organisation takes its rows, or to other_tables/0, with why it holds
      no row of an organisation.
      """

      assert MapSet.subset?(MapSet.union(shared, other), tables())
    end

    test "gives each table its words" do
      for {table, words} <- Map.merge(Deletion.shared_tables(), Deletion.other_tables()) do
        assert words =~ ~r/\A[A-Z].*\.\z/s, "the words of #{table} are no sentence"
      end
    end
  end

  describe "the dry run" do
    test "prints the counts and the code, and changes nothing", context do
      before = tables_rows(context.wattle)

      output =
        capture_io(fn ->
          assert :ok =
                   Release.delete_organisation(context.wattle.short_name,
                     as: to_string(context.root.email)
                   )
        end)

      assert output =~ "The organisation Wattle Creek (#{context.wattle.short_name})"
      assert output =~ "  residents: 1 row\n"
      assert output =~ ~r/  \d+ other tables with no row\n/
      assert output =~ "Members: 1 now, and 0 former."
      assert output =~ "a member of no other organisation and no root user: 1.\n"
      assert output =~ "  organisations: 1 row goes"
      assert output =~ ~r/Files in the store under #{context.wattle.id}\/: 3 files/
      assert output =~ "What stays in the backups:"
      assert output =~ "What Rescord cannot reach:"
      assert [_, code] = Regex.run(~r/The code of this dry run: ([0-9a-f]{8})/, output)
      assert output =~ "This was a dry run: nothing changed."
      assert output =~ "--delete #{code}"

      # Counts, and no name of a person or a resident.
      refute output =~ "Biscuit"
      refute output =~ "kim@example.org"

      assert tables_rows(context.wattle) == before
      assert {:ok, _} = Storage.get(context.photo.key)
    end

    test "gives another code when a record changes", context do
      {:ok, plan} = Deletion.plan(context.wattle)
      {:ok, again} = Deletion.plan(context.wattle)
      assert Deletion.code(plan) == Deletion.code(again)

      member!(context.wattle, :member, context.admin)
      {:ok, changed} = Deletion.plan(context.wattle)
      refute Deletion.code(changed) == Deletion.code(plan)
    end

    test "names the partners on this server and the transfers that stay", context do
      banksia = organisation!(context.root, "Banksia Rise")
      {_, banksia_admin} = member!(banksia, :administrator, context.root)

      {:ok, asked} =
        Rescord.Transfers.ask_partner(context.wattle, banksia.short_name, actor: context.admin)

      Rescord.Transfers.accept_partner!(asked, actor: banksia_admin)

      {:ok, plan} = Deletion.plan(context.wattle)
      assert plan.partners == [{banksia.short_name, 0}]
      assert {"partnerships", 1, 0} in plan.shared
    end

    test "is refused to an address that is no root user", context do
      output =
        capture_io(fn ->
          assert :error =
                   Release.delete_organisation(context.wattle.short_name, as: "kim@example.org")
        end)

      assert output =~ "kim@example.org is no root user of this server."
      refute output =~ "The code of this dry run"
    end

    test "says so for a name that is no organisation", context do
      output =
        capture_io(fn ->
          assert :error =
                   Release.delete_organisation("no-such-refuge",
                     as: to_string(context.root.email)
                   )
        end)

      assert output =~
               "No organisation of this server has the short name or the id no-such-refuge."
    end
  end

  # The rows of each table of the schema of the organisation.
  defp tables_rows(organisation) do
    {:ok, plan} = Deletion.plan(organisation)
    {plan.schema, plan.shared}
  end
end
