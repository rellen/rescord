defmodule Rescord.Tasks.Priority do
  @moduledoc """
  How soon a task must be done, beside its time (issue 46, ADR 0140): a
  fixed list (ADR 0025). An urgent task comes before the others of its
  day, on the pages and on the first page. A task and a routine are
  normal at first, and a routine gives its own to its tasks.

  `rank/1` gives the order: a third value is one line here and one in
  the calculation `rank` of `Rescord.Tasks.Task`.
  """

  use Ash.Type.Enum, values: [:urgent, :normal]

  @doc "The place of a priority in the order of the tasks: 0 comes first."
  @spec rank(atom) :: 0 | 1
  def rank(:urgent), do: 0
  def rank(:normal), do: 1
end
