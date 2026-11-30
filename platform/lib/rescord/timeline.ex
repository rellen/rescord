defmodule Rescord.Timeline do
  @moduledoc """
  The timeline of a resident (`docs/domain.md`, section 5.6, ADR 0035 and
  issue 45): its journal entries together with the changes that Rescord
  recorded, newest first.

  A top-level boundary, as `Rescord.Attention` is (ADR 0065): each domain
  gives its part with a bound (`Rescord.Journal.changes/2`,
  `Rescord.Residents.changes/2` and `Rescord.Locations.changes/2`), and this
  module puts them together. It lives outside the journal so that it can
  read the tasks too, which depend on the journal.

  The resident decides, as ADR 0035 says: a person who cannot read it gets
  nothing.
  """

  use Boundary,
    top_level?: true,
    deps: [Rescord, Rescord.Accounts, Rescord.Journal, Rescord.Locations, Rescord.Residents]

  alias Rescord.{Journal, Locations, Residents}

  # The order of two events at one instant, the newest first: the name of
  # a new resident is before its arrival.
  @order [
    :name,
    :arrival,
    :placement,
    :group_member,
    :absence,
    :departure,
    :entry,
    :episode,
    :allergy
  ]

  @doc "The subjects of the events of a timeline."
  @spec subjects() :: [atom]
  def subjects, do: @order

  @doc """
  The events of the timeline of a resident, newest first.

  Each event has `subject`, `kind`, `at`, `record`, `user_id` and
  `correlation_id`, as `Rescord.Journal.changes/2` says. The options:

    * `:after` and `:before` - instants that the events are between;
    * `:limit` - at most how many events, the newest;
    * `:only` - the subjects to read;
    * `:kinds` - the kinds of journal entry to read.

  Each domain reads at most `:limit` events of each of its subjects, so the
  read has a bound however old the resident is. The other options go to
  each read: `:actor` and `:tenant`.
  """
  @spec events(String.t(), keyword) :: {:ok, [map]} | {:error, term}
  def events(resident_id, opts \\ []) do
    others = Keyword.delete(opts, :kinds)

    with {:ok, journal} <- Journal.changes(resident_id, opts) do
      events =
        (journal ++
           Residents.changes(resident_id, others) ++ Locations.changes(resident_id, others))
        |> Enum.sort_by(&{DateTime.to_unix(&1.at, :microsecond), order(&1.subject)}, :desc)

      {:ok, if(opts[:limit], do: Enum.take(events, opts[:limit]), else: events)}
    end
  end

  @page 100

  @doc """
  One page of the timeline of a resident (part 5 of issue 45): whole days
  of events, the newest first, and the day where the next page starts.

  Returns `{:ok, %{days: [{date, events}], next: date | nil}}`. A day is a
  day of the organisation. The options:

    * `:to` - the newest day of the page, or the newest event;
    * `:from` - the oldest day that a page reaches;
    * `:only` and `:kinds` - as `events/2` takes them.

  Each source reads at most #{@page} events before the end of `:to`, and
  the page takes the newest #{@page} of all of them. A source may have cut
  the oldest day of those, so the page drops it, and `next` is that day;
  when it is the only day, the page reads it whole. So a page never holds
  a part of a day, and its cost has a bound however old the resident is.
  """
  @spec page(String.t(), keyword) :: {:ok, %{days: [{Date.t(), [map]}], next: Date.t() | nil}}
  def page(resident_id, opts) do
    {to, opts} = Keyword.pop(opts, :to)
    {from, opts} = Keyword.pop(opts, :from)
    tenant = opts[:tenant]
    window = window(tenant, from, to)

    with {:ok, events} <- events(resident_id, opts ++ window ++ [limit: @page]) do
      days = days(events, tenant)

      cond do
        length(events) < @page ->
          {:ok, lined(days, nil)}

        length(days) > 1 ->
          {oldest, _cut} = List.last(days)
          {:ok, lined(Enum.drop(days, -1), oldest)}

        true ->
          [{day, _cut}] = days
          whole_day(resident_id, day, from, opts)
      end
    end
  end

  # The one day of a page, read whole, and the day of the newest event
  # before it.
  defp whole_day(resident_id, day, from, opts) do
    tenant = opts[:tenant]
    {start, _end} = window_of_day(tenant, day)

    with {:ok, events} <- events(resident_id, opts ++ window(tenant, day, day)),
         {:ok, older} <-
           events(resident_id, opts ++ window(tenant, from, nil) ++ [before: start, limit: 1]) do
      next =
        case older do
          [event] -> Rescord.Accounts.local_date(tenant, event.at)
          [] -> nil
        end

      {:ok, lined([{day, events}], next)}
    end
  end

  # The instants that a page of days is between: after the start of `from`
  # and before the end of `to`.
  defp window(tenant, from, to) do
    after_from =
      if from,
        do: [after: DateTime.add(elem(window_of_day(tenant, from), 0), -1, :microsecond)],
        else: []

    before_to = if to, do: [before: elem(window_of_day(tenant, to), 1)], else: []
    after_from ++ before_to
  end

  defp window_of_day(tenant, day), do: Rescord.Accounts.day_range(tenant, day)

  defp lined(days, next),
    do: %{days: for({day, events} <- days, do: {day, lines(events)}), next: next}

  # The head of a line: the subject that comes first in this order.
  @heads [
    :departure,
    :arrival,
    :entry,
    :episode,
    :allergy,
    :task,
    :placement,
    :group_member,
    :absence,
    :name
  ]

  @doc """
  The events of one day as lines, one for each act (part 4 of issue 45),
  the newest first.

  The events of an act have one `correlation_id` (ADR 0101). An event with
  none, from before that upgrade or from a gap, joins an act that has an
  event in the same second by the same person; an end, which has no
  person, joins an act of its second. Otherwise it is a line of its own.

  A line is `%{head: event, parts: [event], at: instant, user_id: id}`:
  its head is the event of the act whose subject comes first in a fixed
  order (a departure, an arrival, an entry, a change of a condition or of
  an allergy, a task, a placement, a group, an absence, a name), and the
  line takes its time and its person. The parts are the other events, in
  the same order.
  """
  @spec lines([map]) :: [map]
  def lines(events) do
    {with_id, without} = Enum.split_with(events, & &1.correlation_id)
    acts = with_id |> Enum.group_by(& &1.correlation_id) |> Map.values()
    {ends, others} = Enum.split_with(without, &is_nil(&1.user_id))
    acts = Enum.reduce(others ++ ends, acts, &join/2)

    acts
    |> Enum.map(&line/1)
    |> Enum.sort_by(&{DateTime.to_unix(&1.at, :microsecond), order(&1.head.subject)}, :desc)
  end

  # An event with no id joins the act with the nearest event of its second
  # by its person, or by anybody for an end; else it is an act of its own.
  defp join(event, acts) do
    nearest =
      acts
      |> Enum.with_index()
      |> Enum.flat_map(fn {act, index} ->
        for other <- act, same_second?(other, event), same_person?(other, event) do
          {abs(DateTime.diff(other.at, event.at, :microsecond)), index}
        end
      end)
      |> Enum.min(fn -> nil end)

    case nearest do
      {_distance, index} -> List.update_at(acts, index, &[event | &1])
      nil -> acts ++ [[event]]
    end
  end

  defp same_second?(one, other),
    do: DateTime.truncate(one.at, :second) == DateTime.truncate(other.at, :second)

  defp same_person?(_one, %{user_id: nil}), do: true
  defp same_person?(one, other), do: one.user_id == other.user_id

  defp line(act) do
    [head | parts] =
      Enum.sort_by(act, &{head_order(&1.subject), -DateTime.to_unix(&1.at, :microsecond)})

    %{head: head, parts: parts, at: head.at, user_id: head.user_id}
  end

  defp head_order(subject), do: Enum.find_index(@heads, &(&1 == subject)) || length(@heads)

  # The events by the day of the organisation, the newest day first, in the
  # order of the events.
  defp days(events, tenant) do
    events
    |> Enum.chunk_by(&Rescord.Accounts.local_date(tenant, &1.at))
    |> Enum.map(fn [first | _rest] = day ->
      {Rescord.Accounts.local_date(tenant, first.at), day}
    end)
  end

  defp order(subject), do: Enum.find_index(@order, &(&1 == subject))
end
