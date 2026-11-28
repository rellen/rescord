defmodule Rescord.Faults.Reporters.Sentry do
  @moduledoc """
  Sends each fault as an envelope of the format of Sentry (ADR 0125), to
  the DSN of the settings: Sentry, a Sentry of your own, GlitchTip, or any
  other receiver of the envelope. Off by default. It is written here over
  `Req`, with no package of Sentry, so that it sends what this module says
  and nothing more.

  An event holds the fields of the `Rescord.Log.Fault`, and nothing else:

  - `exception`: the kind of the error as its type, the words and the
    safe reason as its value, and the frames as module, function and
    arity, file and line, with no argument of a call;
  - `level`, `fingerprint`, `release`, `platform`, `logger`;
  - `transaction` and the tag `route`: the route template, such as
    `/o/:organisation/residents/:id`. Never the path or the query string
    of a request: a link can carry a token;
  - the tags `site` and `source`, and the ids of the organisation and the
    request, which find the lines of the log.

  It sends no request, no header, no parameter, no address, no user, no
  name of the server, no message of an error and no value of a variable.
  `Rescord.Faults.Reporters.SentryTest` holds that.

  It follows no redirect and tries one time. This is the one module that
  decrypts the DSN. `config :rescord, Rescord.Faults.Reporters.Sentry,
  req_options: [...]` adds options of `Req`, so that a test gives
  `plug: {Req.Test, Rescord.Faults.Reporters.Sentry}`.
  """

  @behaviour Rescord.Faults.Reporter

  alias Rescord.Faults.{Dsn, Settings}
  alias Rescord.Log.Fault

  @type result :: {:ok, 200..299} | {:status, integer} | :unreachable | :sealed | :no_dsn

  @tag_most 200

  @impl true
  def key, do: :sentry

  @impl true
  def name, do: "Sender in the format of Sentry"

  @impl true
  def description,
    do:
      "Sends each fault to the DSN that you give: Sentry, GlitchTip, or another receiver of " <>
        "the envelope. It sends the route template, never a path, a query string or a person."

  @impl true
  def ready?(%Settings{dsn_hint: hint}), do: is_binary(hint)

  @impl true
  def report(fault, %Settings{} = settings) do
    {result, status} = outcome(post(fault, settings))
    Rescord.Faults.note_send(settings, result, status)

    case result do
      :ok -> :ok
      failed -> {:error, failed}
    end
  end

  @doc "Sends one fault to the DSN of `settings`."
  @spec post(Fault.t(), Settings.t()) :: result
  def post(%Fault{} = fault, %Settings{} = settings) do
    with {:ok, text} <- dsn(settings),
         {:ok, dsn} <- parsed(text) do
      options =
        [
          url: dsn.url,
          body: envelope(fault),
          headers: [
            {"content-type", "application/x-sentry-envelope"},
            {"user-agent", "rescord/#{Rescord.version()}"},
            {"x-sentry-auth",
             "Sentry sentry_version=7, sentry_key=#{dsn.key}, sentry_client=rescord/#{Rescord.version()}"}
          ],
          redirect: false,
          retry: false,
          connect_options: [timeout: 5_000],
          receive_timeout: 10_000
        ]
        |> Keyword.merge(Keyword.get(config(), :req_options, []))

      case Req.post(options) do
        {:ok, %Req.Response{status: status}} when status in 200..299 -> {:ok, status}
        {:ok, %Req.Response{status: status}} -> {:status, status}
        {:error, _exception} -> :unreachable
      end
    end
  end

  @doc "The result of a send and its status, as the settings note them."
  @spec outcome(result) :: {atom, integer | nil}
  def outcome({:ok, status}), do: {:ok, status}
  def outcome({:status, status}), do: {:status, status}
  def outcome(:unreachable), do: {:unreachable, nil}
  def outcome(:sealed), do: {:sealed, nil}
  def outcome(:no_dsn), do: {:no_dsn, nil}

  defp parsed(text) do
    case Dsn.parse(text) do
      {:ok, dsn} -> {:ok, dsn}
      {:error, _words} -> :no_dsn
    end
  end

  defp dsn(%Settings{dsn_hint: nil}), do: :no_dsn

  defp dsn(settings) do
    case Ash.load(settings, :sentry_dsn, authorize?: false, context: %{rescord_vault: :open}) do
      {:ok, %{sentry_dsn: dsn}} when is_binary(dsn) -> {:ok, dsn}
      {:ok, %{sentry_dsn: nil}} -> :no_dsn
      _other -> :sealed
    end
  rescue
    # A value that cannot be opened raises out of `Ash.load/3`, and not
    # always the same error (see `Rescord.Ruby.LLM`).
    _error -> :sealed
  end

  @doc """
  The envelope of one fault: a header, the header of the item, and the
  event, one line each.
  """
  @spec envelope(Fault.t()) :: String.t()
  def envelope(%Fault{} = fault) do
    id = event_id()
    event = fault |> event(id) |> JSON.encode!()

    Enum.join(
      [
        JSON.encode!(%{event_id: id, sent_at: DateTime.to_iso8601(DateTime.utc_now())}),
        JSON.encode!(%{
          type: "event",
          content_type: "application/json",
          length: byte_size(event)
        }),
        event
      ],
      "\n"
    )
  end

  @doc "The event of one fault, as a map that becomes JSON. Each of its keys is here."
  @spec event(Fault.t(), String.t()) :: map
  def event(%Fault{} = fault, id) do
    %{
      event_id: id,
      timestamp: DateTime.to_iso8601(fault.at || DateTime.utc_now()),
      platform: "elixir",
      level: Atom.to_string(fault.level),
      logger: "rescord",
      release: "rescord@#{Rescord.version()}",
      fingerprint: [fault.fingerprint],
      transaction: fault.route,
      tags: tags(fault),
      exception: %{
        values: [
          exception_value(fault)
        ]
      }
    }
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
  end

  # Sentry wants no stack trace rather than one with no frame.
  defp exception_value(%Fault{frames: []} = fault),
    do: %{type: fault.kind, value: "#{fault.words}: #{fault.reason}"}

  defp exception_value(fault) do
    %{
      type: fault.kind,
      value: "#{fault.words}: #{fault.reason}",
      stacktrace: %{frames: frames(fault.frames)}
    }
  end

  defp tags(fault) do
    %{
      site: fault.site,
      source: Atom.to_string(fault.source),
      route: fault.route,
      organisation: fault.organisation,
      request_id: fault.request_id
    }
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new(fn {key, value} -> {key, String.slice(value, 0, @tag_most)} end)
  end

  # Sentry wants the frame that failed last; Erlang gives it first.
  defp frames(frames) do
    frames
    |> Enum.reverse()
    |> Enum.map(fn frame ->
      %{
        module: frame.module,
        function: frame.function,
        filename: frame.file,
        lineno: frame.line,
        in_app: in_app?(frame.module)
      }
      |> Map.reject(fn {_key, value} -> is_nil(value) end)
    end)
  end

  defp in_app?(module),
    do: module == "Rescord" or String.starts_with?(module, ["Rescord.", "RescordWeb"])

  defp event_id, do: 16 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower)

  defp config, do: Application.get_env(:rescord, __MODULE__, [])
end
