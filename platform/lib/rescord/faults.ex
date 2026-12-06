defmodule Rescord.Faults do
  @moduledoc """
  The faults of the server, and where they go (ADR 0125, issue 42).

  A fault is a `Rescord.Log.Fault`: a warning or an error that the code
  reported with `Rescord.Log.failure/4`, or a process that crashed. Each
  one holds only safe fields: no message of an error, no argument of a
  call, no path, no query string, no parameter of a request.

  ## The road of a fault

  1. `Rescord.Faults.Handler`, a handler of `:logger`, takes each line at
     `warning` or above that has a fault, or a crash report, and adds the
     ids of the organisation and of the request and the route template.
  2. `Rescord.Faults.Collector` takes it with a bounded queue, and holds
     back a fault that comes more than 10 times in a minute: the next
     report of it counts them.
  3. Each reporter that a root user turned on (`Rescord.Faults.Reporters`)
     gets the same fault, in a task of its own, so that a slow or failed
     one stops no other.

  ## The reporters

  - `Rescord.Faults.Reporters.Store`, on by default: the fault store in the
    database, `Rescord.Faults.Fault` and its samples, which `/root/faults`
    shows. A new fault, or a resolved one that came back, alerts the root
    users who watch the server (`Rescord.Health.alert_watchers/1`).
  - `Rescord.Faults.Reporters.Sentry`, off by default: an envelope of the
    format of Sentry to the DSN of the settings.

  The settings (`Rescord.Faults.Settings`) are one row for the server,
  which a root user sets at `/root/faults`. No setting of the faults is in
  the environment or in the application config (ADR 0068).
  """

  use Ash.Domain,
    otp_app: :rescord,
    extensions: [AshBoundary, AshPaperTrail.Domain]

  alias Rescord.Faults.{Collector, Fault, Reporters, Sample, Settings}

  require Ash.Query
  require Logger

  boundary do
    check aliases: true
    deps [Rescord, Rescord.Accounts, Rescord.Vault, Rescord.Health]

    exports [
      Rescord.Faults.Handler,
      Collector,
      Reporters,
      Rescord.Faults.Workers.Prune
    ]
  end

  paper_trail do
    include_versions? true
  end

  resources do
    resource Fault do
      define :fault_list, action: :list
      define :resolve_fault, action: :resolve
      define :mute_fault, action: :mute
      define :reopen_fault, action: :reopen
      define :forget_fault, action: :forget
    end

    resource Sample

    resource Settings do
      define :start_settings, action: :start
      define :change_settings, action: :change
      define :set_dsn, action: :set_dsn, args: [:sentry_dsn]
      define :forget_dsn, action: :forget_dsn
    end
  end

  @samples 5

  ## The settings

  @doc """
  The settings of the server, or a row that is not saved with the
  defaults, for a server whose root user saved nothing yet.
  """
  @spec settings(keyword) :: Settings.t()
  def settings(opts) do
    case Ash.read_one(Settings, opts) do
      {:ok, %Settings{} = settings} -> settings
      _none -> defaults()
    end
  end

  @doc "The settings of a server whose root user saved nothing."
  @spec defaults() :: Settings.t()
  def defaults, do: struct(Settings, reporters: [:store], keep_days: 30, alert?: true)

  @doc """
  The settings for the collector, with no actor. A fault of the database
  gives `:error`, so that the collector keeps what it had.
  """
  @spec settings_for_collector() :: {:ok, Settings.t()} | :error
  def settings_for_collector do
    case Ash.read_one(Settings, authorize?: false) do
      {:ok, %Settings{} = settings} -> {:ok, settings}
      {:ok, nil} -> {:ok, defaults()}
      {:error, _error} -> :error
    end
  rescue
    # The database of a new server has no table yet, or is not there.
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  @doc "Saves the reporters, the days and the alerts. The first save makes the row."
  @spec save_settings(map, keyword) :: {:ok, Settings.t()} | {:error, term}
  def save_settings(attributes, opts) do
    with {:ok, settings} <- row(opts),
         {:ok, settings} <- change_settings(settings, attributes, opts) do
      Collector.refresh()
      {:ok, settings}
    end
  end

  @doc "Sets the DSN of the sender in the format of Sentry."
  @spec save_dsn(String.t(), keyword) :: {:ok, Settings.t()} | {:error, term}
  def save_dsn(dsn, opts) do
    with {:ok, settings} <- row(opts),
         {:ok, settings} <- set_dsn(settings, dsn, opts) do
      Collector.refresh()
      {:ok, settings}
    end
  end

  @doc "Deletes the DSN. The sender sends nothing more."
  @spec delete_dsn(keyword) :: {:ok, Settings.t()} | {:error, term}
  def delete_dsn(opts) do
    with {:ok, settings} <- row(opts),
         {:ok, settings} <- forget_dsn(settings, opts) do
      Collector.refresh()
      {:ok, settings}
    end
  end

  # The row of the server, made when it is not there.
  defp row(opts) do
    case Ash.read_one(Settings, opts) do
      {:ok, %Settings{} = settings} ->
        {:ok, settings}

      {:ok, nil} ->
        case start_settings(opts) do
          {:ok, settings} -> {:ok, settings}
          # Two root users at once: the other one made it.
          {:error, _error} -> Ash.read_one(Settings, opts) |> found()
        end

      {:error, error} ->
        {:error, error}
    end
  end

  defp found({:ok, %Settings{} = settings}), do: {:ok, settings}
  defp found({:ok, nil}), do: {:error, :not_found}
  defp found(other), do: other

  @doc """
  "Send a test": a fault of no consequence to the sender in the format of
  Sentry, and its answer written on the settings.
  """
  @spec send_test(keyword) :: {:ok, Settings.t()} | {:error, term}
  def send_test(opts) do
    case row(opts) do
      {:ok, %Settings{dsn_hint: hint} = settings} when is_binary(hint) ->
        fault =
          Rescord.Log.Fault.new(
            :warning,
            "A test of the faults",
            :test,
            "Rescord.Faults.send_test/1"
          )

        {result, status} = Reporters.Sentry.outcome(Reporters.Sentry.post(fault, settings))
        Logger.info("A test of the sender of faults: #{result}")

        Ash.update(
          settings,
          %{tested_at: DateTime.utc_now(), test_result: result, test_status: status},
          action: :note_test,
          authorize?: false
        )

      {:ok, %Settings{}} ->
        {:error, :no_dsn}

      other ->
        other
    end
  end

  @doc "Writes what a send found, on the settings. A fault here is not reported."
  @spec note_send(Settings.t(), atom, integer | nil) :: :ok
  def note_send(%Settings{id: id} = settings, result, status) when is_binary(id) do
    Ash.update(
      settings,
      %{last_sent_at: DateTime.utc_now(), last_result: result, last_status: status},
      action: :note_send,
      authorize?: false
    )

    :ok
  end

  def note_send(_settings, _result, _status), do: :ok

  ## The fault store

  @doc """
  Writes a fault in the store: the row of its fingerprint, with `count`
  added, and a sample, of which the store keeps the last #{@samples}.
  Gives `{:ok, :new}` for a fault that was not there, `{:ok, :again}` for a
  resolved one that came back, and `{:ok, :known}` for each other one.
  """
  @spec store(Rescord.Log.Fault.t()) :: {:ok, :new | :again | :known} | {:error, term}
  def store(%Rescord.Log.Fault{} = fault) do
    before =
      Fault
      |> Ash.Query.filter(fingerprint == ^fault.fingerprint)
      |> Ash.read_one(authorize?: false)

    with {:ok, before} <- before,
         {:ok, row} <- Ash.create(Fault, row_of(fault, before), action: :add, authorize?: false),
         {:ok, _sample} <-
           Ash.create(Sample, sample_of(fault, row), action: :add, authorize?: false) do
      trim_samples(row)
      {:ok, change_of(before)}
    end
  end

  defp row_of(fault, before) do
    %{
      fingerprint: fault.fingerprint,
      level: fault.level,
      site: fault.site,
      kind: fault.kind,
      words: fault.words,
      reason: fault.reason,
      frames: fault.frames,
      source: fault.source,
      route: fault.route,
      last_at: fault.at || DateTime.utc_now(),
      last_organisation_id: fault.organisation,
      last_request_id: fault.request_id,
      state: state_after(before),
      by: fault.count
    }
  end

  # A resolved fault that comes back is open again; a muted one stays muted.
  defp state_after(%Fault{state: :muted}), do: :muted
  defp state_after(_before), do: :open

  defp change_of(nil), do: :new
  defp change_of(%Fault{state: :resolved}), do: :again
  defp change_of(%Fault{}), do: :known

  defp sample_of(fault, row) do
    %{
      fault_id: row.id,
      at: fault.at || DateTime.utc_now(),
      words: fault.words,
      reason: fault.reason,
      frames: fault.frames,
      route: fault.route,
      organisation_id: fault.organisation,
      request_id: fault.request_id
    }
  end

  defp trim_samples(%Fault{id: id}) do
    old =
      Sample
      |> Ash.Query.filter(fault_id == ^id)
      |> Ash.Query.sort(at: :desc, id: :desc)
      |> Ash.Query.offset(@samples)
      |> Ash.Query.select([:id])
      |> Ash.read!(authorize?: false)
      |> Enum.map(& &1.id)

    if old != [] do
      Sample
      |> Ash.Query.filter(id in ^old)
      |> Ash.bulk_destroy!(:forget, %{}, authorize?: false, strategy: [:atomic])
    end

    :ok
  end

  @doc "The faults, the last first. The policy lets only a root user read them."
  @spec faults(keyword) :: [Fault.t()]
  def faults(opts) do
    Fault
    |> Ash.Query.sort(last_at: :desc)
    |> Ash.read!(opts)
  end

  @doc "One fault with its samples, or `nil`."
  @spec fault(Ecto.UUID.t(), keyword) :: Fault.t() | nil
  def fault(id, opts) do
    case Ash.get(Fault, id, Keyword.put(opts, :load, :samples)) do
      {:ok, fault} -> fault
      {:error, _error} -> nil
    end
  end

  @doc """
  The event that the sender in the format of Sentry writes for a stored
  fault, as indented JSON, character for character but for its random id
  and its time: the page shows it, so that a root user sees each field
  that leaves the server.
  """
  @spec preview(Fault.t()) :: String.t()
  def preview(%Fault{} = row) do
    row
    |> as_fault()
    |> Reporters.Sentry.event("0123456789abcdef0123456789abcdef")
    |> Jason.encode!(pretty: true)
  end

  @doc "A stored fault as the `Rescord.Log.Fault` that a reporter gets."
  @spec as_fault(Fault.t()) :: Rescord.Log.Fault.t()
  def as_fault(%Fault{} = row) do
    %Rescord.Log.Fault{
      level: row.level,
      fingerprint: row.fingerprint,
      site: row.site,
      kind: row.kind,
      reason: row.reason,
      words: row.words,
      at: row.last_at,
      organisation: row.last_organisation_id,
      request_id: row.last_request_id,
      route: row.route,
      source: row.source,
      frames: Enum.map(row.frames, &frame/1)
    }
  end

  # A frame comes back from the database with keys of text.
  defp frame(frame) do
    %{
      module: frame["module"] || frame[:module],
      function: frame["function"] || frame[:function],
      file: frame["file"] || frame[:file],
      line: frame["line"] || frame[:line]
    }
  end

  @doc "How many faults are open, and how many of them are errors."
  @spec open_count(keyword) :: %{open: non_neg_integer, errors: non_neg_integer}
  def open_count(opts) do
    open = Fault |> Ash.Query.filter(state == :open) |> Ash.read!(opts)
    %{open: length(open), errors: Enum.count(open, &(&1.level == :error))}
  end

  @doc """
  Deletes each fault that did not come for `keep_days` of the settings,
  with its samples. The job `Rescord.Faults.Workers.Prune` runs it each
  night.
  """
  @spec prune(DateTime.t()) :: :ok | {:error, term}
  def prune(now \\ DateTime.utc_now()) do
    case settings_for_collector() do
      {:ok, settings} ->
        before = DateTime.add(now, -settings.keep_days, :day)

        Fault
        |> Ash.Query.filter(last_at < ^before)
        |> Ash.bulk_destroy(:forget, %{}, authorize?: false, strategy: [:atomic])
        |> case do
          %Ash.BulkResult{status: :success} -> :ok
          %Ash.BulkResult{errors: errors} -> {:error, errors}
        end

      :error ->
        {:error, :no_settings}
    end
  end

  @doc "Deletes each fault, at the wish of a root user."
  @spec forget_all(keyword) :: :ok | {:error, term}
  def forget_all(opts) do
    case Ash.bulk_destroy(Fault, :forget, %{}, Keyword.put(opts, :strategy, [:atomic])) do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end

  @doc """
  The problems of a failed save, as `{field, words}`, for the form. Each
  problem that names no field of the form has `nil`.
  """
  @spec problems(term) :: [{atom | nil, String.t()}]
  def problems(%{errors: errors}) when is_list(errors) do
    errors |> Enum.flat_map(&problem/1) |> Enum.uniq()
  end

  def problems(_error), do: [{nil, "That did not work"}]

  defp problem(%Ash.Error.Changes.Required{field: :sentry_dsn}),
    do: [{:sentry_dsn, "type the DSN"}]

  defp problem(%Ash.Error.Forbidden.Policy{}), do: [{nil, "You cannot do that"}]

  defp problem(%{field: field, message: message} = error)
       when is_atom(field) and not is_nil(field) and is_binary(message),
       do: [{field, with_values(message, Map.get(error, :vars))}]

  # An error of a hook in the transaction holds the errors of the action.
  defp problem(%{errors: [_ | _]} = inner), do: problems(inner)
  defp problem(_other), do: [{nil, "That did not work"}]

  # A message of Ash can name a value of the rule, as in `must be less than
  # or equal to %{max}`.
  defp with_values(message, vars) when is_list(vars) or is_map(vars) do
    Enum.reduce(vars, message, fn {key, value}, message ->
      String.replace(message, "%{#{key}}", to_string(value))
    end)
  end

  defp with_values(message, _vars), do: message
end
