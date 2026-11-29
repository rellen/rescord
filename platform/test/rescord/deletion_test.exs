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
    # The exports of the tests go beside the store.
    disk_store!(Path.join(tmp_dir, "store"))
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

    {:ok,
     root: root, wattle: wattle, admin: admin, options: options, photo: photo, biscuit: biscuit}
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

  describe "the export first" do
    defp delete(context, opts) do
      {:ok, plan} = Deletion.plan(context.wattle)

      capture_io(fn ->
        send(
          self(),
          {:result,
           Release.delete_organisation(
             context.wattle.short_name,
             [as: to_string(context.root.email), delete: Deletion.code(plan)] ++ opts
           )}
        )
      end)
    end

    test "writes the ZIP and each file, with the mode 0600", context do
      dir = Path.join(context.tmp_dir, "export")
      {:ok, bytes} = Storage.get(context.photo.key)
      output = delete(context, export_to: dir)
      assert_received {:result, :ok}

      assert output =~ "The export is in #{dir}: rescord-#{context.wattle.short_name}-"
      assert output =~ "and 3 files"
      assert output =~ "the export holds them"

      [zip] = Path.wildcard(Path.join(dir, "*.zip"))
      assert {:ok, entries} = :zip.list_dir(String.to_charlist(zip))
      assert Enum.any?(entries, &match?({:zip_file, ~c"rescord-" ++ _, _, _, _, _}, &1))

      [_id | rest] = String.split(context.photo.key, "/")
      photo = Path.join([dir, "files" | rest])
      assert File.read!(photo) == bytes

      for path <- [zip, photo] do
        assert %{mode: mode} = File.stat!(path)
        assert Bitwise.band(mode, 0o777) == 0o600
      end

      assert Bitwise.band(File.stat!(Path.join(dir, "files")).mode, 0o777) == 0o700
    end

    test "refuses a directory that is not empty, and deletes nothing", context do
      dir = Path.join(context.tmp_dir, "full")
      File.mkdir_p!(dir)
      File.write!(Path.join(dir, "other.txt"), "a file of someone")

      output = delete(context, export_to: dir)

      assert_received {:result, :error}

      assert output =~
               "The export stopped, and nothing was deleted: the directory #{dir} is not empty."

      assert Rescord.Accounts.organisation_by_short_name!(context.wattle.short_name,
               authorize?: false
             )
    end

    test "needs --export-to or --no-export", context do
      output = delete(context, [])
      assert_received {:result, :error}

      assert output =~
               "Give --export-to DIR for an export first, or --no-export. Nothing changed."

      output = delete(context, export_to: context.tmp_dir, export?: false)
      assert_received {:result, :error}
      assert output =~ "and not both"
    end

    test "refuses a code that is not the code of the dry run", context do
      output =
        capture_io(fn ->
          assert :error =
                   Release.delete_organisation(context.wattle.short_name,
                     as: to_string(context.root.email),
                     delete: "00000000",
                     export?: false
                   )
        end)

      assert output =~ "The code 00000000 is not the code of this dry run"
      refute output =~ "No export"
    end
  end

  describe "the deletion" do
    alias Rescord.{Accounts, Transfers}

    # Wattle Creek has a partner on this server, Banksia Rise, with an
    # accepted transfer each way and one that waits, a partner on another
    # server, its keys, and a job that waits.
    setup context do
      banksia = organisation!(context.root, "Banksia Rise")
      {_, banksia_admin} = member!(banksia, :administrator, context.root)
      send_invitations()

      {:ok, asked} =
        Transfers.ask_partner(context.wattle, banksia.short_name, actor: context.admin)

      Transfers.accept_partner!(asked, actor: banksia_admin)

      biscuit = context.biscuit
      sent = send!(context.wattle, banksia, biscuit, context.admin, [:photos])
      assert %{success: 1} = Oban.drain_queue(queue: :transfers)

      sent =
        Transfers.accept_transfer!(Ash.get!(Transfers.Transfer, sent.id, authorize?: false),
          actor: banksia_admin
        )

      waiting = send!(context.wattle, banksia, biscuit, context.admin, [])

      pepper =
        resident!(lists!(banksia, context.root), [actor: banksia_admin, tenant: banksia], %{
          name: "Pepper"
        })

      received = send!(banksia, context.wattle, pepper, banksia_admin, [])
      received = Transfers.accept_transfer!(received, actor: context.admin)

      third = organisation!(context.root, "Third Refuge")
      {card, _print} = Transfers.card(third)
      {:ok, _remote} = Transfers.record_remote_partner(context.wattle, card, actor: context.admin)

      # A member here and at Banksia Rise keeps the account.
      {_, both} = member!(context.wattle, :member, context.admin)
      member!(banksia, :member, banksia_admin, to_string(both.email))

      {:ok,
       banksia: banksia,
       banksia_admin: banksia_admin,
       sent: sent,
       waiting: waiting,
       received: received,
       both: both}
    end

    defp send!(from, to, resident, actor, parts) do
      Transfers.send_transfer!(
        %{organisation_id: from.id, partner_id: to.id, resident_id: resident.id, parts: parts},
        actor: actor
      )
    end

    defp count(sql, id) do
      %{rows: [[count]]} = Repo.query!(sql, [Ecto.UUID.dump!(id)])
      count
    end

    defp delete!(context) do
      {:ok, plan} = Deletion.plan(context.wattle)

      capture_io(fn ->
        assert :ok =
                 Release.delete_organisation(context.wattle.short_name,
                   as: to_string(context.root.email),
                   delete: Deletion.code(plan),
                   export?: false
                 )
      end)
    end

    test "takes the schema and each row of the shared tables", context do
      id = context.wattle.id

      assert count(
               "SELECT count(*) FROM oban_jobs WHERE strpos(args::text, $1::uuid::text) > 0",
               id
             ) > 0

      output = delete!(context)
      assert output =~ "The organisation is out of the database"
      assert output =~ "Transfers that stay with a partner on this server: 2."

      assert count(
               "SELECT count(*) FROM information_schema.schemata WHERE schema_name = 'org_' || $1::uuid::text",
               id
             ) == 0

      refute ("org_" <> id) in Repo.all_tenants()

      for {table, where, _stays, _words} <- Deletion.tables(), where do
        assert count(~s|SELECT count(*) FROM "#{table}" WHERE #{where}|, id) == 0, table
      end

      for sql <- [
            "SELECT count(*) FROM organisations_versions WHERE version_source_id = $1",
            "SELECT count(*) FROM refuge_keys WHERE organisation_id = $1",
            "SELECT count(*) FROM remote_partners WHERE organisation_id = $1",
            "SELECT count(*) FROM partnerships WHERE $1 IN (from_organisation_id, to_organisation_id)",
            "SELECT count(*) FROM transfers WHERE $1 IN (from_organisation_id, to_organisation_id)",
            "SELECT count(*) FROM oban_jobs WHERE strpos(args::text, $1::uuid::text) > 0"
          ] do
        assert count(sql, id) == 0, sql
      end

      assert {:ok, nil} = Transfers.transfer(context.waiting.id, actor: context.banksia_admin)
    end

    test "keeps the transfers that the partner accepted, with the name of the refuge", context do
      delete!(context)

      sent = Ash.get!(Transfers.Transfer, context.sent.id, authorize?: false)
      assert sent.state == :accepted
      assert is_nil(sent.from_organisation_id)
      assert sent.from_name == "Wattle Creek"
      assert sent.to_organisation_id == context.banksia.id

      received = Ash.get!(Transfers.Transfer, context.received.id, authorize?: false)
      assert is_nil(received.to_organisation_id)
      assert received.to_name == "Wattle Creek"

      # The partner reads both, and its copy of the files.
      assert {:ok, [_, _]} = Transfers.transfers_of(context.banksia, actor: context.banksia_admin)
      file = sent.snapshot |> Rescord.Transfers.Snapshot.files() |> hd()

      assert {:ok, _file, _bytes} =
               Transfers.transfer_file(context.banksia, sent.id, file["id"],
                 actor: context.banksia_admin
               )

      assert {:ok, []} = Transfers.partnerships_of(context.banksia, actor: context.banksia_admin)
    end

    test "erases the accounts of the people who were members there alone", context do
      delete!(context)

      kim = Accounts.user_by_email!("kim@example.org", authorize?: false)
      assert is_nil(kim)

      [erased] =
        Repo.query!("SELECT id FROM users WHERE email IS NULL AND erased_at IS NOT NULL").rows

      assert Ecto.UUID.load!(hd(erased)) == context.admin.id

      assert Accounts.user_by_email!(to_string(context.both.email), authorize?: false)
      assert Accounts.user_by_email!(to_string(context.root.email), authorize?: false).root?
    end

    test "deletes each file under the id, and leaves a marker with no name", context do
      id = context.wattle.id
      output = delete!(context)
      assert output =~ "The files are out of the store: 3 deleted"

      {:ok, files} = Storage.files()

      assert for({key, _size} <- files, String.starts_with?(key, id <> "/"), do: key) ==
               [Storage.deletion_marker_key(id)]

      {:ok, marker} = Storage.get(Storage.deletion_marker_key(id))

      assert %{"organisation_id" => ^id, "deleted_on" => _day, "root_user_id" => root_id} =
               Jason.decode!(marker)

      assert root_id == context.root.id
      refute marker =~ "Wattle"

      # The copy of the partner keeps its files, under the id of the partner.
      assert Enum.any?(files, fn {key, _size} ->
               String.starts_with?(key, context.banksia.id <> "/transfers/")
             end)

      # The comparison of the store counts the marker as named.
      output = capture_io(fn -> assert :ok = Release.check_files() end)
      refute output =~ "unknown"
      refute output =~ "FAIL"
    end

    test "a second run with the id finishes a run that stopped", context do
      id = context.wattle.id
      delete!(context)

      # A file that the first run did not delete.
      left = Storage.key(id, ["photos", "0a1b2c3d"])
      :ok = Storage.put(left, "a photo", "image/jpeg")

      output =
        capture_io(fn ->
          assert :ok = Release.delete_organisation(id, as: to_string(context.root.email))
        end)

      assert output =~ "No organisation of this database has the id #{id}."
      assert output =~ "Files in the store under #{id}/: 1 file (7 B)."
      [_, code] = Regex.run(~r/The code of this dry run: ([0-9a-f]{8})/, output)

      output =
        capture_io(fn ->
          assert :ok =
                   Release.delete_organisation(id,
                     as: to_string(context.root.email),
                     delete: code
                   )
        end)

      assert output =~ "The files are out of the store: 1 deleted"
      assert Storage.get(left) == {:error, :not_found}
      assert {:ok, _marker} = Storage.get(Storage.deletion_marker_key(id))
    end

    test "deletes the files of the organisation in the backup directory", context do
      backups = Path.join(context.tmp_dir, "backups")
      mine = Path.join([backups, "files", context.wattle.id, "photos"])
      other = Path.join([backups, "files", context.banksia.id])
      File.mkdir_p!(mine)
      File.mkdir_p!(other)
      File.write!(Path.join(mine, "a"), "a photo")
      Shoddy.Tests.put_app_env(:rescord, :backup_dir, backups)

      output = delete!(context)

      assert output =~
               "Deleted from the backup directory: #{Path.join([backups, "files", context.wattle.id])}."

      assert output =~ "older than\n  RESCORD_BACKUP_KEEP_DAYS"
      assert output =~ "What Rescord cannot reach:"
      refute File.exists?(Path.join([backups, "files", context.wattle.id]))
      assert File.exists?(other)
    end

    test "says the path of the backups when it has no backup directory", context do
      Shoddy.Tests.put_app_env(:rescord, :backup_dir, nil)
      output = delete!(context)
      assert output =~ "RESCORD_BACKUP_DIR is not set: delete files/#{context.wattle.id}/"
    end

    test "deletes the organisation again after the restore of an older dump", context do
      id = context.wattle.id

      # The store has the marker of a deletion that came after the dump, and
      # the database holds the organisation, as after a restore.
      :ok =
        Storage.put(
          Storage.deletion_marker_key(id),
          ~s({"organisation_id":"#{id}"}),
          "application/json"
        )

      assert {:ok, %{deleted: 1, failed: 0}} = Deletion.reapply()

      refute ("org_" <> id) in Repo.all_tenants()
      assert is_nil(Accounts.user_by_email!("kim@example.org", authorize?: false))

      assert Ash.get!(Transfers.Transfer, context.sent.id, authorize?: false).from_name ==
               "Wattle Creek"

      {:ok, files} = Storage.files()

      assert for({key, _size} <- files, String.starts_with?(key, id <> "/"), do: key) ==
               [Storage.deletion_marker_key(id)]

      # A second run changes nothing.
      assert {:ok, %{deleted: 0, failed: 0}} = Deletion.reapply()
    end

    test "refuses while a job of the organisation runs, and changes nothing", context do
      Repo.query!(
        "UPDATE oban_jobs SET state = 'executing' WHERE strpos(args::text, $1::uuid::text) > 0",
        [Ecto.UUID.dump!(context.wattle.id)]
      )

      {:ok, plan} = Deletion.plan(context.wattle)
      assert Deletion.running?(plan)

      assert {:error, :running} =
               Deletion.delete(context.wattle, context.root, Deletion.code(plan))

      assert ("org_" <> context.wattle.id) in Repo.all_tenants()
    end

    test "refuses when the data changed after the dry run, and changes nothing", context do
      {:ok, plan} = Deletion.plan(context.wattle)
      member!(context.wattle, :member, context.admin)

      assert {:error, :changed} =
               Deletion.delete(context.wattle, context.root, Deletion.code(plan))

      assert ("org_" <> context.wattle.id) in Repo.all_tenants()
    end
  end

  # The rows of each table of the schema of the organisation.
  defp tables_rows(organisation) do
    {:ok, plan} = Deletion.plan(organisation)
    {plan.schema, plan.shared}
  end
end
