defmodule Rescord.Release do
  @moduledoc """
  The tasks of a release, which has no Mix (ADR 0044). An operator runs
  each with a script of `bin`, or with `bin/rescord eval`:

      bin/migrate
      bin/rescord eval 'Rescord.Release.bootstrap_root("you@example.org")'

  `migrate/1` runs the migrations of the database and then the migrations
  of the schema of each organisation (ADR 0011). The Docker image, the
  NixOS module and the systemd unit of the tarball run it before each
  start, so an upgrade migrates by itself. A migration that has run does
  not run again.

  Before it changes anything, `migrate/1` rehearses the upgrade
  (`Rescord.Release.Rehearsal`, ADR 0081): each migration runs in a
  transaction that is taken back. When one fails there, `migrate/1`
  changes nothing, says which and where, and the server does not start.
  `rehearse/0` is the rehearsal alone.

  A setting that is missing or wrong stops each of these, and the server,
  before it does anything: `config/runtime.exs` reads each one
  (`docs/self-hosting.md` lists them).

  `check/1` checks that the server is ready before it goes live
  (`Rescord.Release.Check`, ADR 0049). `bin/check` runs it.

  `bootstrap_root/1` makes the first root user (`docs/domain.md`, section
  5.1). It does nothing when a root user exists.

  `move_storage/2` copies the files of one store into the other, for a
  server that changes its store (`Rescord.Storage.Move`, ADR 0059).
  `bin/move-storage` runs it.

  `check_files/1` compares the files of the store with the records of the
  database, and changes nothing (`Rescord.Storage.Compare`, ADR 0091).
  `bin/check-files` runs it.

  `rotate_vault/0` encrypts again, with the secret of today, what the
  previous secret of the server encrypted (ADR 0068). `bin/rotate-vault`
  runs it.

  `seed/2` plants the sample refuge of `Rescord.Seed` (issue 51), for a
  person who tries Rescord with no development environment. `bin/seed`
  runs it. It refuses a short name that exists, so it never writes into a
  real refuge.

  `delete_organisation/2` deletes an organisation and all its data, after
  a dry run that changes nothing (`Rescord.Deletion`, ADR 0138).
  `bin/delete-organisation` runs it.

  `reapply_deletions/0` deletes again each organisation that a marker of
  the store names, after the restore of an older dump (ADR 0138).
  `bin/restore` runs it, and `bin/reapply-deletions` runs it alone.

  `reapply_erasures/0` erases again each person whom a marker of the store
  names and whom the database does not show as erased: after the restore
  of a dump from before an erasure (ADR 0105). `bin/restore` runs it, and
  `bin/reapply-erasures` runs it alone.
  """

  use Boundary,
    top_level?: true,
    deps: [
      Rescord,
      Rescord.Accounts,
      Rescord.Deletion,
      Rescord.Expenses,
      Rescord.Health,
      Rescord.Images.Workers.Complete,
      Rescord.Journal,
      Rescord.Mail,
      Rescord.Photos,
      Rescord.Privacy,
      Rescord.Ruby,
      Rescord.Seed,
      Rescord.Storage.Scan,
      Rescord.Transfers,
      Rescord.Usage,
      Rescord.Vault
    ]

  alias Rescord.Images.Workers.Complete
  alias Rescord.Release.Rehearsal
  alias Rescord.Storage.{Compare, Move}

  @app :rescord

  @doc """
  Rehearses the upgrade, and then runs each migration of the database and
  each tenant migration of each organisation. `:error` when the rehearsal
  fails: then nothing is changed.

  `rehearse: false` leaves the rehearsal out, for a migration that the
  upgrade notes of its release say cannot be rehearsed.
  """
  @spec migrate(keyword) :: :ok | :error
  def migrate(opts \\ []) do
    load_app()

    if Keyword.get(opts, :rehearse, true) do
      case rehearsal() do
        {:nothing, _plan} ->
          run_migrations()

        {:passed, _plan} = result ->
          IO.puts(Rehearsal.format(result) <> " Rescord runs the migrations now.")
          run_migrations()

        {:failed, _plan, _faults} = result ->
          IO.puts(Rehearsal.format(result))
          :error
      end
    else
      IO.puts("Rescord runs the migrations with no rehearsal.")
      run_migrations()
    end
  end

  @doc """
  Rehearses the upgrade, prints what it found, and changes nothing
  (ADR 0081). `bin/migrate --rehearse` runs it.
  """
  @spec rehearse() :: :ok | :error
  def rehearse do
    load_app()
    result = rehearsal()
    IO.puts(Rehearsal.format(result))
    if match?({:failed, _plan, _faults}, result), do: :error, else: :ok
  end

  defp rehearsal do
    {:ok, result, _apps} = Ecto.Migrator.with_repo(Rescord.Repo, fn _repo -> Rehearsal.run() end)
    result
  end

  defp run_migrations do
    # Ecto compiles the file of a tenant migration one time for each
    # organisation, and the compiler would warn each time after the first.
    conflicts = Code.get_compiler_option(:ignore_module_conflict)
    Code.put_compiler_option(:ignore_module_conflict, true)

    try do
      for repo <- repos() do
        {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))

        {:ok, _, _} =
          Ecto.Migrator.with_repo(repo, fn repo ->
            path = Ecto.Migrator.migrations_path(repo, "tenant_migrations")

            for tenant <- repo.all_tenants() do
              Ecto.Migrator.run(repo, path, :up, all: true, prefix: tenant)
            end
          end)
      end

      :ok
    after
      Code.put_compiler_option(:ignore_module_conflict, conflicts)
    end
  end

  @doc "Takes the migrations of the database back to the version `version`."
  @spec rollback(module, integer) :: :ok
  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
    :ok
  end

  @doc """
  Makes the first root user for the address `address`, and prints what
  happened. The person then asks for a sign-in link on the sign-in page.
  """
  @spec bootstrap_root(String.t()) :: :ok | {:error, term}
  def bootstrap_root(address) when is_binary(address) do
    start_app()

    case Rescord.Accounts.bootstrap_root(address) do
      {:ok, user} ->
        IO.puts(
          "#{user.email} is the first root user. Ask for a sign-in link on the sign-in page."
        )

        :ok

      {:error, :root_exists} ->
        IO.puts("Rescord has a root user already. A root user makes another one.")
        {:error, :root_exists}

      {:error, error} ->
        IO.puts("The root user was not made: #{Exception.message(error)}")
        {:error, error}
    end
  end

  @doc """
  Plants the sample refuge of `Rescord.Seed` with the short name
  `short_name` (issue 51). `address` becomes its administrator: a user who
  exists, or a new user, who then asks for a sign-in link as each person
  does. `{:error, :short_name_taken}` when an organisation has the short
  name: then nothing is written.
  """
  @spec seed(String.t(), String.t()) :: :ok | {:error, term}
  def seed(short_name, address) when is_binary(short_name) and is_binary(address) do
    start_app()

    case Rescord.Seed.plant(short_name: short_name, admin: address) do
      {:ok, seed} ->
        IO.puts(
          "The sample refuge \"#{seed.organisation.name}\" is at /o/#{short_name}, " <>
            "with #{address} as its administrator. Ask for a sign-in link on the sign-in page."
        )

        :ok

      {:error, :short_name_taken} ->
        IO.puts(
          "An organisation has the short name #{short_name} already, " <>
            "and the sample is never written into it. Give another short name."
        )

        {:error, :short_name_taken}
    end
  rescue
    error ->
      IO.puts("The sample refuge was not planted: #{Exception.message(error)}")
      {:error, error}
  end

  @doc """
  Checks the database, the migrations, the store and the SMTP server, and
  with an address sends a test email to it. Prints the version of Rescord
  (ADR 0060), and then a line for each check.
  """
  @spec check(String.t() | nil) :: :ok | :error
  def check(address \\ nil) do
    load_app()
    IO.puts("Rescord #{Rescord.version()}\n")
    results = Rescord.Release.Check.run(address)
    IO.puts(Rescord.Release.Check.format(results))

    if Rescord.Release.Check.passed?(results) do
      IO.puts("\nRescord is ready.")
      :ok
    else
      IO.puts("\nFix each FAIL, and run bin/check again.")
      :error
    end
  end

  @doc """
  Copies each file of the store `from` into the store `to`, each `"disk"`
  or `"s3"`, checks each copy, and prints what happened. It deletes
  nothing, and a second run copies only what is missing (ADR 0059).

  It needs the settings of both stores. `bin/move-storage` sets
  `RESCORD_BOTH_STORES`, so that `config/runtime.exs` reads both.
  """
  @spec move_storage(String.t(), String.t()) :: :ok | :error
  def move_storage(from, to) do
    load_app()
    {:ok, _apps} = Application.ensure_all_started(:req)

    case {store(from), store(to)} do
      {{:ok, from}, {:ok, to}} when from != to ->
        move(from, to)

      _refused ->
        IO.puts("Give the store of the files and the store to copy them to: disk s3, or s3 disk.")
        :error
    end
  end

  # The journal photos of Rescord 0.1.0 that still carry their metadata
  # (issue 34): the job of the images cleans them after the start.
  defp print_uncleaned do
    case Enum.sum_by(Rescord.Repo.all_tenants(), fn "org_" <> id -> Complete.uncleaned(id) end) do
      0 ->
        :ok

      count ->
        IO.puts(
          "\nJournal photos that still carry their metadata: #{count}. " <>
            "Rescord cleans them in a job after the start, each hour; " <>
            "a count that does not go down is in the warnings of the log."
        )
    end
  end

  @doc """
  Compares the files of the store with the records of the database, and

  prints the report (ADR 0091): the files that a record names, the
  leftovers that no record names, with their size, and each file that a
  record names and that the store does not have. `all: true` prints each
  file of a group, and not the first 20.

  It changes nothing in the store and nothing in the database. The result
  is `:ok` when the store has each file that a record names, with
  leftovers or with none, `:missing` when it does not, and `:error` when
  the comparison could not be made.
  """
  @spec check_files(keyword) :: :ok | :missing | :error
  def check_files(opts \\ []) do
    load_app()
    {:ok, _apps} = Application.ensure_all_started(:req)
    start_repo()
    store = Rescord.Storage.store()

    case Rescord.Release.Files.compare() do
      {:ok, report} ->
        IO.puts(Compare.format(report, store, opts))
        print_uncleaned()
        if Compare.complete?(report), do: :ok, else: :missing

      {:error, fault} ->
        IO.puts(Compare.format_fault(fault, store))
        :error
    end
  end

  @doc """
  Deletes the organisation that `name` names, by its short name or its id,
  and all its data (`Rescord.Deletion`, ADR 0138). `as:` is the address of
  a root user of this server, and any other address is refused.

  With no `delete:`, it is a dry run: it prints what goes and what stays,
  with counts and no name of a person or a resident, and the code of the
  dry run, and changes nothing. `delete:` takes that code.
  """
  @spec delete_organisation(String.t(), keyword) :: :ok | :error
  def delete_organisation(name, opts) when is_binary(name) and is_list(opts) do
    load_app()
    {:ok, _apps} = Application.ensure_all_started(:req)
    start_repo()
    start_pubsub()

    with {:ok, root} <- deletion_root(Keyword.get(opts, :as)),
         {:ok, target} <- deletion_target(name),
         {:ok, plan} <- deletion_plan(target) do
      IO.puts(Rescord.Deletion.format(plan))

      case Keyword.get(opts, :delete) do
        nil ->
          IO.puts(
            "\nThis was a dry run: nothing changed. To delete, run the command again with " <>
              "--delete #{Rescord.Deletion.code(plan)}, and --export-to DIR or --no-export."
          )

          :ok

        code ->
          with :ok <- same_code(plan, code),
               :ok <- export_first(plan, root, opts) do
            with :ok <- delete_database(plan, root, code), do: delete_files(plan, root)
          end
      end
    end
  end

  # A deletion that stopped after its commit has left the database.
  defp delete_database(%{organisation: nil}, _root, _code), do: :ok

  defp delete_database(plan, root, code) do
    case Rescord.Deletion.delete(plan.organisation, root, code) do
      {:ok, counts} ->
        IO.puts(
          "\nThe organisation is out of the database: its schema, its rows in the shared " <>
            "tables and its jobs. Accounts erased: #{counts.accounts}. Transfers that stay " <>
            "with a partner on this server: #{counts.transfers_kept}."
        )

        :ok

      {:error, :changed} ->
        IO.puts(
          "\nThe data changed after the dry run, and nothing was deleted. Run the dry run " <>
            "again, and give its new code with an empty directory for the export."
        )

        :error

      {:error, :running} ->
        IO.puts(
          "\nA job of the organisation runs now, and nothing was deleted. Run the command " <>
            "again when it has ended."
        )

        :error

      {:error, error} ->
        IO.puts("\nNothing was deleted: #{Exception.message(Ash.Error.to_ash_error(error))}")
        :error
    end
  end

  defp delete_files(plan, root) do
    case Rescord.Deletion.finish(plan.id, root.id) do
      {:ok, files} ->
        IO.puts(
          "The files are out of the store: #{files.count} deleted " <>
            "(#{Rescord.Storage.size_words(files.bytes)}). The marker " <>
            "#{Rescord.Storage.deletion_marker_key(plan.id)} stays, with ids and no name."
        )

        IO.puts(backup_words(Rescord.Deletion.clean_backup(plan.id), plan.id))
        IO.puts(Enum.join(["" | Rescord.Deletion.backups(plan.id)], "\n"))
        IO.puts(Enum.join(["" | Rescord.Deletion.cannot_reach()], "\n"))
        :ok

      {:error, reason} ->
        IO.puts(
          "The files were not all deleted: #{Rescord.Storage.reason_words(reason)}. " <>
            "Run the command again with the id #{plan.id} in place of the short name to finish."
        )

        :error
    end
  end

  defp backup_words(:no_dir, id),
    do:
      "RESCORD_BACKUP_DIR is not set: delete files/#{id}/ in each backup directory of " <>
        "bin/backup yourself."

  defp backup_words({:deleted, path}, _id), do: "Deleted from the backup directory: #{path}."

  defp backup_words({:absent, path}, _id),
    do: "The backup directory holds no files of the organisation: #{path} is not there."

  defp backup_words({:kept, path, reason}, _id),
    do:
      "Rescord cannot delete #{path}: #{Rescord.Storage.reason_words(reason)}. " <>
        "Delete it yourself."

  defp same_code(plan, code) do
    if code == Rescord.Deletion.code(plan) do
      :ok
    else
      IO.puts(
        "\nThe code #{code} is not the code of this dry run: the data changed since the dry " <>
          "run, or the code is wrong. Nothing changed. Read the dry run above, and give its code."
      )

      :error
    end
  end

  # A deletion that stopped after its commit has nothing left to export.
  defp export_first(%{organisation: nil}, _root, _opts), do: :ok

  defp export_first(plan, root, opts) do
    case {Keyword.get(opts, :export_to), Keyword.get(opts, :export?, true)} do
      {nil, true} ->
        IO.puts("\nGive --export-to DIR for an export first, or --no-export. Nothing changed.")
        :error

      {dir, true} ->
        export_to(plan, root, dir)

      {nil, false} ->
        IO.puts("\nNo export, as --no-export asks.")
        :ok

      {_dir, false} ->
        IO.puts("\nGive --export-to DIR or --no-export, and not both. Nothing changed.")
        :error
    end
  end

  defp export_to(plan, root, dir) do
    case Rescord.Deletion.export(plan.organisation, dir, root) do
      {:ok, export} ->
        IO.puts(
          "\nThe export is in #{dir}: #{Path.basename(export.zip)}, and #{export.files} files " <>
            "(#{Rescord.Storage.size_words(export.bytes)}) in files/. The law may make the refuge " <>
            "keep its money records for some years (ADR 0105): the export holds them, with " <>
            "the receipts. Give it to the refuge."
        )

        :ok

      {:error, words} ->
        IO.puts("\nThe export stopped, and nothing was deleted: #{words}.")
        :error
    end
  end

  defp deletion_root(address) when is_binary(address) do
    case Rescord.Accounts.user_by_email(address, authorize?: false) do
      {:ok, %{root?: true} = root} ->
        {:ok, root}

      _no_root ->
        IO.puts(
          "#{address} is no root user of this server. Give the address of a root user with --as."
        )

        :error
    end
  end

  defp deletion_root(_none) do
    IO.puts("Give the address of a root user of this server with --as.")
    :error
  end

  defp deletion_target(name) do
    case Rescord.Deletion.find(name) do
      :none ->
        IO.puts("No organisation of this server has the short name or the id #{name}.")
        :error

      found ->
        {:ok, found}
    end
  end

  defp deletion_plan(target) do
    target = with {:ok, organisation} <- target, do: organisation

    case Rescord.Deletion.plan(target) do
      {:ok, plan} ->
        {:ok, plan}

      {:error, reason} ->
        IO.puts(
          "Rescord cannot list the files of the store: #{Rescord.Storage.reason_words(reason)}. " <>
            "Nothing changed."
        )

        :error
    end
  end

  @doc """
  Deletes again each organisation whose marker of a deletion is in the
  store and whose row the database holds (`Rescord.Deletion.reapply/0`,
  ADR 0138), with no export: after the restore of a dump that is older
  than the deletion. It also deletes the files under the id of each
  marker, which a restore of the files can bring back. It prints a count,
  and no name. A second run changes nothing. `bin/restore` runs it before
  `reapply_erasures/0`, and `bin/reapply-deletions` runs it alone.

  As `reapply_erasures/0`, it runs the migrations first.
  """
  @spec reapply_deletions() :: :ok | :error
  def reapply_deletions do
    with :ok <- migrate() do
      {:ok, _apps} = Application.ensure_all_started(:req)
      start_repo()
      start_pubsub()

      case Rescord.Deletion.reapply() do
        {:ok, %{deleted: deleted, failed: 0}} ->
          IO.puts("Organisations deleted again after the restore: #{deleted}.")
          :ok

        {:ok, %{deleted: deleted, failed: failed}} ->
          IO.puts(
            "Organisations deleted again after the restore: #{deleted}. Not deleted again: " <>
              "#{failed}; the log says why. Do not start Rescord before you run this again."
          )

          :error

        {:error, reason} ->
          IO.puts(
            "The markers of the deletions could not be read: #{Rescord.Storage.reason_words(reason)}"
          )

          :error
      end
    end
  end

  @doc """
  Erases again each person whom a marker in the store names, and whom the
  database does not show as erased (`Rescord.Privacy.reapply_erasures/0`,
  ADR 0105). After the restore of a dump that is older than an erasure,
  this takes the person out again before anybody uses the server. It
  prints a count, and no name. A second run changes nothing.

  A dump of an older version has an older schema, so it runs the
  migrations first, as the start of Rescord would (`migrate/1`).
  """
  @spec reapply_erasures() :: :ok | :error
  def reapply_erasures do
    with :ok <- migrate() do
      {:ok, _apps} = Application.ensure_all_started(:req)
      start_repo()
      reapply()
    end
  end

  defp reapply do
    case Rescord.Privacy.reapply_erasures() do
      {:ok, count} ->
        IO.puts("Erased again after the restore: #{count} people.")
        :ok

      {:error, reason} ->
        IO.puts(
          "The markers of the erasures could not be read: #{Rescord.Storage.reason_words(reason)}"
        )

        :error
    end
  end

  @doc """
  Encrypts again, with the secret of today, each value that the previous
  secret of the server encrypted: the secrets of the settings in
  `Rescord.Vault`, and the private keys of the transfers (ADR 0068). It
  prints the counts, and no value.

  A change of `RESCORD_KEY_SECRET` has three steps: start Rescord with the
  new secret and with the old one as `RESCORD_KEY_SECRET_PREVIOUS`, run
  this, and take the second setting out. A second run changes nothing. A
  value that neither secret opens stays as it is, and the result is
  `:error`.
  """
  @spec rotate_vault() :: :ok | :error
  def rotate_vault do
    load_app()
    start_repo()

    values = Rescord.Vault.rotate()
    keys = Rescord.Transfers.rewrap_keys()

    IO.puts(rotated("The secrets of the settings", values))
    IO.puts(rotated("The keys of the transfers", keys))

    cond do
      values.sealed + keys.sealed > 0 ->
        IO.puts(
          "\nSome values open with neither secret, and stay as they are. " <>
            "Give the secret that encrypted them as RESCORD_KEY_SECRET_PREVIOUS, and run this again."
        )

        :error

      is_binary(Application.fetch_env!(@app, Rescord.Vault)[:previous_secret]) ->
        IO.puts("\nTake RESCORD_KEY_SECRET_PREVIOUS out now, and start Rescord again.")
        :ok

      true ->
        IO.puts("\nRESCORD_KEY_SECRET_PREVIOUS is not set: there was nothing to encrypt again.")
        :ok
    end
  end

  defp rotated(name, report) do
    "#{name}: #{report.previous} encrypted again, " <>
      "#{report.current} had the secret of today, #{report.sealed} open with neither secret."
  end

  defp store("disk"), do: {:ok, Rescord.Storage.Disk}
  defp store("s3"), do: {:ok, Rescord.Storage.S3}
  defp store(_other), do: :error

  defp move(from, to) do
    progress = fn report ->
      if line = Move.progress_line(report, from, to), do: IO.puts(line)
    end

    case Move.run(from, to, progress: progress) do
      {:ok, report} ->
        IO.puts(Move.format(report, from, to))
        if Move.complete?(report), do: :ok, else: :error

      {:error, fault} ->
        IO.puts(Move.format_fault(fault, from, to))
        :error
    end
  end

  defp repos, do: Application.fetch_env!(@app, :ecto_repos)

  defp load_app do
    # Many platforms need SSL when they connect to the database.
    Application.ensure_all_started(:ssl)
    Application.ensure_loaded(@app)
  end

  # The repository with a small pool, and not the application: its jobs
  # would run.
  defp start_repo do
    for app <- [:ecto_sql, :postgrex, :ash] do
      {:ok, _apps} = Application.ensure_all_started(app)
    end

    case Rescord.Repo.start_link(pool_size: 2) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end
  end

  # The deletion of an organisation tells the pages of the server after its
  # commit (ADR 0096). No page of this node listens, but the action needs
  # the PubSub. Its adapter joins the process group scope that the
  # application phoenix_pubsub starts, so that application starts first.
  defp start_pubsub do
    {:ok, _apps} = Application.ensure_all_started(:phoenix_pubsub)

    case Phoenix.PubSub.Supervisor.start_link(name: Rescord.Changes.pubsub()) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end
  end

  defp start_app do
    load_app()
    {:ok, _apps} = Application.ensure_all_started(@app)
  end
end
