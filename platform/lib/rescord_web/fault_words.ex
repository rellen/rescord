defmodule RescordWeb.FaultWords do
  @moduledoc """
  The words of the faults of the server (ADR 0125): the levels, the
  states, the sources, and what a send of the sender found.
  """

  @doc "The kind of a `<.state>` and the word of a level."
  @spec level(atom) :: {String.t(), String.t()}
  def level(:error), do: {"alert", "Error"}
  def level(:warning), do: {"info", "Warning"}

  @doc "The kind of a `<.state>` and the word of a state."
  @spec state(atom) :: {String.t(), String.t()}
  def state(:open), do: {"alert", "Open"}
  def state(:resolved), do: {"ok", "Resolved"}
  def state(:muted), do: {"none", "Muted"}

  @doc "Where a fault came from."
  @spec source(atom) :: String.t()
  def source(:code), do: "Reported by the code"
  def source(:crash), do: "A process crashed"

  @doc "What a send or a test of the sender found."
  @spec result(atom | nil, integer | nil) :: {String.t(), String.t()}
  def result(nil, _status), do: {"none", "Nothing sent yet"}
  def result(:ok, status), do: {"ok", "The receiver took it (#{status})"}
  def result(:status, status), do: {"alert", "The receiver answered #{status}"}
  def result(:unreachable, _status), do: {"alert", "No answer from the receiver"}
  def result(:sealed, _status), do: {"alert", "This server cannot open the DSN: type it again"}
  def result(:no_dsn, _status), do: {"alert", "No DSN: give one"}

  @doc "The number of open faults, for the root page."
  @spec summary(%{open: non_neg_integer, errors: non_neg_integer}) :: String.t()
  def summary(%{open: 0}), do: "none open"
  def summary(%{open: 1, errors: 1}), do: "1 open, an error"
  def summary(%{open: 1}), do: "1 open, a warning"
  def summary(%{open: open, errors: 0}), do: "#{open} open, all warnings"
  def summary(%{open: open, errors: 1}), do: "#{open} open, 1 of them an error"
  def summary(%{open: open, errors: errors}), do: "#{open} open, #{errors} of them errors"

  @doc "A time in UTC, such as 27 November 2026, 14:05 UTC."
  @spec time(DateTime.t() | nil) :: String.t()
  def time(nil), do: "never"
  def time(%DateTime{} = time), do: Calendar.strftime(time, "%-d %B %Y, %H:%M UTC")
end
