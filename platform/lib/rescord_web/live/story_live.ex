defmodule RescordWeb.StoryLive do
  @moduledoc """
  The story of a resident, at `/o/<short name>/residents/<id>/story`
  (ADR 0128): what has happened to this resident, on one time line from
  its arrival to today, or to its departure.

  Lanes on one scale of days: where it lived (a row for each location),
  its conditions, its courses of medication with each dose given and each
  dose missed, and its journal entries as dots. Each measurement kind with
  two points or more is a line chart of the same days below. Each row has
  a link and a note in words, so the bars are decoration.

  The page reads only, as the member: `Rescord.Locations.homes_between/4`,
  `Rescord.Journal.episodes_of/2`, `courses/3`, `entries/2` and
  `series/2`, and `Rescord.Tasks.missed_doses/4`.
  """

  use RescordWeb, :live_view

  import RescordWeb.ChartComponents
  import RescordWeb.InsightComponents

  alias Rescord.{Accounts, Journal, Locations, Residents, Tasks}
  alias RescordWeb.{Chart, JournalWords, Locale, MeasurementWords}

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    options = [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]
    load = [load: [:name, arrival: [:arrived_on], departure: [:departed_on]]]

    with {:ok, _uuid} <- Ecto.UUID.cast(id),
         {:ok, %{} = resident} <- Residents.resident(id, load ++ options) do
      {:ok, socket |> assign(resident: resident) |> assign_story(options)}
    else
      _no_resident ->
        {:ok,
         socket
         |> put_flash(:error, "That resident is not in the register.")
         |> push_navigate(to: ~p"/o/#{socket.assigns.organisation.short_name}/residents")}
    end
  end

  defp assign_story(socket, options) do
    organisation = socket.assigns.organisation
    resident = socket.assigns.resident
    now = DateTime.utc_now()
    today = Accounts.today(organisation)
    {:ok, entries} = Journal.entries(resident.id, options)
    arrived_on = resident.arrival && resident.arrival.arrived_on
    departed_on = resident.departure && resident.departure.departed_on

    # From the arrival, or from the first entry for a resident with none.
    first =
      arrived_on ||
        entries
        |> Enum.map(&Accounts.local_date(organisation, &1.happened_at))
        |> Enum.min(Date, fn -> today end)

    last = Enum.max([departed_on || today, first], Date)
    {from, _} = Accounts.day_range(organisation, first)
    to = if departed_on, do: elem(Accounts.day_range(organisation, last), 1), else: now

    {:ok, homes} = Locations.homes_between(resident.id, from, to, options)
    {:ok, episodes} = Journal.episodes_of(resident.id, options)
    {:ok, courses} = Journal.courses(first, last, [resident: resident.id] ++ options)

    {:ok, missed} =
      Tasks.missed_doses(Enum.map(courses, & &1.id), first, last, [now: now] ++ options)

    {:ok, series} = Journal.series(resident.id, options)

    assign(socket,
      page_title: "The story of #{name(resident)}",
      first: first,
      last: last,
      from: from,
      to: to,
      goes_on?: is_nil(departed_on),
      homes: homes,
      episodes:
        Enum.filter(episodes, fn episode ->
          Date.compare(episode.started_on, last) != :gt and
            (is_nil(episode.ended_on) or Date.compare(episode.ended_on, first) != :lt)
        end)
        |> Enum.sort_by(&Date.to_gregorian_days(&1.started_on)),
      courses: Enum.map(courses, &Map.put(&1, :missed, Map.get(missed, &1.id, []))),
      entries:
        Enum.filter(
          entries,
          &(DateTime.compare(&1.happened_at, from) != :lt and
              DateTime.compare(&1.happened_at, to) == :lt)
        ),
      series: shown_series(series, from, to)
    )
  end

  # The series with two points or more in the time of the story.
  defp shown_series(series, from, to) do
    for one <- series,
        points =
          Enum.filter(
            one.points,
            &(DateTime.compare(&1.at, from) != :lt and DateTime.compare(&1.at, to) != :gt)
          ),
        length(points) > 1,
        do: %{one | points: points}
  end

  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  defp name(resident), do: resident.name || "a resident with no name"

  defp local(organisation), do: &Accounts.local_time(organisation, &1)

  # Mondays on a time of two months or less; else months, and on a phone
  # the month of each quarter.
  defp ticks(first, last) do
    if Date.diff(last, first) <= 62 do
      for date <- Date.range(first, last),
          Date.day_of_week(date) == 1,
          do: %{x: Chart.day_x(date, first, last), label: Locale.short_date(date)}
    else
      for {date, x} <- Chart.months(first, last),
          do: %{x: x, label: Locale.short_month(date), minor: rem(date.month, 3) != 1}
    end
  end

  defp span_of(organisation, from, to, assigns) do
    to_date = Accounts.local_date(organisation, DateTime.add(to, -1, :microsecond))
    from_date = Accounts.local_date(organisation, from)

    Map.put(
      Chart.span(from_date, to_date, assigns.first, assigns.last),
      :open,
      assigns.goes_on? and DateTime.compare(to, assigns.to) == :eq
    )
  end

  defp home_rows(assigns) do
    organisation = assigns.organisation

    assigns.homes
    |> Enum.group_by(& &1.location.id)
    |> Enum.sort_by(fn {_id, [time | _]} -> DateTime.to_unix(time.from, :microsecond) end)
    |> Enum.map(fn {id, [time | _] = times} ->
      %{
        id: "home-#{id}",
        name: time.location.name,
        href: ~p"/o/#{organisation.short_name}/housing/#{id}",
        note: times |> Enum.map(&time_words(organisation, &1, assigns)) |> Locale.list(),
        bars: Enum.map(times, &span_of(organisation, &1.from, &1.to, assigns))
      }
    end)
  end

  defp time_words(organisation, time, assigns) do
    from = Locale.date(Accounts.local_date(organisation, time.from))

    if assigns.goes_on? and DateTime.compare(time.to, assigns.to) == :eq,
      do: "since #{from}",
      else:
        "#{from} to #{Locale.date(Accounts.local_date(organisation, DateTime.add(time.to, -1, :microsecond)))}"
  end

  defp episode_rows(assigns) do
    short = assigns.organisation.short_name

    for episode <- assigns.episodes do
      %{
        id: "episode-#{episode.id}",
        name: to_string(episode.condition.label),
        href: ~p"/o/#{short}/residents/#{assigns.resident.id}/journal?episode=#{episode.id}",
        note: episode_words(episode),
        bars: [
          Map.put(
            Chart.span(
              episode.started_on,
              episode.ended_on || assigns.last,
              assigns.first,
              assigns.last
            ),
            :open,
            is_nil(episode.ended_on)
          )
        ]
      }
    end
  end

  defp episode_words(%{ended_on: nil} = episode),
    do: "Since #{Locale.date(episode.started_on)}, and it goes on."

  defp episode_words(episode),
    do: "#{Locale.date(episode.started_on)} to #{Locale.date(episode.ended_on)}."

  defp course_rows(assigns) do
    short = assigns.organisation.short_name
    local = local(assigns.organisation)

    for course <- assigns.courses do
      %{
        id: "course-#{course.id}",
        name: course.medication,
        href: ~p"/o/#{short}/residents/#{assigns.resident.id}/journal?entry=#{course.entry_id}",
        note: course_words(course),
        bars: [
          Map.put(
            Chart.span(
              course.starts_on,
              course.ends_on || assigns.last,
              assigns.first,
              assigns.last
            ),
            :open,
            is_nil(course.ends_on)
          )
        ],
        marks:
          Enum.map(
            course.given,
            &%{kind: "given", x: Chart.instant_x(local.(&1), assigns.first, assigns.last)}
          ) ++
            Enum.map(
              course.missed,
              &%{kind: "missed", x: Chart.instant_x(local.(&1), assigns.first, assigns.last)}
            )
      }
    end
  end

  defp course_words(course) do
    what =
      [course.dose, course.route && JournalWords.route(course.route)]
      |> Enum.reject(&(&1 in [nil, ""]))

    days =
      case {course.ends_on, Map.get(course, :course)} do
        {nil, :long_term} -> "long-term, from #{Locale.date(course.starts_on)}"
        {nil, _short_or_not_said} -> "from #{Locale.date(course.starts_on)}, with no last day"
        {ends_on, _course} -> "#{Locale.date(course.starts_on)} to #{Locale.date(ends_on)}"
      end

    given =
      case course.given do
        [] -> "No dose given"
        given -> Locale.count(length(given), "dose given", "doses given")
      end

    missed =
      case course.missed do
        [] -> ""
        missed -> ", #{Locale.count(length(missed), "dose", "doses")} due and not given"
      end

    Enum.join(what ++ [days], ", ") <> ". #{given}#{missed}."
  end

  defp entry_rows(assigns) do
    local = local(assigns.organisation)
    newest = hd(assigns.entries)
    oldest = List.last(assigns.entries)

    [
      %{
        id: "journal-entries",
        name: "Journal",
        href: ~p"/o/#{assigns.organisation.short_name}/residents/#{assigns.resident.id}/journal",
        note:
          "#{Locale.count(length(assigns.entries), "entry", "entries")}, from " <>
            "#{Locale.date(Accounts.local_date(assigns.organisation, oldest.happened_at))} to " <>
            "#{Locale.date(Accounts.local_date(assigns.organisation, newest.happened_at))}.",
        bars: [],
        marks:
          Enum.map(
            assigns.entries,
            &%{
              kind: "entry",
              x: Chart.instant_x(local.(&1.happened_at), assigns.first, assigns.last)
            }
          )
      }
    ]
  end

  defp summary(assigns) do
    span = Date.diff(assigns.last, assigns.first) + 1

    days =
      if assigns.goes_on?,
        do: "#{Locale.count(span, "day", "days")} from #{Locale.date(assigns.first)} to today",
        else:
          "#{Locale.count(span, "day", "days")} from #{Locale.date(assigns.first)} to " <>
            "#{Locale.date(assigns.last)}"

    "#{days}: " <>
      Locale.list([
        Locale.count(
          length(Enum.uniq_by(assigns.homes, & &1.location.id)),
          "location",
          "locations"
        ),
        Locale.count(length(assigns.episodes), "condition", "conditions"),
        Locale.count(length(assigns.courses), "course of medication", "courses of medication"),
        Locale.count(length(assigns.entries), "journal entry", "journal entries")
      ]) <> "."
  end

  defp chart_points(series, organisation) do
    date = MeasurementWords.date_of(series, organisation)

    for point <- series.points do
      %{
        id: point.entry_id,
        at: point.at,
        value: point.value,
        label: "#{date.(point.at)}: #{MeasurementWords.shown(series, point)}"
      }
    end
  end

  # The scale of the values of a series, on the days of the story.
  defp series_scale(points, assigns),
    do: %{Chart.scale(points) | from: assigns.from, to: assigns.to}

  defp unit_words(%{unit_label: nil}), do: ""
  defp unit_words(%{unit_label: label}), do: ", in #{label}"

  @impl true
  def render(assigns) do
    assigns = assign(assigns, ticks: ticks(assigns.first, assigns.last))

    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      organisation={@organisation}
      inbox={@inbox}
      ruby={@ruby?}
      section={:residents}
    >
      <.header icon={Icons.section(:insights)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/residents"}>Residents</:crumb>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/residents/#{@resident.id}"}>
          {name(@resident)}
        </:crumb>
        The story of {name(@resident)}
        <:subtitle>
          Where {name(@resident)} lived, its conditions, its medication and its journal, on one
          time line
        </:subtitle>
      </.header>

      <p>{summary(assigns)}</p>
      <.key items={[
        {"open", "Goes on"},
        {"given", "A dose given"},
        {"missed", "A dose due and not given"},
        {"entry", "A journal entry"}
      ]} />

      <section aria-labelledby="homes-heading">
        <h2 id="homes-heading">Where {name(@resident)} lived</h2>
        <.timeline
          :if={@homes != []}
          id="homes"
          label="The locations"
          summary={"A bar for each time in a location, with its group or on its own. #{Locale.count(length(Enum.uniq_by(@homes, & &1.location.id)), "location", "locations")}."}
          ticks={@ticks}
          rows={home_rows(assigns)}
        />
        <p :if={@homes == []}>No location is recorded for this time.</p>
      </section>

      <section aria-labelledby="episodes-heading">
        <h2 id="episodes-heading">Conditions</h2>
        <.timeline
          :if={@episodes != []}
          id="episodes"
          label="The conditions"
          summary={"A bar from the diagnosis of each condition to the day it was resolved. #{Locale.count(length(@episodes), "condition", "conditions")}."}
          ticks={@ticks}
          rows={episode_rows(assigns)}
        />
        <p :if={@episodes == []}>No condition is recorded for this time.</p>
      </section>

      <section aria-labelledby="courses-heading">
        <h2 id="courses-heading">Medication</h2>
        <.timeline
          :if={@courses != []}
          id="courses"
          label="The courses of medication"
          summary={"A bar for each course of medication, a tick for each dose given and a ring for each dose due and not given. #{Locale.count(length(@courses), "course", "courses")}."}
          ticks={@ticks}
          rows={course_rows(assigns)}
        />
        <p :if={@courses == []}>No course of medication runs in this time.</p>
      </section>

      <section aria-labelledby="entries-heading">
        <h2 id="entries-heading">Journal</h2>
        <.timeline
          :if={@entries != []}
          id="entries"
          label="The journal"
          summary={"A dot for each journal entry. #{Locale.count(length(@entries), "entry", "entries")}."}
          ticks={@ticks}
          rows={entry_rows(assigns)}
        />
        <p :if={@entries == []}>No journal entry in this time.</p>
      </section>

      <section :if={@series != []} aria-labelledby="measurements-heading">
        <h2 id="measurements-heading">Measurements</h2>
        <p>
          Each measurement kind with two measurements or more, on the same days as the lanes above.
        </p>
        <section :for={one <- @series} aria-labelledby={"series-#{one.kind_id}-heading"}>
          <h3 id={"series-#{one.kind_id}-heading"}>{one.label}</h3>
          <.line_chart
            id={"series-#{one.kind_id}"}
            title={"#{one.label} of #{name(@resident)}#{unit_words(one)}"}
            summary={MeasurementWords.summary(one, MeasurementWords.date_of(one, @organisation))}
            points={chart_points(one, @organisation)}
            scale={series_scale(chart_points(one, @organisation), assigns)}
            from={Locale.date(@first)}
            to={if @goes_on?, do: "Today", else: Locale.date(@last)}
          />
          <details id={"series-#{one.kind_id}-values"}>
            <summary>
              The values: {Locale.count(length(one.points), "measurement", "measurements")}
            </summary>
            <table>
              <caption>The measurements of {one.label} of {name(@resident)}</caption>
              <thead>
                <tr>
                  <th scope="col">When</th>
                  <th scope="col">{one.label}</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={point <- one.points}>
                  <th scope="row">{MeasurementWords.date_of(one, @organisation).(point.at)}</th>
                  <td data-label={one.label}>{MeasurementWords.shown(one, point)}</td>
                </tr>
              </tbody>
            </table>
          </details>
        </section>
      </section>
    </Layouts.app>
    """
  end
end
