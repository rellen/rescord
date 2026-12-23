defmodule RescordWeb.RoutineFields do
  @moduledoc """
  The facts of a routine from the fields of a form, for the page of the
  routines and for "New task" (ADR 0150). Both name their fields the same,
  but for the first day and the first time of "New task".

  Ash reads each value: a pattern that it does not know is an error, and no
  atom.
  """

  import Shoddy.Strings, only: [non_blank: 1]

  alias Rescord.Accounts

  # A routine of a page has 4 times at most.
  @time_fields ~w(time_1 time_2 time_3 time_4)

  @doc "The names of the fields of the times of a routine, in order."
  def time_fields, do: @time_fields

  @doc "The facts for `Rescord.Tasks.start_routine/2` or `revise_routine/3`."
  def facts(fields) do
    %{
      title: non_blank(fields["title"]),
      note: non_blank(fields["note"]),
      priority: if(fields["urgent"] == "true", do: :urgent, else: :normal),
      remind_before: non_blank(fields["remind_before"]),
      kind_id: non_blank(fields["kind_id"]),
      assignee_ids: ticked(fields["assignee_ids"]),
      count_from: non_blank(fields["count_from"]),
      pattern: non_blank(fields["pattern"]),
      every: non_blank(fields["every"]),
      weekdays: ticked(fields["weekdays"]),
      times: for(field <- @time_fields, time = time(fields[field]), do: time),
      starts_on: non_blank(fields["starts_on"]),
      ends_on: non_blank(fields["ends_on"]),
      days_ahead: non_blank(fields["days_ahead"]),
      resident_ids: List.wrap(non_blank(fields["resident_id"])),
      group_ids: List.wrap(non_blank(fields["group_id"])),
      location_ids: List.wrap(non_blank(fields["location_id"]))
    }
  end

  @doc """
  The facts from the fields of "New task": its day is the first day of the
  routine, and its time the first time.
  """
  def from_task(fields),
    do:
      fields |> Map.merge(%{"starts_on" => fields["date"], "time_1" => fields["time"]}) |> facts()

  @doc """
  The refusal of a routine as "New task" says it: the problems of the page,
  and the errors of the form. A routine names its first day and its times,
  and the form shows each at the field, in the words that the person filled
  in.

      iex> error = Ash.Error.Changes.Required.exception(field: :starts_on)
      iex> RescordWeb.RoutineFields.task_refusal(%{errors: [error]})
      {["First day is required"], [date: {"First day is required", []}]}
  """
  def task_refusal(error) do
    problems = error |> Accounts.error_messages() |> Enum.map(&task_words/1)

    errors =
      for {field, message} <- Accounts.field_errors(error),
          do: {task_field(field), {task_words(message), []}}

    {problems, errors}
  end

  defp task_field(:starts_on), do: :date
  defp task_field(:times), do: :time
  defp task_field(field), do: field

  defp task_words("Starts on " <> rest), do: "First day " <> rest
  defp task_words("Times " <> rest), do: "Time " <> rest
  defp task_words("Ends on " <> rest), do: "Last day " <> rest
  defp task_words(message), do: message

  @doc """
  The values of the ticked boxes of a field: each text that the browser
  sent, without the empty one that stands for "none ticked".
  """
  def ticked(values),
    do: values |> List.wrap() |> Enum.filter(&is_binary/1) |> Enum.reject(&(&1 == ""))

  # A time of a form is `08:00`. A value that is no time stays as it is, and
  # Ash refuses it.
  defp time(value) do
    case non_blank(value) do
      nil -> nil
      <<_hour::binary-size(2), ":", _minute::binary-size(2)>> = short -> short <> ":00"
      other -> other
    end
  end
end
