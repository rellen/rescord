defmodule Rescord.Faults.Reporter do
  @moduledoc """
  A place that faults go to (ADR 0125, issue 42): the store of the server,
  a sender in the format of Sentry, or one that a later version adds.

  Each reporter gets the same `Rescord.Log.Fault` and the settings of the
  faults, and nothing else: not the line, not the metadata of the log, not
  the process, not the request. A fault holds no message of an error, no
  argument of a call, no path and no query string: a reporter that sends
  it off the server sends it as it is, and adds nothing of a request.

  `Rescord.Faults.Reporters` lists the reporters, and a root user turns
  each one on or off at `/root/faults`. `docs/faults.md` says how to add
  one.
  """

  alias Rescord.Faults.Settings
  alias Rescord.Log.Fault

  @doc "The key of the reporter in the settings, such as `:store`."
  @callback key() :: atom

  @doc "Its name on the page of a root user."
  @callback name() :: String.t()

  @doc "One sentence on the page: what it does, and where a fault goes."
  @callback description() :: String.t()

  @doc "Whether the settings have what it needs, such as an address."
  @callback ready?(Settings.t()) :: boolean

  @doc """
  Takes one fault. It runs in a process of `Rescord.Faults.Collector`,
  which stops it after a few seconds; a raise or an error there is not
  written to the log, and stops no other reporter.
  """
  @callback report(Fault.t(), Settings.t()) :: :ok | {:error, term}
end
