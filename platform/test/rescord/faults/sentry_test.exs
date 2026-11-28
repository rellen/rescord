defmodule Rescord.Faults.Reporters.SentryTest do
  @moduledoc """
  The sender in the format of Sentry (ADR 0125): the envelope that it
  writes, what it sends and never sends, and the test of the page. Each
  send goes to a stub of `Req.Test`.

  The rule that it sends the route template, and never the path or the
  query string of a request, is held from end to end: a request with a
  token in its query, a fault in it, and the body that leaves.
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures

  require Rescord.Log

  alias Rescord.Faults
  alias Rescord.Faults.Collector
  alias Rescord.Faults.Reporters.Sentry
  alias Rescord.Log.Fault

  @sender Rescord.Faults.Reporters.Sentry

  setup do
    root = root!()
    Req.Test.set_req_test_to_shared()
    on_exit(&Req.Test.set_req_test_to_private/0)
    test = self()

    Req.Test.stub(@sender, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test, {:sent, conn, body})
      Plug.Conn.send_resp(conn, 200, ~s({"id":"x"}))
    end)

    {:ok, root: root}
  end

  defp on!(root) do
    {:ok, _settings} =
      Faults.save_dsn("https://publ1ckey@faults.example.org/prefix/42", actor: root)

    {:ok, _settings} = Faults.save_settings(%{reporters: [:store, :sentry]}, actor: root)
    start_supervised!({Collector, inline?: true})
  end

  defp lines(body), do: body |> String.split("\n") |> Enum.map(&JSON.decode!/1)

  test "an envelope goes to the address of the DSN, with the key in its header", %{root: root} do
    on!(root)

    ExUnit.CaptureLog.capture_log(fn ->
      Rescord.Log.failure(:error, "A fault to send", :refused)
    end)

    Collector.sync()

    assert_received {:sent, conn, body}
    assert conn.method == "POST"
    assert conn.host == "faults.example.org"
    assert conn.request_path == "/prefix/api/42/envelope/"
    assert conn.query_string == ""

    headers = Map.new(conn.req_headers)
    assert headers["content-type"] == "application/x-sentry-envelope"
    assert headers["x-sentry-auth"] =~ "sentry_version=7, sentry_key=publ1ckey,"

    assert [header, %{"type" => "event", "length" => length}, event] = lines(body)
    assert header["event_id"] == event["event_id"]
    assert byte_size(body |> String.split("\n") |> List.last()) == length
    assert event["event_id"] =~ ~r/\A[0-9a-f]{32}\z/
    assert event["platform"] == "elixir"
    assert event["level"] == "error"

    assert [%{"type" => ":refused", "value" => "A fault to send: :refused"}] =
             event["exception"]["values"]

    assert %{last_result: :ok, last_status: 200} = Faults.settings(actor: root)
  end

  test "sends the route template, and never the path, the query string or a person",
       %{root: root} do
    on!(root)
    organisation = organisation!(root, "Wattle Creek")
    secret = "t0ken-of-the-calendar-feed"

    # A request as Phoenix starts it: a path and a query with a token.
    conn =
      Plug.Test.conn(:get, "/o/#{organisation.short_name}/calendar.ics?token=#{secret}")
      |> Plug.Conn.put_req_header("user-agent", "Calendar of Fern")
      |> Plug.Conn.put_req_header("cookie", "session=#{secret}")

    ExUnit.CaptureLog.capture_log(fn ->
      task =
        Task.async(fn ->
          Logger.metadata(request_id: "F1request", organisation: organisation.id)
          RescordWeb.LogRoute.handle([:phoenix, :endpoint, :start], %{}, %{conn: conn}, nil)

          RescordWeb.LogRoute.handle(
            [:phoenix, :router_dispatch, :start],
            %{},
            %{conn: conn, route: "/o/:organisation/calendar.ics"},
            nil
          )

          Rescord.Log.failure(:warning, "A feed failed", %RuntimeError{message: secret},
            stacktrace: [
              {RescordWeb.CalendarFeedController, :show, [conn, %{"token" => secret}],
               [file: ~c"lib/rescord_web/controllers/calendar_feed_controller.ex", line: 10]}
            ]
          )
        end)

      Task.await(task)
      Collector.sync()
    end)

    assert_received {:sent, _conn, body}

    for never <- [
          secret,
          organisation.short_name,
          "Fern",
          "cookie",
          "token=",
          to_string(root.email)
        ] do
      refute body =~ never, "the body holds #{never}"
    end

    [_header, _item, event] = lines(body)
    assert event["transaction"] == "/o/:organisation/calendar.ics"
    assert event["tags"]["route"] == "/o/:organisation/calendar.ics"
    assert event["tags"]["request_id"] == "F1request"
    assert event["tags"]["organisation"] == organisation.id

    assert [%{"stacktrace" => %{"frames" => [frame]}}] = event["exception"]["values"]

    assert frame == %{
             "module" => "RescordWeb.CalendarFeedController",
             "function" => "show/2",
             "filename" => "lib/rescord_web/controllers/calendar_feed_controller.ex",
             "lineno" => 10,
             "in_app" => true
           }
  end

  test "an event has the keys of this list, and no other" do
    fault =
      Fault.new(:warning, "A test", :refused, "Rescord.SomeModule.f/1", [
        {Rescord.SomeModule, :f, 1, [file: ~c"lib/x.ex", line: 3]}
      ])

    event =
      %Fault{fault | route: "/x/:id", organisation: "0a", request_id: "F1"} |> Sentry.event("ab")

    assert Enum.sort(Map.keys(event)) ==
             Enum.sort([
               :event_id,
               :timestamp,
               :platform,
               :level,
               :logger,
               :release,
               :fingerprint,
               :transaction,
               :tags,
               :exception
             ])

    assert Enum.sort(Map.keys(event.tags)) == [:organisation, :request_id, :route, :site, :source]
    refute Map.has_key?(event, :request)
    refute Map.has_key?(event, :user)
    refute Map.has_key?(event, :server_name)
  end

  test "a test of the page sends one fault, and notes what the receiver said", %{root: root} do
    {:ok, _settings} = Faults.save_dsn("https://publ1ckey@faults.example.org/42", actor: root)

    assert {:ok, %{test_result: :ok, test_status: 200}} = Faults.send_test(actor: root)
    assert_received {:sent, _conn, body}
    assert body =~ "A test of the faults"

    Req.Test.stub(@sender, &Plug.Conn.send_resp(&1, 429, ""))
    assert {:ok, %{test_result: :status, test_status: 429}} = Faults.send_test(actor: root)

    Req.Test.stub(@sender, &Req.Test.transport_error(&1, :econnrefused))
    assert {:ok, %{test_result: :unreachable}} = Faults.send_test(actor: root)
  end

  test "with no DSN, a test is refused and nothing is sent", %{root: root} do
    assert {:error, :no_dsn} = Faults.send_test(actor: root)
    refute_received {:sent, _conn, _body}
  end

  test "off by default: a fault goes to the store, and leaves nothing" do
    start_supervised!({Collector, inline?: true})

    ExUnit.CaptureLog.capture_log(fn ->
      Rescord.Log.failure(:error, "A fault to keep", :refused)
    end)

    Collector.sync()

    refute_received {:sent, _conn, _body}
  end
end
