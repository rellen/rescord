defmodule Rescord.Tasks.Lead do
  @moduledoc """
  The leads of a reminder, in minutes before the time of a task
  (ADR 0142): at its time, 15 minutes, an hour and a day before. A task, a
  routine and a step of a plan with no lead remind nobody.

  A module of its own, so that a resource reads the list when it compiles
  and the domain need not compile first.
  """

  @values [0, 15, 60, 1440]

  @doc "The leads, in minutes."
  @spec values() :: [non_neg_integer]
  def values, do: @values
end
