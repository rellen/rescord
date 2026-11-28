defmodule Rescord.FaultsTest do
  @moduledoc """
  The faults of the server (ADR 0125, issue 42): the handler of `:logger`
  that takes them, the collector, the fault store and its alerts, the
  settings, and the route template that each fault carries in place of a
  path.

  Not async: the handler and the collector are of the node. A test starts
  a collector of its own that runs each reporter in its own process
  (`inline?: true`), and finds the faults that it made by their words,
  as a test that runs at the same time may report faults too.
  """

  use Rescord.DataCase, async: false
  use Oban.Testing, repo: Rescord.Repo

  import Rescord.AccountsFixtures

  require Ash.Query
  require Rescord.Log

  alias Rescord.Faults
  alias Rescord.Faults.{Collector, Fault, Handler, Sample}
  alias Rescord.Log.Fault, as: LogFault

  doctest Rescord.Faults.Dsn

  setup do
    root = root!()
    collector = start_supervised!({Collector, inline?: true})
    {:ok, root: root, collector: collector}
  end

  # A fault of this test, through the one call, at a place of its own.
  defp report(words, error \\ :refused, level \\ :warning) do
    ExUnit.CaptureLog.capture_log(fn -> Rescord.Log.failure(level, words, error) end)
    Collector.sync()
  end

  defp stored(words) do
    Fault
    |> Ash.Query.filter(words == ^words)
    |> Ash.Query.load(:samples)
    |> Ash.read_one!(authorize?: false)
  end

  describe "the handler" do
    test "takes the fault of a line, with the organisation, the request and the route" do
      fault = LogFault.new(:warning, "A test", :refused, "Rescord.FaultsTest.a/0")

      meta = %{
        rescord_fault: fault,
        organisation: "0a1b2c",
        request_id: "F1a2b3c",
        route: "/o/:organisation/calendar.ics",
        request_path: "/o/wattle-creek/calendar.ics",
        query_string: "token=secret"
      }

      assert %LogFault{
               organisation: "0a1b2c",
               request_id: "F1a2b3c",
               route: "/o/:organisation/calendar.ics"
             } = taken = Handler.fault(:warning, meta)

      refute inspect(taken) =~ "secret"
      refute inspect(taken) =~ "wattle-creek"
    end

    test "keeps no route that is no template" do
      fault = LogFault.new(:warning, "A test", :refused, "Rescord.FaultsTest.a/0")

      for route <- ["/calendar.ics?token=secret", "calendar", %{path: "/x"}, nil] do
        assert %LogFault{route: nil} =
                 Handler.fault(:warning, %{rescord_fault: fault, route: route})
      end
    end

    test "makes a fault of a crash report, with no message and no argument" do
      stack = [
        {Rescord.Tasks, :generate, [%{name: "Fern"}, "a note"],
         [file: ~c"lib/rescord/tasks.ex", line: 12]},
        {:gen_server, :try_handle_cast, 3, [file: ~c"gen_server.erl", line: 1]}
      ]

      fault =
        Handler.fault(:error, %{
          crash_reason: {%RuntimeError{message: "Fern"}, stack},
          route: "/x/:id"
        })

      assert %LogFault{
               source: :crash,
               kind: "RuntimeError",
               site: "Rescord.Tasks.generate/2",
               words: "A process crashed in Rescord.Tasks.generate/2",
               route: "/x/:id"
             } = fault

      refute inspect(fault) =~ "Fern"
      refute inspect(fault) =~ "a note"
    end

    test "takes no plain line, and no line of the collector or a reporter" do
      fault = LogFault.new(:error, "A test", :refused, "Rescord.FaultsTest.a/0")

      assert Handler.fault(:warning, %{}) == nil
      assert Handler.fault(:error, %{rescord_fault: fault, rescord_faults: :internal}) == nil
    end

    test "is on, so a crash of a process reaches the collector" do
      ExUnit.CaptureLog.capture_log(fn ->
        {:ok, pid} = Task.start(fn -> raise "fault test crash" end)
        ref = Process.monitor(pid)
        assert_receive {:DOWN, ^ref, :process, ^pid, _reason}, 1_000
        # The crash report is written as the process stops.
        Process.sleep(100)
        Collector.sync()
      end)

      crashes =
        Fault
        |> Ash.Query.filter(source == :crash and kind == "RuntimeError")
        |> Ash.read!(authorize?: false)

      assert [%Fault{site: "Rescord.FaultsTest." <> _function} | _rest] = crashes
      refute inspect(crashes) =~ "fault test crash"
    end
  end

  describe "the store" do
    test "keeps one row for each place and kind, and counts it" do
      report("A fault of the store test")
      report("A fault of the store test")

      assert %Fault{count: 2, state: :open, level: :warning, kind: ":refused", samples: samples} =
               stored("A fault of the store test")

      assert length(samples) == 2
    end

    test "keeps the last 5 samples of a fault" do
      for _n <- 1..7, do: report("A fault with many samples")

      fault = stored("A fault with many samples")
      assert fault.count == 7
      assert length(fault.samples) == 5
      assert Ash.count!(Sample, authorize?: false) >= 5
    end

    test "holds back a fault past 10 in a minute, and counts it at the end of the minute",
         %{collector: collector} do
      for _n <- 1..14, do: report("A fault that floods")

      assert %Fault{count: 10} = stored("A fault that floods")

      send(collector, :minute)
      Collector.sync()

      assert %Fault{count: 14} = stored("A fault that floods")
    end

    test "deletes a fault that did not come for the days of the settings" do
      report("An old fault")
      fault = stored("An old fault")

      assert Faults.prune(DateTime.add(DateTime.utc_now(), 29, :day)) == :ok
      assert stored("An old fault")

      assert Faults.prune(DateTime.add(DateTime.utc_now(), 31, :day)) == :ok
      refute stored("An old fault")
      assert Ash.read!(Ash.Query.filter(Sample, fault_id == ^fault.id), authorize?: false) == []
    end
  end

  describe "the alerts" do
    setup %{root: root} do
      :ok = Rescord.Health.watch(true, actor: root)
      :ok
    end

    test "a new fault, and a resolved one that comes back, alert; a known or muted one does not",
         %{root: root} do
      report("A fault that alerts")
      assert_enqueued(worker: Rescord.Health.Workers.Alert, args: %{about: "faults"})
      Repo.delete_all(Oban.Job)

      report("A fault that alerts")
      refute_enqueued(worker: Rescord.Health.Workers.Alert)

      {:ok, _fault} = Faults.resolve_fault(stored("A fault that alerts"), actor: root)
      report("A fault that alerts")
      assert %Fault{state: :open} = stored("A fault that alerts")
      assert_enqueued(worker: Rescord.Health.Workers.Alert, args: %{about: "faults"})
      Repo.delete_all(Oban.Job)

      {:ok, _fault} = Faults.mute_fault(stored("A fault that alerts"), actor: root)
      report("A fault that alerts")
      assert %Fault{state: :muted, count: 4} = stored("A fault that alerts")
      refute_enqueued(worker: Rescord.Health.Workers.Alert)
    end

    test "send nothing when the settings say no", %{root: root} do
      {:ok, _settings} = Faults.save_settings(%{alert?: false}, actor: root)
      Collector.sync()

      report("A fault with no alert")
      assert stored("A fault with no alert")
      refute_enqueued(worker: Rescord.Health.Workers.Alert)
    end
  end

  describe "the settings" do
    test "a server with no row keeps its faults in the store, and alerts", %{root: root} do
      assert %{reporters: [:store], keep_days: 30, alert?: true} = Faults.settings(actor: root)
    end

    test "with no reporter on, nothing is kept", %{root: root} do
      {:ok, _settings} = Faults.save_settings(%{reporters: []}, actor: root)
      Collector.sync()

      report("A fault with no reporter")
      refute stored("A fault with no reporter")
    end

    test "only a root user reads or changes them, or the faults" do
      user = user!()

      assert {:error, _refused} = Faults.save_settings(%{reporters: []}, actor: user)
      assert Ash.read!(Fault, actor: user) == []
      assert Faults.settings(actor: user) == Faults.defaults()
    end

    test "the DSN is encrypted, its hint names the host and the project, and no version holds it",
         %{root: root} do
      {:ok, settings} = Faults.save_dsn("https://k3y0fthetest@faults.example.org/7", actor: root)

      assert settings.dsn_hint == "faults.example.org, project 7"

      [row] = Repo.query!("SELECT * FROM fault_settings").rows
      refute inspect(row) =~ "k3y0fthetest"

      versions = Repo.query!("SELECT changes FROM fault_settings_versions").rows
      refute inspect(versions) =~ "k3y0fthetest"
      refute inspect(versions) =~ "encrypted"

      assert {:ok, %{dsn_hint: nil}} = Faults.delete_dsn(actor: root)
    end

    test "a DSN that is not one, or goes over http to another machine, is refused in words",
         %{root: root} do
      for {dsn, words} <- [
            {"faults.example.org", "give a DSN such as https://key@host/1"},
            {"https://faults.example.org/7", "the DSN has no key before the @"},
            {"https://key@faults.example.org/", "the DSN ends with no number of a project"},
            {"http://key@faults.example.org/7", "a DSN goes only to an address with https://"}
          ] do
        assert {:error, error} = Faults.save_dsn(dsn, actor: root)
        assert [{:sentry_dsn, message}] = Faults.problems(error)
        assert message =~ words
      end

      assert {:ok, _settings} = Faults.save_dsn("http://key@localhost:8000/7", actor: root)
    end
  end
end
