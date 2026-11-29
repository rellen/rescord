defmodule Rescord.Deletion do
  @moduledoc """
  The deletion of an organisation and all its data (issue 50, ADR 0138).
  `Rescord.Release.delete_organisation/2` runs it, and
  `bin/delete-organisation` runs that. There is no page.

  ## The dry run

  `plan/1` reads what a deletion would take, and changes nothing: the rows
  of each table of the schema of the organisation, its members and the
  accounts that go with it, the rows of each shared table that go and that
  stay, its files in the store, its jobs, its partners on this server with
  the transfers that stay with them, and its partners on other servers.
  `code/1` is the first 8 hex digits of the SHA-256 of the id and of each
  count, so a record that changes after the dry run changes the code, and
  the deletion refuses.

  The plan holds counts and short names of organisations, and no name of a
  person or a resident.

  ## The export

  `export/3` writes, before a deletion, the ZIP of ADR 0054 as of today and
  a copy of each file of the organisation, into a directory that is empty
  or new, each file with mode 0600. There is no dump: the image has a
  `pg_dump` that cannot read PostgreSQL 18 (ADR 0050).

  ## The deletion

  `delete/3` takes the organisation out of the database in one transaction
  (`Ash.transact/3`), under one correlation id (ADR 0101):

    1. it locks the row of the organisation, reads the plan again, and
       refuses when its code is not the code of the dry run, or when a job
       of the organisation runs;
    2. it deletes each other job of the organisation;
    3. it deletes each partnership, and each transfer but those that the
       partner on this server accepted, which lose the id of the
       organisation and keep its name (`from_name`, `to_name`);
    4. it deletes the partners on other servers, the refuge keys and the
       samples of the faults, with their versions, and takes the id off
       the faults;
    5. it erases the account of each person who was a member there alone
       and is no root user (`Rescord.Accounts.alone_in/1`,
       `Rescord.Privacy.forget_account/2`);
    6. it drops the schema `org_<id>`, deletes the versions of the
       organisation, and runs the action `destroy` of the organisation.
       `health_results` cascades.

  ## The files

  `finish/2` runs after the commit. It writes the marker `<id>/deleted`
  in the store, with the id, the day and the id of the root user and no
  name, and then deletes each other key under `<id>/`. A run that stopped
  in between is finished by a second run with the id in place of the
  short name. `Rescord.Storage.Compare` counts the marker as named.

  ## The backups and a restore

  A dump from before holds the organisation until it ages out
  (`RESCORD_BACKUP_KEEP_DAYS`). `clean_backup/1` deletes `files/<id>/` of
  the backup directory of `RESCORD_BACKUP_DIR` when the server can write
  it. After a restore, `reapply/0` deletes again each organisation whose
  marker is in the store and whose row the restored database holds, with
  no export, and deletes the files under the id of each marker that came
  back with the files of a backup.

  ## The shared tables

  `shared_tables/0` names each table of the schema `public` that holds
  rows of an organisation, with how the deletion takes them, and
  `other_tables/0` each table that holds none, with why.
  `Rescord.DeletionTest` holds each table of the database to one of the
  two, so a new shared table needs a decision, as `Rescord.Export.excluded/0`
  does for the export.
  """

  use Boundary,
    top_level?: true,
    deps: [Rescord, Rescord.Accounts, Rescord.Export, Rescord.Privacy]

  require Logger
  require Rescord.Log

  alias Rescord.{Accounts, Correlation, Privacy, Repo, Storage}
  alias Rescord.Accounts.{Member, Organisation}

  # The transfers between the organisation ($1) and another refuge. Those
  # that the other refuge of this server accepted stay with it (ADR 0042).
  @mine "(from_organisation_id = $1 OR to_organisation_id = $1)"
  @kept "(state = 'accepted' AND from_organisation_id IS NOT NULL AND to_organisation_id IS NOT NULL)"

  @shared [
    {"organisations", "id = $1", nil,
     "The row of the organisation goes with the action destroy, last."},
    {"organisations_versions", "version_source_id = $1", nil,
     "The history of the organisation goes before its row."},
    {"health_results", "organisation_id = $1", nil,
     "What the sanity checks found in the organisation goes with its row: the foreign key cascades."},
    {"partnerships", @mine, nil,
     "Each partnership of the organisation goes, and the partner no longer lists it."},
    {"partnerships_versions", "version_source_id IN (SELECT id FROM partnerships WHERE #{@mine})",
     nil, "The history of each partnership goes with it."},
    {"transfers", "#{@mine} AND NOT #{@kept}", "#{@mine} AND #{@kept}",
     "A transfer that the partner on this server accepted stays with the partner, with the " <>
       "name of the organisation in from_name or to_name and no id of it. Each other one goes."},
    {"transfers_versions",
     "version_source_id IN (SELECT id FROM transfers WHERE #{@mine} AND NOT #{@kept})",
     "version_source_id IN (SELECT id FROM transfers WHERE #{@mine} AND #{@kept})",
     "The history of a transfer goes with it, and stays with a transfer that stays."},
    {"remote_partners", "organisation_id = $1", nil,
     "Each partner on another server of the organisation goes."},
    {"remote_partners_versions",
     "version_source_id IN (SELECT id FROM remote_partners WHERE organisation_id = $1)", nil,
     "The history of each partner on another server goes with it."},
    {"refuge_keys", "organisation_id = $1", nil,
     "The key pairs of the transfers between servers go, with their private keys."},
    {"fault_samples", "organisation_id = $1", nil,
     "Each sample of a fault that came in the organisation goes (ADR 0125)."},
    {"faults", nil, "last_organisation_id = $1",
     "A fault of the server stays with its count, and loses the id of the organisation."},
    {"oban_jobs", nil, nil,
     "Each job whose arguments hold the id of the organisation, or of a transfer that goes, " <>
       "goes. The deletion refuses while such a job runs. The jobs are counted by worker."}
  ]

  @other %{
    "users" =>
      "A user names no organisation. An account whose only memberships were in the " <>
        "organisation is erased as ADR 0105 erases one, and keeps its row with no email.",
    "users_versions" =>
      "The history of a user names no organisation. An erased account has its email redacted here.",
    "tokens" => "A token of a sign-in names a user. An erased account loses its tokens.",
    "push_subscriptions" => "A device names a user. An erased account loses its devices.",
    "ntfy_topics" => "A topic of ntfy names a user. An erased account loses its topic.",
    "usage_counts" => "The usage counts hold no organisation (ADR 0098).",
    "usage_settings" => "A setting of the server.",
    "usage_settings_versions" => "The history of a setting of the server.",
    "ruby_providers" => "A provider of the assistant is a setting of the server.",
    "ruby_providers_versions" => "The history of a setting of the server.",
    "notification_settings" => "A setting of the server.",
    "notification_settings_versions" => "The history of a setting of the server.",
    "privacy_instance_settings" => "A setting of the server.",
    "privacy_instance_settings_versions" => "The history of a setting of the server.",
    "scan_settings" => "A setting of the server.",
    "scan_settings_versions" => "The history of a setting of the server.",
    "fault_settings" => "A setting of the server.",
    "fault_settings_versions" => "The history of a setting of the server.",
    "health_watchers" => "A root user who asked for the alerts of the sanity checks.",
    "oban_peers" => "The nodes of Oban, with no organisation.",
    "schema_migrations" => "The migrations of the database.",
    "base_breeds" => "A base list that each organisation shares.",
    "base_coats" => "A base list that each organisation shares.",
    "base_colours" => "A base list that each organisation shares.",
    "base_conditions" => "A base list that each organisation shares.",
    "base_expense_categories" => "A base list that each organisation shares.",
    "base_group_kinds" => "A base list that each organisation shares.",
    "base_identifier_kinds" => "A base list that each organisation shares.",
    "base_item_categories" => "A base list that each organisation shares.",
    "base_location_kinds" => "A base list that each organisation shares.",
    "base_measure_kinds" => "A base list that each organisation shares.",
    "base_procedure_kinds" => "A base list that each organisation shares.",
    "base_size_classes" => "A base list that each organisation shares.",
    "base_species" => "A base list that each organisation shares.",
    "base_task_kinds" => "A base list that each organisation shares.",
    "base_temperaments" => "A base list that each organisation shares.",
    "base_units" => "A base list that each organisation shares."
  }

  # The jobs of the organisation: their arguments hold its id, or the id of
  # a transfer that goes with it.
  @jobs """
  (strpos(j.args::text, $1::uuid::text) > 0
   OR EXISTS (SELECT 1 FROM transfers t
              WHERE (t.from_organisation_id = $1 OR t.to_organisation_id = $1)
                AND NOT (t.state = 'accepted' AND t.from_organisation_id IS NOT NULL
                         AND t.to_organisation_id IS NOT NULL)
                AND strpos(j.args::text, t.id::text) > 0))
  """

  @waiting ~w(available scheduled retryable)

  @typedoc """
  What a deletion takes. `organisation` is `nil` when the database holds no
  organisation with the id, and only files are left (a deletion that
  stopped after its commit).
  """
  @type t :: %__MODULE__{
          id: String.t(),
          organisation: Ash.Resource.record() | nil,
          schema: [{String.t(), non_neg_integer}],
          members: non_neg_integer,
          former: non_neg_integer,
          accounts: non_neg_integer,
          shared: [{String.t(), goes :: non_neg_integer, stays :: non_neg_integer}],
          files: %{count: non_neg_integer, bytes: non_neg_integer},
          jobs: [{String.t(), :waiting | :running | :finished, non_neg_integer}],
          partners: [{String.t(), non_neg_integer}],
          remote_partners: non_neg_integer
        }

  defstruct [
    :id,
    :organisation,
    schema: [],
    members: 0,
    former: 0,
    accounts: 0,
    shared: [],
    files: %{count: 0, bytes: 0},
    jobs: [],
    partners: [],
    remote_partners: 0
  ]

  @doc """
  Each table of the schema `public` that holds rows of an organisation,
  with the words of how a deletion takes them.
  """
  @spec shared_tables() :: %{String.t() => String.t()}
  def shared_tables, do: Map.new(@shared, fn {table, _goes, _stays, words} -> {table, words} end)

  @doc false
  # Each shared table with the conditions of its rows that go and that
  # stay, for the tests.
  def tables, do: @shared

  @doc "Each table of the schema `public` that holds no row of an organisation, with why."
  @spec other_tables() :: %{String.t() => String.t()}
  def other_tables, do: @other

  @doc """
  The organisation that `name` names, by its short name or its id: the
  record, `{:gone, id}` for an id that names no organisation and whose
  files are still in the store or that has a marker of a deletion, or
  `:none`.
  """
  @spec find(String.t()) :: {:ok, Ash.Resource.record()} | {:gone, String.t()} | :none
  def find(name) when is_binary(name) do
    case Ecto.UUID.cast(name) do
      {:ok, id} -> find_id(id)
      :error -> find_short_name(name)
    end
  end

  defp find_id(id) do
    case Ash.get(Organisation, id, authorize?: false, not_found_error?: false) do
      {:ok, %Organisation{} = organisation} ->
        {:ok, organisation}

      _none ->
        case Storage.files() do
          {:ok, files} -> if Enum.any?(files, &under?(&1, id)), do: {:gone, id}, else: :none
          {:error, _reason} -> :none
        end
    end
  end

  defp find_short_name(name) do
    case Accounts.organisation_by_short_name(name, authorize?: false) do
      {:ok, %Organisation{} = organisation} -> {:ok, organisation}
      _none -> :none
    end
  end

  @doc """
  What the deletion of `organisation`, or of what is left of the id
  `{:gone, id}`, takes. It reads the database and the list of the store,
  and changes nothing. `{:error, reason}` when the store gives no list.
  """
  @spec plan(Ash.Resource.record() | {:gone, String.t()}) :: {:ok, t} | {:error, term}
  def plan({:gone, id}) do
    with {:ok, files} <- files_of(id) do
      {:ok, %__MODULE__{id: id, files: files}}
    end
  end

  def plan(%Organisation{id: id} = organisation) do
    with {:ok, files} <- files_of(id) do
      members =
        Member
        |> Ash.Query.for_read(:with_former)
        |> Ash.read!(tenant: organisation, authorize?: false)

      {:ok,
       %__MODULE__{
         id: id,
         organisation: organisation,
         schema: schema_counts(id),
         members: Enum.count(members, &is_nil(&1.archived_at)),
         former: Enum.count(members, &(not is_nil(&1.archived_at))),
         accounts: length(Accounts.alone_in(organisation)),
         shared: shared_counts(id),
         files: files,
         jobs: job_counts(id),
         partners: partners(id),
         remote_partners:
           count("SELECT count(*) FROM remote_partners WHERE organisation_id = $1", id)
       }}
    end
  end

  @doc """
  The code of a plan: the first 8 hex digits of the SHA-256 of the id and
  of each count, in a fixed order.
  """
  @spec code(t) :: String.t()
  def code(%__MODULE__{} = plan) do
    counts =
      Enum.flat_map(plan.schema, fn {table, rows} -> [table, rows] end) ++
        [plan.members, plan.former, plan.accounts] ++
        Enum.flat_map(plan.shared, fn {table, goes, stays} -> [table, goes, stays] end) ++
        [plan.files.count, plan.files.bytes] ++
        Enum.flat_map(plan.jobs, fn
          {worker, state, jobs} when state in [:waiting, :running] -> [worker, state, jobs]
          _finished -> []
        end) ++
        Enum.flat_map(plan.partners, fn {short_name, stays} -> [short_name, stays] end) ++
        [plan.remote_partners]

    :sha256
    |> :crypto.hash(Enum.map_join([plan.id | counts], ":", &to_string/1))
    |> Base.encode16(case: :lower)
    |> binary_part(0, 8)
  end

  @doc """
  Writes the export of `organisation` into the directory `dir`, as the
  root user `actor`: the ZIP of `Rescord.Export` as of today, and each file
  of the organisation in the store under `dir/files/`, at its key with no
  id. The directory must be empty or new. Each file gets the mode 0600,
  and each directory 0700. `{:error, words}` says why it stopped; the
  deletion then does not start.
  """
  @spec export(Ash.Resource.record(), Path.t(), Ash.Resource.record()) ::
          {:ok, %{zip: Path.t(), files: non_neg_integer, bytes: non_neg_integer}}
          | {:error, String.t()}
  def export(%Organisation{} = organisation, dir, actor) when is_binary(dir) do
    with :ok <- empty_dir(dir),
         {:ok, %{filename: filename, zip: zip}} <- csv(organisation, actor),
         zip_path = Path.join(dir, filename),
         :ok <- write(zip_path, zip),
         {:ok, files} <- copy_files(organisation.id, Path.join(dir, "files")) do
      {:ok, %{zip: zip_path, files: length(files), bytes: Enum.sum_by(files, &elem(&1, 1))}}
    end
  end

  defp empty_dir(dir) do
    case File.ls(dir) do
      {:ok, []} -> :ok
      {:ok, _files} -> {:error, "the directory #{dir} is not empty"}
      {:error, :enoent} -> make_dir(dir)
      {:error, reason} -> {:error, "the directory #{dir}: #{Storage.reason_words(reason)}"}
    end
  end

  defp make_dir(dir) do
    with :ok <- File.mkdir_p(dir), :ok <- File.chmod(dir, 0o700) do
      :ok
    else
      {:error, reason} -> {:error, "the directory #{dir}: #{Storage.reason_words(reason)}"}
    end
  end

  defp csv(organisation, actor) do
    case Rescord.Export.export(organisation, Accounts.today(organisation), actor: actor) do
      {:ok, export} -> {:ok, export}
      {:error, :forbidden} -> {:error, "the root user may not export"}
      {:error, error} -> {:error, "the export of the data: #{Exception.message(error)}"}
    end
  end

  # The file is made with the mode 0600 before a byte goes in.
  defp write(path, bytes) do
    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.touch(path),
         :ok <- File.chmod(path, 0o600),
         :ok <- File.write(path, bytes) do
      :ok
    else
      {:error, reason} -> {:error, "the file #{path}: #{Storage.reason_words(reason)}"}
    end
  end

  defp copy_files(id, dir) do
    with {:ok, files} <- store_files(id) do
      Enum.reduce_while(files, {:ok, []}, fn {key, size}, {:ok, copied} ->
        path = Path.join([dir | key |> String.split("/") |> tl()])

        with {:ok, bytes} <- Storage.get(key),
             :ok <- make_dirs(dir, Path.dirname(path)),
             :ok <- write(path, bytes) do
          {:cont, {:ok, [{key, size} | copied]}}
        else
          {:error, words} when is_binary(words) ->
            {:halt, {:error, words}}

          {:error, reason} ->
            {:halt, {:error, "the file #{key}: #{Storage.reason_words(reason)}"}}
        end
      end)
    end
  end

  # Each directory from `files_dir` down to `dir`, with the mode 0700.
  defp make_dirs(files_dir, dir) do
    base = Path.dirname(files_dir)

    dir
    |> Path.relative_to(base)
    |> Path.split()
    |> Enum.scan(&Path.join(&2, &1))
    |> Enum.reduce_while(:ok, fn part, :ok ->
      path = Path.join(base, part)

      case File.mkdir(path) do
        result when result in [:ok, {:error, :eexist}] ->
          File.chmod(path, 0o700)
          {:cont, :ok}

        {:error, reason} ->
          {:halt, {:error, "the directory #{path}: #{Storage.reason_words(reason)}"}}
      end
    end)
  end

  defp store_files(id) do
    case Storage.files() do
      {:ok, files} -> {:ok, Enum.filter(files, &(under?(&1, id) and not marker?(&1, id)))}
      {:error, reason} -> {:error, "the list of the store: #{Storage.reason_words(reason)}"}
    end
  end

  @doc """
  Deletes `organisation` from the database, as the root user `actor`, in
  one transaction (see the moduledoc). `code` is the code of the dry run,
  which the plan inside the transaction must still give; `nil` skips the
  check, for `bin/reapply-deletions`, which also has no actor and runs with
  no policy.

  Returns the counts of what went, or `{:error, :changed}`,
  `{:error, :running}`, or the error of a step: then nothing changed.
  """
  @spec delete(Ash.Resource.record(), Ash.Resource.record() | nil, String.t() | nil) ::
          {:ok, %{accounts: non_neg_integer, transfers_kept: non_neg_integer}}
          | {:error, :changed | :running | term}
  def delete(%Organisation{} = organisation, actor, code) do
    options = Correlation.start(if actor, do: [actor: actor], else: [authorize?: false])

    Organisation
    |> Ash.transact(fn -> delete_in_transaction(organisation, code, options) end)
    |> case do
      {:ok, {:ok, counts}} -> log_deletion(organisation, actor, counts)
      {:ok, {:refused, reason}} -> {:error, reason}
      {:error, reason} -> {:error, reason}
    end
  end

  defp log_deletion(organisation, actor, counts) do
    Logger.notice(
      "The organisation #{organisation.id} was deleted from the database" <>
        if(actor, do: " by the root user #{actor.id}", else: " again after a restore"),
      organisation_id: organisation.id
    )

    {:ok, counts}
  end

  defp delete_in_transaction(organisation, code, options) do
    id = organisation.id
    uuid = Ecto.UUID.dump!(id)

    Repo.query!("SELECT id FROM organisations WHERE id = $1 FOR UPDATE", [uuid])

    # A refusal changed nothing, and ends the transaction with no error.
    with {:ok, plan} <- plan(organisation),
         :ok <- same_code(plan, code),
         :ok <- if(running?(plan), do: {:refused, :running}, else: :ok) do
      users = Accounts.alone_in(organisation)

      # The jobs first: one can name a transfer that goes.
      Repo.query!("DELETE FROM oban_jobs j WHERE j.state <> 'executing' AND #{@jobs}", [uuid])

      for sql <- [
            "DELETE FROM partnerships_versions WHERE version_source_id IN " <>
              "(SELECT id FROM partnerships WHERE #{@mine})",
            "DELETE FROM partnerships WHERE #{@mine}",
            "DELETE FROM transfers_versions WHERE version_source_id IN " <>
              "(SELECT id FROM transfers WHERE #{@mine} AND NOT #{@kept})",
            "DELETE FROM transfers WHERE #{@mine} AND NOT #{@kept}"
          ],
          do: Repo.query!(sql, [uuid])

      %{num_rows: sent} =
        Repo.query!(
          "UPDATE transfers SET from_organisation_id = NULL, from_name = $2 " <>
            "WHERE from_organisation_id = $1 AND #{@kept}",
          [uuid, organisation.name]
        )

      %{num_rows: received} =
        Repo.query!(
          "UPDATE transfers SET to_organisation_id = NULL, to_name = $2 " <>
            "WHERE to_organisation_id = $1 AND #{@kept}",
          [uuid, organisation.name]
        )

      for sql <- [
            "DELETE FROM remote_partners_versions WHERE version_source_id IN " <>
              "(SELECT id FROM remote_partners WHERE organisation_id = $1)",
            "DELETE FROM remote_partners WHERE organisation_id = $1",
            "DELETE FROM refuge_keys WHERE organisation_id = $1",
            "DELETE FROM fault_samples WHERE organisation_id = $1",
            "UPDATE faults SET last_organisation_id = NULL WHERE last_organisation_id = $1"
          ],
          do: Repo.query!(sql, [uuid])

      with :ok <- forget_accounts(users, options) do
        # The schema takes its foreign keys to the users with it.
        Repo.query!(~s|DROP SCHEMA "org_#{id}" CASCADE|)
        Repo.query!("DELETE FROM organisations_versions WHERE version_source_id = $1", [uuid])

        case Accounts.destroy_organisation(organisation, options) do
          :ok -> {:ok, %{accounts: length(users), transfers_kept: sent + received}}
          {:error, error} -> {:error, error}
        end
      end
    end
  end

  defp same_code(_plan, nil), do: :ok

  defp same_code(plan, code),
    do: if(code(plan) == code, do: :ok, else: {:refused, :changed})

  defp forget_accounts(users, options) do
    Enum.reduce_while(users, :ok, fn user, :ok ->
      case Privacy.forget_account(user, options) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  @doc """
  Deletes the files of the organisation with the id `id` from the store,
  after the commit of `delete/3`: it writes the marker of the deletion
  first, and keeps a marker that is there, and then deletes each other
  key under the id. `root_user_id` is the id of the root user who
  deletes, or `nil`. Returns the files that it deleted and their size.
  """
  @spec finish(String.t(), String.t() | nil) ::
          {:ok, %{count: non_neg_integer, bytes: non_neg_integer}} | {:error, term}
  def finish(id, root_user_id) when is_binary(id) do
    with :ok <- write_marker(id, root_user_id),
         {:ok, files} <- Storage.files() do
      mine = Enum.filter(files, &(under?(&1, id) and not marker?(&1, id)))

      Enum.reduce_while(mine, {:ok, %{count: 0, bytes: 0}}, fn {key, size}, {:ok, sum} ->
        case Storage.delete(key) do
          :ok -> {:cont, {:ok, %{count: sum.count + 1, bytes: sum.bytes + size}}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    end
  end

  defp write_marker(id, root_user_id) do
    key = Storage.deletion_marker_key(id)

    case Storage.get(key) do
      {:ok, _bytes} ->
        :ok

      {:error, :not_found} ->
        body = %{
          "organisation_id" => id,
          "deleted_on" => Date.to_iso8601(Date.utc_today()),
          "root_user_id" => root_user_id
        }

        Storage.put(key, Jason.encode!(body), "application/json")

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Deletes `files/<id>/` of the backup directory of `RESCORD_BACKUP_DIR`
  (ADR 0050, ADR 0138): `{:deleted, path}`, `{:absent, path}` when it has
  no such directory, `{:kept, path, reason}` when the server cannot delete
  it, or `:no_dir` when the setting is not there.
  """
  @spec clean_backup(String.t()) ::
          {:deleted | :absent, Path.t()} | {:kept, Path.t(), term} | :no_dir
  def clean_backup(id) when is_binary(id) do
    case Application.get_env(:rescord, :backup_dir) do
      dir when dir in [nil, ""] ->
        :no_dir

      dir ->
        path = Path.join([dir, "files", id])

        cond do
          not File.exists?(path) ->
            {:absent, path}

          true ->
            case File.rm_rf(path) do
              {:ok, _paths} -> {:deleted, path}
              {:error, reason, _file} -> {:kept, path, reason}
            end
        end
    end
  end

  @doc """
  Deletes again each organisation whose marker of a deletion is in the
  store and whose row the database holds, after the restore of a dump
  from before the deletion, with no export and no actor; and deletes the
  files under the id of each marker. It prints nothing. Returns how many
  organisations it deleted again, and how many it could not.
  """
  @spec reapply() :: {:ok, %{deleted: non_neg_integer, failed: non_neg_integer}} | {:error, term}
  def reapply do
    with {:ok, files} <- Storage.files() do
      counts =
        for {name, _size} <- files,
            Storage.deletion_marker?(name),
            [id, _deleted] = String.split(name, "/"),
            reduce: %{deleted: 0, failed: 0} do
          counts ->
            case reapply_one(id) do
              :deleted -> Map.update!(counts, :deleted, &(&1 + 1))
              :as_it_was -> counts
              :failed -> Map.update!(counts, :failed, &(&1 + 1))
            end
        end

      {:ok, counts}
    end
  end

  defp reapply_one(id) do
    case Ash.get(Organisation, id, authorize?: false, not_found_error?: false) do
      {:ok, %Organisation{} = organisation} ->
        with {:ok, _counts} <- delete(organisation, nil, nil),
             {:ok, _files} <- finish(id, nil) do
          :deleted
        else
          {:error, reason} ->
            Rescord.Log.failure(:error, "An organisation was not deleted again", reason)
            :failed
        end

      _none ->
        case finish(id, nil) do
          {:ok, _files} ->
            :as_it_was

          {:error, reason} ->
            Rescord.Log.failure(:error, "The files of a deleted organisation stayed", reason)
            :failed
        end
    end
  end

  @doc "Whether a job of the plan runs now: then the deletion refuses."
  @spec running?(t) :: boolean
  def running?(%__MODULE__{jobs: jobs}), do: Enum.any?(jobs, &match?({_, :running, _}, &1))

  @doc """
  The dry run in lines of text, with the code at the end. It holds counts,
  the short names of the partners and the names of the organisation, and no
  name of a person or a resident.
  """
  @spec format(t) :: String.t()
  def format(%__MODULE__{organisation: nil} = plan) do
    """
    No organisation of this database has the id #{plan.id}. A deletion of it stopped after its commit, or a run before this one finished.

    Files in the store under #{plan.id}/: #{files_words(plan.files)}. The deletion deletes them, and writes the marker #{Storage.deletion_marker_key(plan.id)}.

    The code of this dry run: #{code(plan)}
    """
  end

  def format(%__MODULE__{} = plan) do
    organisation = plan.organisation

    [
      "The organisation #{organisation.name} (#{organisation.short_name}), with the id #{plan.id}.",
      "",
      "In its schema org_#{plan.id}, which goes:",
      schema_lines(plan.schema),
      "",
      "Members: #{plan.members} now, and #{plan.former} former.",
      "Accounts that go, of people who are a member of no other organisation and no root user: " <>
        "#{plan.accounts}.",
      "Each other account stays, and no email goes to anybody.",
      "",
      "In the shared tables:",
      lines(plan.shared, &shared_line/1, "  no row"),
      "",
      "Files in the store under #{plan.id}/: #{files_words(plan.files)}. They go.",
      "",
      "Jobs of the organisation:",
      lines(plan.jobs, fn {worker, state, jobs} -> "  #{worker}: #{jobs} #{state}" end, "  none"),
      if(running?(plan),
        do: "A job of the organisation runs now: the deletion refuses until it ends."
      ),
      "",
      "Partners on this server, by short name, and the transfers that stay with each:",
      lines(plan.partners, fn {short_name, stays} -> "  #{short_name}: #{stays}" end, "  none"),
      "Partners on other servers: #{plan.remote_partners}. Rescord cannot tell them; " <>
        "the transfer files that they imported stay there.",
      "",
      backups(plan.id),
      "",
      cannot_reach(),
      "",
      "The code of this dry run: #{code(plan)}"
    ]
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n")
  end

  @doc "What stays in the backups after a deletion (ADR 0050, ADR 0138), in lines."
  @spec backups(String.t()) :: [String.t()]
  def backups(id) do
    [
      "What stays in the backups:",
      "  Each dump from before holds the organisation until it is older than",
      "  RESCORD_BACKUP_KEEP_DAYS.",
      "  The files of a backup directory, in files/#{id}/, stay until",
      "  someone deletes them. With RESCORD_BACKUP_DIR set and writable, the deletion",
      "  deletes them there; otherwise it prints the path.",
      "  A bucket of S3 keeps old versions as long as its provider does.",
      "  A restore with bin/restore deletes the organisation again (bin/reapply-deletions)."
    ]
  end

  @doc "What a deletion cannot reach (ADR 0138), in lines."
  @spec cannot_reach() :: [String.t()]
  def cannot_reach do
    [
      "What Rescord cannot reach: the exports and the reports that people downloaded, transfer",
      "files on other servers, hosted calendars that copied a feed, the provider of the assistant,",
      "the mail provider, and the log, which holds ids only."
    ]
  end

  defp lines([], _line, empty), do: [empty]
  defp lines(items, line, _empty), do: Enum.map(items, line)

  defp schema_lines(schema) do
    {full, empty} = Enum.split_with(schema, fn {_table, rows} -> rows > 0 end)

    Enum.map(full, fn {table, rows} -> "  #{table}: #{rows(rows)}" end) ++
      ["  #{tables(length(empty))} with no row"]
  end

  defp shared_line({table, goes, 0}), do: "  #{table}: #{go(goes)}"
  defp shared_line({table, 0, stays}), do: "  #{table}: #{stay(stays)}"
  defp shared_line({table, goes, stays}), do: "  #{table}: #{go(goes)}, #{stay(stays)}"

  defp go(1), do: "1 row goes"
  defp go(count), do: "#{count} rows go"
  defp stay(1), do: "1 row stays"
  defp stay(count), do: "#{count} rows stay"

  defp tables(1), do: "1 other table"
  defp tables(count), do: "#{count} other tables"

  defp rows(1), do: "1 row"
  defp rows(count), do: "#{count} rows"

  defp files_words(%{count: 1, bytes: bytes}), do: "1 file (#{Storage.size_words(bytes)})"

  defp files_words(%{count: count, bytes: bytes}),
    do: "#{count} files (#{Storage.size_words(bytes)})"

  # Each table of the schema of the organisation, with its rows. A temporal
  # table has a row for each version.
  defp schema_counts(id) do
    schema = "org_" <> id

    %{rows: tables} =
      Repo.query!(
        """
        SELECT table_name FROM information_schema.tables
        WHERE table_schema = $1 AND table_type = 'BASE TABLE' AND table_name <> 'schema_migrations'
        ORDER BY table_name
        """,
        [schema]
      )

    for [table] <- tables do
      %{rows: [[rows]]} = Repo.query!(~s|SELECT count(*) FROM "#{schema}"."#{table}"|)
      {table, rows}
    end
  end

  defp shared_counts(id) do
    for {table, goes, stays, _words} <- @shared,
        goes || stays,
        counts = {table, where_count(table, goes, id), where_count(table, stays, id)},
        counts != {table, 0, 0},
        do: counts
  end

  defp where_count(_table, nil, _id), do: 0

  defp where_count(table, where, id),
    do: count(~s|SELECT count(*) FROM "#{table}" WHERE #{where}|, id)

  defp count(sql, id) do
    %{rows: [[count]]} = Repo.query!(sql, [Ecto.UUID.dump!(id)])
    count
  end

  defp job_counts(id) do
    %{rows: rows} =
      Repo.query!(
        "SELECT j.worker, j.state, count(*) FROM oban_jobs j WHERE #{@jobs} GROUP BY 1, 2",
        [Ecto.UUID.dump!(id)]
      )

    rows
    |> Enum.map(fn [worker, state, count] -> {worker, job_state(state), count} end)
    |> Enum.group_by(fn {worker, state, _count} -> {worker, state} end)
    |> Enum.map(fn {{worker, state}, rows} ->
      {worker, state, Enum.sum_by(rows, &elem(&1, 2))}
    end)
    |> Enum.sort()
  end

  defp job_state("executing"), do: :running
  defp job_state(state) when state in @waiting, do: :waiting
  defp job_state(_done), do: :finished

  # Each other refuge of this server that a partnership or a transfer that
  # stays names, by its short name, with the transfers that stay with it.
  defp partners(id) do
    uuid = Ecto.UUID.dump!(id)

    other =
      "CASE WHEN from_organisation_id = $1 THEN to_organisation_id ELSE from_organisation_id END"

    %{rows: rows} =
      Repo.query!(
        """
        SELECT o.short_name, count(t.id)
        FROM (
          SELECT #{other} AS other_id FROM partnerships WHERE #{@mine}
          UNION
          SELECT #{other} FROM transfers WHERE #{@mine} AND #{@kept}
        ) AS p
        JOIN organisations o ON o.id = p.other_id
        LEFT JOIN transfers t
          ON #{kept_of("t")}
         AND ((t.from_organisation_id = $1 AND t.to_organisation_id = p.other_id)
           OR (t.to_organisation_id = $1 AND t.from_organisation_id = p.other_id))
        GROUP BY o.short_name
        ORDER BY o.short_name
        """,
        [uuid]
      )

    Enum.map(rows, fn [short_name, stays] -> {short_name, stays} end)
  end

  defp kept_of(alias),
    do:
      "(#{alias}.state = 'accepted' AND #{alias}.from_organisation_id IS NOT NULL " <>
        "AND #{alias}.to_organisation_id IS NOT NULL)"

  # The files of the organisation in the store, without the marker of a
  # deletion.
  defp files_of(id) do
    with {:ok, files} <- Storage.files() do
      mine = Enum.filter(files, &(under?(&1, id) and not marker?(&1, id)))
      {:ok, %{count: length(mine), bytes: Enum.sum_by(mine, &elem(&1, 1))}}
    end
  end

  defp under?({name, _size}, id), do: String.starts_with?(name, id <> "/")
  defp marker?({name, _size}, id), do: name == Storage.deletion_marker_key(id)
end
