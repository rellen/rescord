defmodule Rescord.Faults.Handler do
  @moduledoc """
  The one handler of `:logger` for the faults (ADR 0125, F2). It takes
  each event at `warning` or above that has a fault:

  - a line of `Rescord.Log.failure/4`, which carries a `Rescord.Log.Fault`
    in the metadata `rescord_fault`;
  - a crash report of a process (a GenServer, a task, a LiveView, a
    request of Bandit), whose metadata `crash_reason` holds the exception
    or the reason of the exit and the stack trace. It makes the fault with
    `Rescord.Log.Fault.from_crash/3`, which keeps no message of the report
    and no argument of a frame.

  Each other line, such as a warning of a library, is not a fault.

  It adds three fields of the metadata of the process: the id of the
  organisation, the id of the request, and `route`, the route template of
  the request or the page (`RescordWeb.LogRoute`). It reads no other field,
  and so never the path or the query string of a request.

  It runs in the process that logs, so it does little: it gives the fault
  to `Rescord.Faults.Collector` and returns. A fault inside it is dropped:
  a handler that raises is taken off by `:logger`. An event of the
  collector or of a reporter, which have the metadata `rescord_faults:
  :internal`, is not taken, so that a reporter that fails makes no new
  fault.
  """

  alias Rescord.Faults.Collector
  alias Rescord.Log.Fault

  @id :rescord_faults

  @doc "Adds the handler to `:logger`. A second call changes nothing."
  @spec attach() :: :ok
  def attach do
    case :logger.add_handler(@id, __MODULE__, %{level: :warning}) do
      :ok -> :ok
      {:error, {:already_exist, @id}} -> :ok
    end
  end

  @doc "Takes the handler off."
  @spec detach() :: :ok
  def detach do
    _removed = :logger.remove_handler(@id)
    :ok
  end

  @doc false
  # The callback of `:logger`.
  def log(%{level: level, meta: meta}, _config) do
    case fault(level, meta) do
      %Fault{} = fault -> Collector.take(fault)
      nil -> :ok
    end
  rescue
    _error -> :ok
  catch
    _kind, _reason -> :ok
  end

  @doc """
  The fault of an event, from its level and its metadata, or `nil`. The
  fault has the organisation, the request and the route of the metadata.
  """
  @spec fault(Logger.level(), map) :: Fault.t() | nil
  def fault(_level, %{rescord_faults: :internal}), do: nil

  def fault(_level, %{rescord_fault: %Fault{} = fault} = meta), do: with_context(fault, meta)

  def fault(level, %{crash_reason: {reason, stacktrace}} = meta) when is_list(stacktrace),
    do: level |> Fault.from_crash(reason, stacktrace) |> with_context(meta)

  def fault(_level, _meta), do: nil

  defp with_context(%Fault{} = fault, meta) do
    %Fault{
      fault
      | organisation: id(meta[:organisation]),
        request_id: id(meta[:request_id]),
        route: route(meta[:route])
    }
  end

  # An id of the log is a short text, an atom or a number, as
  # `Rescord.Log.context/1` keeps it.
  defp id(value) when is_binary(value) and byte_size(value) <= 200, do: value
  defp id(_other), do: nil

  # A template starts with a slash. A text with a `?` is no template.
  defp route("/" <> _rest = route) when byte_size(route) <= 300 do
    if String.contains?(route, "?"), do: nil, else: route
  end

  defp route(_other), do: nil
end
