defmodule RescordWeb.RosterWords do
  @moduledoc """
  The words of the roster (ADR 0139): the times of a shift, how many people
  it needs, and how many are on. A page never shows the atom of a value.
  """

  alias RescordWeb.{Locale, TaskWords}

  @doc """
  The times of a shift: `7:00 am to 9:00 am`, and `10:00 pm to 6:00 am the
  next day` for a shift whose end time is before its start time.
  """
  @spec times(map) :: String.t()
  def times(%{start_time: start_time, end_time: end_time}) do
    if Time.compare(end_time, start_time) == :gt,
      do: "#{TaskWords.time(start_time)} to #{TaskWords.time(end_time)}",
      else: "#{TaskWords.time(start_time)} to #{TaskWords.time(end_time)} the next day"
  end

  @doc "How many people a shift needs: `Needs 1 person`, `Needs 3 people`."
  @spec needed(pos_integer) :: String.t()
  def needed(count), do: "Needs #{Locale.count(count, "person", "people")}"

  @doc "How many people are on an occurrence of the shift: `Nobody yet`, or `2 of 3`."
  @spec filled(non_neg_integer, pos_integer) :: String.t()
  def filled(0, _needed), do: "Nobody yet"
  def filled(count, needed), do: "#{Locale.number(count)} of #{Locale.number(needed)}"
end
