defmodule Rescord.Faults.Collector do
  @moduledoc """
  Takes the faults of `Rescord.Faults.Handler`, and gives each one to each
  reporter that is on (ADR 0125, F2 and F3).

  - Its queue is bounded: with more than 1,000 faults waiting, a fault
    is dropped.
  - A fingerprint gets at most 10 reports in a minute. A fault past that
    is held back and counted, and the next report of the fingerprint, or
    the end of the minute, gives the count (`Rescord.Log.Fault`, `count`).
  - Each reporter takes each fault in a task of its own, under
    `Rescord.Faults.Tasks`, which is bounded too. A reporter that raises,
    fails or waits stops no other one, and writes no line: the tasks and
    this process have the metadata `rescord_faults: :internal`, which the
    handler skips.
  - It reads the settings at its start, each minute, and after a save of a
    root user (`refresh/0`).

  `config :rescord, Rescord.Faults.Collector, start?: false` starts no
  collector, which the tests do: a test starts one of its own.
  """

  use GenServer

  alias Rescord.Faults.{Reporters, Settings}
  alias Rescord.Log.Fault

  @queue_most 1_000
  @per_minute 10
  @minute 60_000

  @doc false
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc "Whether the application starts a collector."
  @spec start?() :: boolean
  def start?, do: Keyword.get(Application.get_env(:rescord, __MODULE__, []), :start?, true)

  @doc """
  Gives a fault to the collector, and returns at once. With no collector,
  or a full queue, the fault is dropped.
  """
  @spec take(Fault.t()) :: :ok
  def take(%Fault{} = fault) do
    with pid when is_pid(pid) <- Process.whereis(__MODULE__),
         {:message_queue_len, waiting} when waiting < @queue_most <-
           Process.info(pid, :message_queue_len) do
      GenServer.cast(pid, {:fault, fault})
    end

    :ok
  end

  @doc "Reads the settings again, on this node."
  @spec refresh() :: :ok
  def refresh do
    if pid = Process.whereis(__MODULE__), do: GenServer.cast(pid, :refresh)
    :ok
  end

  @doc "Waits until the collector took each fault that it got before. For the tests."
  @spec sync(GenServer.server()) :: :ok
  def sync(server \\ __MODULE__), do: GenServer.call(server, :sync)

  @impl true
  def init(opts) do
    Logger.metadata(rescord_faults: :internal)
    Process.send_after(self(), :minute, @minute)

    {:ok,
     %{
       settings: read_settings(Rescord.Faults.defaults()),
       # fingerprint => {reports in this minute, held back, last fault held back}
       seen: %{},
       inline?: Keyword.get(opts, :inline?, false),
       tasks: Keyword.get(opts, :tasks, Rescord.Faults.Tasks)
     }}
  end

  @impl true
  def handle_cast({:fault, %Fault{} = fault}, state) do
    {:noreply, accept(fault, state)}
  end

  def handle_cast(:refresh, state) do
    {:noreply, %{state | settings: read_settings(state.settings)}}
  end

  @impl true
  def handle_call(:sync, _from, state), do: {:reply, :ok, state}

  @impl true
  def handle_info(:minute, state) do
    Process.send_after(self(), :minute, @minute)

    for {_fingerprint, {_reports, held, %Fault{} = fault}} <- state.seen, held > 0 do
      report(%Fault{fault | count: held}, state)
    end

    {:noreply, %{state | seen: %{}, settings: read_settings(state.settings)}}
  end

  # The end of a task of a reporter.
  def handle_info(_message, state), do: {:noreply, state}

  defp accept(%Fault{fingerprint: fingerprint} = fault, state) do
    case Map.get(state.seen, fingerprint, {0, 0, nil}) do
      {reports, held, _last} when reports < @per_minute ->
        report(%Fault{fault | count: fault.count + held}, state)
        %{state | seen: Map.put(state.seen, fingerprint, {reports + 1, 0, nil})}

      {reports, held, _last} ->
        %{state | seen: Map.put(state.seen, fingerprint, {reports, held + fault.count, fault})}
    end
  end

  defp report(fault, %{settings: %Settings{} = settings} = state) do
    for key <- settings.reporters,
        reporter = Reporters.find(key),
        reporter != nil,
        reporter.ready?(settings) do
      run(fn -> reporter.report(fault, settings) end, state)
    end

    :ok
  end

  defp run(work, %{inline?: true}), do: safely(work)

  defp run(work, %{tasks: tasks}) do
    # A full supervisor drops the report.
    Task.Supervisor.start_child(tasks, fn ->
      Logger.metadata(rescord_faults: :internal)
      safely(work)
    end)
  end

  defp safely(work) do
    work.()
  rescue
    _error -> :error
  catch
    _kind, _reason -> :error
  end

  defp read_settings(fallback) do
    case Rescord.Faults.settings_for_collector() do
      {:ok, settings} -> settings
      :error -> fallback
    end
  end
end
