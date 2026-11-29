defmodule Rescord.Health.Checks.OpenCourses do
  @moduledoc """
  C30 of issue 44 (ADR 0132), after the names of issue 38: a prescription
  that is a short course or does not say, has no last day, began more than
  30 days ago, and whose resident is in care or away. ADR 0122 counts such
  a prescription as running, so a course whose last day nobody wrote looks
  like lifelong tablets.

  A prescription began on its first day, or on the day of its entry when it
  names none. A resident is in care or away while it has no departure that
  holds now.

  The ids are those of the prescriptions.
  """

  use Rescord.Health.Check

  # The days after which a course with no last day counts (call 8 of issue
  # 44: a fixed number, not a setting).
  @days 30

  @impl true
  def name, do: :open_courses
  @impl true
  def scope, do: :organisation
  @impl true
  def cadence, do: :daily
  @impl true
  def title, do: "Courses of medication with no last day"

  @impl true
  def explain,
    do:
      "A prescription that is a short course, or does not say, has no last day and began " <>
        "more than #{@days} days ago. Correct the entry: give the last day, or mark the " <>
        "course long-term."

  @impl true
  def run(%{organisation: organisation, now: now} = context) do
    since = organisation |> Rescord.Accounts.local_date(now) |> Date.add(-@days)
    {from, _to} = Rescord.Accounts.day_range(organisation, since)

    query(
      """
      select p.id from #{table(context, "prescriptions")} p
      join #{table(context, "journal_entries")} e on e.id = p.entry_id
        and e.valid_at @> $1::timestamptz and e.archived_at is null
      join #{table(context, "residents")} r on r.id = e.resident_id
        and r.valid_at @> $1::timestamptz and r.archived_at is null
      where p.valid_at @> $1::timestamptz and p.archived_at is null
        and p.ends_on is null
        and (p.course is null or p.course = 'short')
        and (
          (p.starts_on is not null and p.starts_on < $2::date)
          or (p.starts_on is null and e.happened_at < $3::timestamptz)
        )
        and not exists (
          select 1 from #{table(context, "departures")} d
          where d.resident_id = r.id and d.valid_at @> $1::timestamptz
        )
      """,
      [now, since, from]
    )
    |> found(:fail)
  end
end
