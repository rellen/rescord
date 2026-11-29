defmodule RescordWeb.TransferWords do
  @moduledoc """
  The words of the partnerships and the transfers (ADR 0042): the state of
  each, the parts of a copy, and the facts of a copy, which is plain data
  with text keys (`Rescord.Transfers.Snapshot`).
  """

  alias RescordWeb.{JournalWords, ResidentWords}

  @parts [
    journal: "The other journal entries",
    stay: "The stay: the arrival, an absence and the departure",
    placements: "The placements",
    relations: "The families, the groups, the parents and the young",
    photos: "The photos, the albums and the profile picture"
  ]

  @doc "The parts that a sender can add, each with its words, in order."
  def parts, do: @parts

  @doc "The words of a part."
  def part(key), do: Keyword.fetch!(@parts, key)

  @doc "The part with the text of a field of a form, or `:error`. It makes no atom."
  def part_of(text) when is_binary(text) do
    case Enum.find(@parts, fn {key, _words} -> Atom.to_string(key) == text end) do
      {key, _words} -> {:ok, key}
      nil -> :error
    end
  end

  def part_of(_other), do: :error

  @doc """
  The name of the other refuge of a transfer, for the refuge
  `organisation`: a refuge of this server, a partner on another server, or
  a refuge that left this server (ADR 0138), whose name the transfer keeps.

      iex> RescordWeb.TransferWords.other(
      ...>   %{from_organisation_id: nil, from_organisation: nil, remote_partner: nil,
      ...>     to_organisation_id: "b", from_name: "Wattle Creek", to_name: nil},
      ...>   %{id: "b"}
      ...> )
      "Wattle Creek (no longer on this server)"
  """
  def other(transfer, organisation) do
    case Rescord.Transfers.other(transfer, organisation) do
      %{name: name} when is_binary(name) -> name
      _gone -> gone(left_name(transfer, organisation))
    end
  end

  @doc """
  The name of the refuge that sent a transfer, for the facts of its copy:
  the refuge, the partner on another server, or the name that the transfer
  keeps of a refuge that left this server (ADR 0138).
  """
  def sender(transfer) do
    case transfer.from_organisation || transfer.remote_partner do
      %{name: name} when is_binary(name) -> name
      _gone -> transfer.from_name || "the refuge that sent it"
    end
  end

  defp left_name(%{to_organisation_id: id} = transfer, %{id: id}), do: transfer.from_name
  defp left_name(transfer, _organisation), do: transfer.to_name

  defp gone(name) when is_binary(name), do: "#{name} (no longer on this server)"
  defp gone(_none), do: "A refuge that is no longer on this server"

  @doc """
  How far the files of a transfer that is sending got, such as
  `"120 of 300 files"` (ADR 0100).

      iex> RescordWeb.TransferWords.files_copied(%{files_copied: 1, files_total: 3})
      "1 of 3 files"
      iex> RescordWeb.TransferWords.files_copied(%{files_copied: 0, files_total: 1})
      "0 of 1 file"
  """
  def files_copied(%{files_copied: copied, files_total: 1}), do: "#{copied} of 1 file"
  def files_copied(%{files_copied: copied, files_total: total}), do: "#{copied} of #{total} files"

  @doc """
  Why the files of a transfer did not arrive, in words for the refuge that
  sent it (ADR 0100).
  """
  def failure(:file_missing),
    do:
      "A photo or a file of the resident is gone from this organisation. " <>
        "Send it again when the file is back, or withdraw it and send the resident again."

  def failure(:interrupted),
    do:
      "Rescord stopped while it sent the files, and did not start again. " <>
        "Send it again, or withdraw it."

  def failure(:store_refused),
    do:
      "Rescord could not reach the files, and stopped trying. " <>
        "Send it again, or withdraw it."

  def failure(_other), do: "The files did not arrive."

  @doc """
  Why the files of an import do not open yet, in words for the refuge that
  imported it, or `nil` when they open (issue 37).
  """
  def files_check(%{} = transfer) do
    cond do
      Rescord.Transfers.files_open?(transfer) ->
        nil

      is_nil(transfer.files_check_failure) ->
        "Rescord checks the files of the copy. They open when the check ends."

      true ->
        check_failure(transfer.files_check_failure)
    end
  end

  defp check_failure(:infected),
    do:
      "The virus scan found something harmful in a PDF of the copy, so its files stay closed. " <>
        "Decline the transfer, and tell the refuge that sent it."

  defp check_failure(:unscanned),
    do:
      "The virus scan did not answer, so the files of the copy stay closed. " <>
        "Check them again when the person who runs the server says that it answers."

  defp check_failure(_unreadable),
    do:
      "A photo or a file of the copy cannot be read, so its files stay closed. " <>
        "Decline the transfer, or ask the refuge that sent it for a new file."

  @doc "The state of a partnership or a transfer, in words, and its kind for a badge."
  def state(:asked), do: {"Asked", "info"}
  def state(:accepted), do: {"Accepted", "ok"}
  def state(:declined), do: {"Declined", "none"}
  def state(:ended), do: {"Ended", "none"}
  def state(:sending), do: {"Sending", "info"}
  def state(:failed), do: {"Not sent", "alert"}
  def state(:sent), do: {"Waits for an answer", "info"}
  def state(:withdrawn), do: {"Withdrawn", "none"}
  def state(:exported), do: {"Exported to a file", "ok"}
  def state(:active), do: {"Active", "ok"}

  @doc "A date of a copy, in words, or `nil`."
  def date(nil), do: nil

  def date(text) when is_binary(text) do
    case Date.from_iso8601(text) do
      {:ok, date} -> ResidentWords.date(date)
      _bad -> nil
    end
  end

  def date(_other), do: nil

  @doc "An instant of a copy, in words, in the time zone `zone`."
  def time(text, zone) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, instant, _offset} ->
        instant |> DateTime.shift_zone!(zone, Tz.TimeZoneDatabase) |> JournalWords.time()

      _bad ->
        nil
    end
  end

  def time(_text, _zone), do: nil

  @doc "A value of a copy that is a key of Rescord, such as `in_care`, in words."
  def value(nil), do: nil

  def value(text) when is_binary(text),
    do: text |> String.replace("_", " ") |> String.capitalize()

  def value(_other), do: nil

  @doc "The facts of an entry of a copy, in one line, or `nil`."
  def facts(%{"kind" => "measurement", "facts" => f}) do
    unit = if f["unit"], do: " #{f["unit"]}", else: ""
    "#{f["measure_kind"]}: #{f["value"]}#{unit}"
  end

  def facts(%{"kind" => "diagnosis", "facts" => f}),
    do: "Condition: #{f["condition"]}" <> certainty(f["certainty"])

  def facts(%{"kind" => "procedure", "facts" => f}), do: "Procedure: #{f["procedure"]}"

  def facts(%{"kind" => "vaccination", "facts" => f}) do
    case date(f["next_due_on"]) do
      nil -> "Vaccine: #{f["vaccine"]}"
      due -> "Vaccine: #{f["vaccine"]}, next due #{due}"
    end
  end

  def facts(%{"kind" => "prescription", "facts" => f}) do
    [
      f["medication"],
      f["dose"],
      value(f["route"]),
      days(f["starts_on"], f["ends_on"]),
      copy_course(f["course"])
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(", ")
  end

  def facts(%{"kind" => "dose", "facts" => f}) do
    case Enum.reject([f["medication"], f["amount"]], &is_nil/1) do
      [] -> nil
      parts -> Enum.join(parts, ": ")
    end
  end

  def facts(_entry), do: nil

  @doc """
  The state of a condition of a copy, as the kind of a state and its word:
  ruled out, resolved with a last day, and else suspected, chronic or
  ongoing (ADR 0131).
  """
  def condition_state(%{"certainty" => "ruled_out"}), do: {"none", "Ruled out"}
  def condition_state(%{"ended_on" => day}) when is_binary(day), do: {"ok", "Resolved"}
  def condition_state(%{"certainty" => "suspected"}), do: {"info", "Suspected"}
  def condition_state(%{"chronic" => true}), do: {"info", "Chronic"}
  def condition_state(_ongoing), do: {"info", "Ongoing"}

  @doc """
  The days and the note of a condition of a copy, in one line:
  `Since 3 November 2026 · left hind foot`.
  """
  def condition(%{} = condition) do
    days =
      case {date(condition["started_on"]), date(condition["ended_on"])} do
        {nil, _to} -> nil
        {from, nil} -> "Since #{from}"
        {from, to} -> "#{from} to #{to}"
      end

    [days, condition["note"]]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" · ")
  end

  @allergy_categories %{
    "medication" => "medication",
    "vaccine" => "vaccine",
    "food" => "food",
    "environment" => "surroundings",
    "other" => "other"
  }

  @doc """
  An allergy of a copy (ADR 0133) in one line, after its substance:
  `food · Swollen face · suspected · last on 3 May 2026`.

      iex> RescordWeb.TransferWords.allergy(%{"category" => "food", "certainty" => "ruled_out"})
      "food · ruled out"
  """
  def allergy(%{} = allergy) do
    [
      Map.get(@allergy_categories, allergy["category"]),
      allergy["reaction"],
      case allergy["certainty"] do
        "suspected" -> "suspected"
        "ruled_out" -> "ruled out"
        _confirmed -> nil
      end,
      date(allergy["last_reacted_on"]) && "last on #{date(allergy["last_reacted_on"])}"
    ]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" · ")
  end

  # Whether a prescription of a copy is a short course or long-term
  # (ADR 0132). A copy of an earlier server does not say.
  defp copy_course("short"), do: "short course"
  defp copy_course("long_term"), do: "long-term"
  defp copy_course(_not_said), do: nil

  # The certainty of a diagnosis of a copy, after its condition. A copy of
  # an earlier server has none, and a confirmed one needs no word.
  defp certainty("suspected"), do: ", suspected"
  defp certainty("ruled_out"), do: ", ruled out"
  defp certainty(_confirmed_or_none), do: ""

  defp days(nil, nil), do: nil
  defp days(from, nil), do: "from #{date(from)}"
  defp days(nil, to), do: "to #{date(to)}"
  defp days(from, to), do: "#{date(from)} to #{date(to)}"
end
