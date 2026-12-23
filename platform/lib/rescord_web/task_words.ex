defmodule RescordWeb.TaskWords do
  @moduledoc """
  The words that a page uses for where a task is: overdue, due, done or
  skipped, and for when a routine repeats. A page never shows the atom of a
  value.
  """

  alias RescordWeb.ResidentWords

  @weekdays [
    {"Monday", 1},
    {"Tuesday", 2},
    {"Wednesday", 3},
    {"Thursday", 4},
    {"Friday", 5},
    {"Saturday", 6},
    {"Sunday", 7}
  ]

  @patterns [
    daily: "Each day",
    weekly: "On given days of the week",
    interval: "Every number of days",
    monthly: "Every number of months"
  ]

  @phases [
    overdue: {"Overdue", "alert"},
    due: {"Due", "info"},
    done: {"Done", "ok"},
    skipped: {"Skipped", "none"}
  ]

  @priorities [urgent: "Urgent", normal: "Normal"]

  @doc """
  The word for a priority (ADR 0140). A page shows "Urgent" as a state of
  the kind `alert` (`urgent?/1`), and nothing for a normal task.
  """
  def priority(value), do: Keyword.fetch!(@priorities, value)

  @doc "Whether a task or a routine is urgent, so a page marks it."
  def urgent?(%{priority: :urgent}), do: true
  def urgent?(_task), do: false

  @doc "The priorities as the options of a filter: the words, and the value as text."
  def priority_options, do: for({value, words} <- @priorities, do: {words, to_string(value)})

  @doc "The priorities that have words, for the test that holds them."
  def priorities, do: Keyword.keys(@priorities)

  @leads [
    {0, "At its time"},
    {15, "15 minutes before"},
    {60, "An hour before"},
    {1440, "A day before"}
  ]

  @doc """
  When a task reminds its members (ADR 0142): `15 minutes before`, or
  `nil` for no reminder.
  """
  def remind(nil), do: nil
  def remind(lead), do: @leads |> List.keyfind!(lead, 0) |> elem(1)

  @doc "The leads of a reminder as the options of a form: the words, and the minutes as text."
  def remind_options, do: for({lead, words} <- @leads, do: {words, Integer.to_string(lead)})

  @doc "The leads that have words, for the test that holds them."
  def leads, do: Enum.map(@leads, &elem(&1, 0))

  @doc "The word for a phase of a task."
  def phase(value), do: @phases |> Keyword.fetch!(value) |> elem(0)

  @doc "The kind of state that `<.state>` draws for a phase."
  def phase_kind(value), do: @phases |> Keyword.fetch!(value) |> elem(1)

  @doc """
  The states of a task as the choices of a filter: the words, and the value
  as text. Overdue is no state: it is a task that is due, past its time.
  """
  def state_options,
    do: for(state <- [:due, :done, :skipped], do: {phase(state), to_string(state)})

  @doc "The phases, for the test that holds the words."
  def phases, do: Keyword.keys(@phases)

  @doc """
  A day in words, with its day of the week, in the form of the locale of
  the page (ADR 0075): `Monday, 16 November 2026`.
  """
  def day(%Date{} = date), do: RescordWeb.Locale.day(date)

  @doc "A time of day, in the form of the locale of the page: `8:30 am`."
  def time(%DateTime{} = local), do: RescordWeb.Locale.time(local)
  def time(%Time{} = time), do: RescordWeb.Locale.time(time)

  @doc """
  When a step of a plan of care makes its tasks (ADR 0141), from day 0:
  `Day 10 at 9:00 am`, or `Days 1 to 3 at 9:00 am` for a step of several
  days in a row.
  """
  def step(%{day: day, days: 1, time: time}), do: "Day #{day} at #{time(time)}"

  def step(%{day: day, days: days, time: time}),
    do: "Days #{day} to #{day + days - 1} at #{time(time)}"

  @doc "The last day of a plan or a run, from day 0: the end of its last step."
  def last_day(steps), do: steps |> Enum.map(&(&1.day + &1.days - 1)) |> Enum.max(fn -> 0 end)

  @doc """
  Where a run of a plan stands on a day: stopped, finished after its last
  day, or running. The words, and the kind of state that `<.state>` draws.
  """
  def run_state(%{stopped_at: %DateTime{}}, _today), do: {"Stopped", "none"}

  def run_state(run, today) do
    if Date.before?(Date.add(run.starts_on, last_day(run.steps)), today),
      do: {"Finished", "none"},
      else: {"Running", "ok"}
  end

  @doc """
  What a page says of a routine that "New task" started (ADR 0150): where
  its first task is, from `Rescord.Tasks.first_time_of/3` as dates of the
  organisation.
  """
  def routine_started(title, {:made, date}),
    do: "The routine #{title} is started. Its first task is on #{day(date)}."

  def routine_started(title, {:later, date, days_ahead}),
    do:
      "The routine #{title} is started. Its first task is on #{day(date)}, and shows on this page #{days(days_ahead)} before."

  def routine_started(title, :none),
    do: "The routine #{title} is started. It has no task to make."

  @doc "The days of the week with their numbers: Monday is 1."
  def weekdays, do: @weekdays

  @doc "The patterns of a routine as the options of a select: the words, and the value as text."
  def pattern_options, do: for({value, words} <- @patterns, do: {words, to_string(value)})

  @doc "The patterns that have words, for the test that holds them."
  def patterns, do: Keyword.keys(@patterns)

  @doc """
  When a routine repeats, in words: `Each day`, `Each Monday and Friday`,
  `Every 3 days`, `Each month`, `Every 3 months`.
  """
  def pattern(%{pattern: :daily}), do: "Each day"

  def pattern(%{pattern: :weekly, weekdays: weekdays}) do
    names = for {name, number} <- @weekdays, number in weekdays, do: name
    "Each " <> join(names)
  end

  def pattern(%{pattern: :interval, every: 1, count_from: :last_done}),
    do: "1 day after the last task is done"

  def pattern(%{pattern: :interval, every: every, count_from: :last_done}),
    do: "#{every} days after the last task is done"

  def pattern(%{pattern: :interval, every: 1}), do: "Each day"
  def pattern(%{pattern: :interval, every: every}), do: "Every #{every} days"
  def pattern(%{pattern: :monthly, every: 1}), do: "Each month"
  def pattern(%{pattern: :monthly, every: every}), do: "Every #{every} months"

  @doc "The choices of the day from which a routine of every number of days counts."
  def count_from_options,
    do: [
      {"Its first day: the days do not move", "first_day"},
      {"The day when a member last finishes a task", "last_done"}
    ]

  @doc "The times of a routine: `8:00 am and 6:00 pm`."
  def times(times), do: times |> Enum.map(&time/1) |> join()

  @doc "The first and the last day of a routine: `From 16 November 2026`."
  def span(%{starts_on: starts_on, ends_on: nil}), do: "From #{ResidentWords.date(starts_on)}"

  def span(%{starts_on: starts_on, ends_on: ends_on}),
    do: "From #{ResidentWords.date(starts_on)} to #{ResidentWords.date(ends_on)}"

  @doc "A number of days: `1 day`, `14 days`."
  def days(1), do: "1 day"
  def days(number) when is_integer(number), do: "#{number} days"

  defp join([]), do: ""
  defp join([one]), do: one
  defp join(words), do: Enum.join(Enum.drop(words, -1), ", ") <> " and " <> List.last(words)
end
