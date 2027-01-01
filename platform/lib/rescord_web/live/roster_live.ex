defmodule RescordWeb.RosterLive do
  @moduledoc """
  The roster of an organisation, at `/o/<short name>/roster` (ADR 0139):
  one week, day after day, with each occurrence of each shift, how many
  people are on, and who. A person signs up for an occurrence, for one day
  or for the same day of several weeks, and says that they cannot come. A
  person who keeps the roster puts a member on, and takes one off. Each
  role sees who is on (the maintainer, 28 November 2026).

  The week is in the address, `?week=2026-11-30` (ADR 0084): the Monday of
  the week, or of the week of a day that is not a Monday. With none, the
  page shows this week.

  The page reads again when the roster or the members change (ADR 0096).
  An event names an occurrence or a sign-up that the page shows, and the
  page finds it in what it read as the person: it never acts on an id
  alone. It makes no atom from what the browser sends.
  """

  use RescordWeb, :live_view

  import RescordWeb.RosterComponents

  alias Rescord.{Accounts, Rosters}
  alias RescordWeb.TaskWords

  @impl true
  def mount(_params, _session, socket) do
    role = socket.assigns.role

    {:ok,
     socket
     |> mark_read()
     |> LiveChanges.listen([Rosters, Accounts], &read_again/1)
     |> assign(
       page_title: "Roster",
       problems: [],
       monday: nil,
       can_sign_up?: Rosters.role_can_signup?(role, :sign_up),
       can_leave?: Rosters.role_can_signup?(role, :leave),
       can_put_on?: Rosters.role_can_signup?(role, :put_on),
       can_take_off?: Rosters.role_can_signup?(role, :take_off)
     )}
  end

  # The person has the roster in front of them, so a notification of a
  # shift that changed is read (ADR 0139). The count of the header follows.
  defp mark_read(socket) do
    if connected?(socket) do
      opts = [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]
      :ok = Rescord.Notifications.mark_roster_read(opts)

      if Map.has_key?(socket.assigns, :inbox),
        do: assign(socket, :inbox, Rescord.Notifications.unread_count(opts)),
        else: socket
    else
      socket
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    today = Accounts.today(socket.assigns.organisation)
    this_week = monday(today)

    monday =
      case Date.from_iso8601(params["week"] || "") do
        {:ok, date} -> monday(date)
        _not_a_date -> this_week
      end

    {:noreply,
     socket
     |> assign(monday: monday, this_week: this_week, page_title: "Roster")
     |> read_again()}
  end

  defp monday(date), do: Date.add(date, 1 - Date.day_of_week(date))

  defp options(socket) do
    [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]
  end

  # The week, the members and their names, as the person reads them.
  defp read_again(%{assigns: %{monday: nil}} = socket), do: socket

  defp read_again(socket) do
    options = options(socket)
    monday = socket.assigns.monday
    {:ok, occurrences} = Rosters.week(monday, options)
    {:ok, members} = Accounts.members([load: [:email]] ++ options)
    by_day = Enum.group_by(occurrences, & &1.day)

    assign(socket,
      now: DateTime.utc_now(),
      occurrences: occurrences,
      days: for(n <- 0..6, date = Date.add(monday, n), do: {date, Map.get(by_day, date, [])}),
      members: members |> Enum.map(&{to_string(&1.email), &1.user_id}) |> Enum.sort(),
      people: Accounts.labels(options)
    )
  end

  defp week_path(assigns, monday) do
    org = assigns.organisation.short_name

    if monday == assigns.this_week,
      do: ~p"/o/#{org}/roster",
      else: ~p"/o/#{org}/roster?#{[week: Date.to_iso8601(monday)]}"
  end

  # The occurrence of the page with a shift and a day that the browser sent.
  defp occurrence(socket, shift_id, day) when is_binary(shift_id) and is_binary(day) do
    Enum.find(
      socket.assigns.occurrences,
      &(&1.shift.id == shift_id and Date.to_iso8601(&1.day) == day)
    )
  end

  defp occurrence(_socket, _shift_id, _day), do: nil

  # A sign-up of the page, with its occurrence.
  defp signup(socket, id) when is_binary(id) do
    Enum.find_value(socket.assigns.occurrences, fn occurrence ->
      case Enum.find(occurrence.signups, &(&1.id == id)) do
        nil -> nil
        signup -> {occurrence, signup}
      end
    end)
  end

  defp signup(_socket, _id), do: nil

  # The number of weeks of a form, from the fixed list.
  defp weeks(text) do
    Enum.find(RescordWeb.RosterComponents.weeks(), 1, &(to_string(&1) == text))
  end

  defp when_words(occurrence), do: "#{occurrence.shift.name} on #{TaskWords.day(occurrence.day)}"

  defp days_words(1, occurrence), do: when_words(occurrence)

  defp days_words(count, occurrence),
    do: "#{occurrence.shift.name} on #{RescordWeb.Locale.count(count, "day", "days")}"

  @impl true
  def handle_event("sign_up", %{"shift_id" => shift_id, "day" => day} = params, socket) do
    case occurrence(socket, shift_id, day) do
      nil ->
        {:noreply, socket}

      occurrence ->
        occurrence.shift
        |> Rosters.sign_up(occurrence.day, weeks(params["weeks"]), options(socket))
        |> done(socket, &"You are signed up for #{days_words(&1, occurrence)}.")
    end
  end

  def handle_event(
        "put_on",
        %{"shift_id" => shift_id, "day" => day, "user_id" => user_id} = params,
        socket
      )
      when is_binary(user_id) do
    with %{} = occurrence <- occurrence(socket, shift_id, day),
         {email, id} <- Enum.find(socket.assigns.members, &(elem(&1, 1) == user_id)) do
      occurrence.shift
      |> Rosters.put_on(occurrence.day, id, weeks(params["weeks"]), options(socket))
      |> done(socket, &"#{email} is on #{days_words(&1, occurrence)}.")
    else
      _not_on_the_page -> {:noreply, socket}
    end
  end

  def handle_event("leave", %{"id" => id}, socket) do
    case signup(socket, id) do
      {occurrence, %{user_id: user_id} = signup} when user_id == socket.assigns.current_user.id ->
        signup
        |> Rosters.leave(options(socket))
        |> done(socket, fn _ -> "You are off #{when_words(occurrence)}." end)

      _not_yours ->
        {:noreply, socket}
    end
  end

  def handle_event("take_off", %{"signup_id" => id}, socket) do
    case signup(socket, id) do
      {occurrence, signup} ->
        name = RescordWeb.RosterComponents.person(socket.assigns.people, signup.user_id)

        signup
        |> Rosters.take_off(options(socket))
        |> done(socket, fn _ -> "#{name} is no longer on #{when_words(occurrence)}." end)

      nil ->
        {:noreply, socket}
    end
  end

  # Ignore an event that this page does not know.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # After a write: the page opens again, with its forms empty, and says
  # what it did (issue 35).
  defp done(:ok, socket, words), do: done({:ok, 1}, socket, words)

  defp done({:ok, count}, socket, words) when is_integer(count) do
    {:noreply,
     socket
     |> put_flash(:info, words.(count))
     |> push_navigate(to: week_path(socket.assigns, socket.assigns.monday))}
  end

  defp done({:error, error}, socket, _words) do
    {:noreply, socket |> assign(problems: Accounts.error_messages(error)) |> read_again()}
  end

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      organisation={@organisation}
      inbox={@inbox}
      ruby={@ruby?}
      section={:tasks}
    >
      <.header icon={Icons.section(:roster)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/tasks"}>Tasks</:crumb>
        Roster
        <:subtitle>
          The week from {TaskWords.day(@monday)}{if @monday == @this_week, do: ", this week"}
        </:subtitle>
        <:actions>
          <.link
            patch={week_path(assigns, Date.add(@monday, -7))}
            data-variant="secondary"
            data-shortcut="["
            aria-keyshortcuts="["
          >
            <.icon name="chevron-left" /> The week before
          </.link>
          <%!-- The link is on each week, this one too, so that the other
               buttons keep their places from week to week. --%>
          <.link
            patch={week_path(assigns, @this_week)}
            data-variant="secondary"
            aria-current={@monday == @this_week && "date"}
          >
            <.icon name="calendar" /> This week
          </.link>
          <.link
            patch={week_path(assigns, Date.add(@monday, 7))}
            data-variant="secondary"
            data-shortcut="]"
            aria-keyshortcuts="]"
          >
            The week after <.icon name="chevron-right" />
          </.link>
          <.link
            navigate={~p"/o/#{@organisation.short_name}/roster/shifts"}
            data-variant="secondary"
          >
            <.icon name={Icons.section(:roster)} /> Shifts
          </.link>
        </:actions>
      </.header>

      <.problems list={@problems} />

      <p :if={@occurrences == []}>
        No shift runs in this week. A shift is a time at which volunteers come, such as the
        morning feed. The page Shifts lists them, and a person who keeps the roster adds one there.
      </p>

      <.week
        days={@days}
        user={@current_user}
        people={@people}
        members={@members}
        now={@now}
        can_sign_up?={@can_sign_up?}
        can_leave?={@can_leave?}
        can_put_on?={@can_put_on?}
        can_take_off?={@can_take_off?}
      />
    </Layouts.app>
    """
  end
end
