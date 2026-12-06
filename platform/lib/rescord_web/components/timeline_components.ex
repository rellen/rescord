defmodule RescordWeb.TimelineComponents do
  @moduledoc """
  The parts of the timeline of a resident (ADR 0035, ADR 0037 and ADR
  0146): a day, and one line for each act, with its time and its person.
  """

  use RescordWeb, :html

  alias Rescord.Accounts
  alias RescordWeb.{JournalWords, TimelineWords}

  @doc """
  One day of the timeline: its heading ("Today", "Yesterday" or the date)
  and its events, in a list that the heading names.
  """
  attr :day, Date, required: true
  attr :today, Date, required: true
  attr :lines, :list, required: true
  attr :organisation, :any, required: true
  attr :names, :any, required: true
  attr :people, :any, required: true
  attr :current_user, :any, required: true

  def timeline_day(assigns) do
    assigns = assign(assigns, :id, "day-" <> Date.to_iso8601(assigns.day))

    ~H"""
    <h3 id={@id}>{TimelineWords.day(@day, @today)}</h3>
    <ol aria-labelledby={@id}>
      <.timeline_line
        :for={line <- @lines}
        :key={line_id(line)}
        line={line}
        organisation={@organisation}
        names={@names}
        people={@people}
        current_user={@current_user}
      />
    </ol>
    """
  end

  @doc """
  One line of the timeline, one act (part 4 of issue 45): the time in the
  organisation and the shape of its head, its words, and its person.
  """
  attr :line, :any, required: true
  attr :organisation, :any, required: true
  attr :names, :any, required: true
  attr :people, :any, required: true
  attr :current_user, :any, required: true

  def timeline_line(assigns) do
    ~H"""
    <li id={line_id(@line)}>
      <time datetime={DateTime.to_iso8601(@line.at)}>
        {when_words(@organisation, @line.at)}
      </time>
      <p>
        <.icon :if={shape(@line.head)} name={shape(@line.head)} /> {TimelineWords.line(
          @line,
          @names
        )}
      </p>
      <small :if={person = person(@people, @line.head, @current_user)}>{person}</small>
    </li>
    """
  end

  @doc """
  A task of "Due and coming" (part 7 of issue 45): its time, "Overdue" or
  "Coming" in words and a shape, a link to the task, and where it comes
  from when it does not name the resident.
  """
  attr :row, :map, required: true, doc: "`%{task: task, via: via}`"
  attr :now, DateTime, required: true
  attr :organisation, :any, required: true

  def coming_task(assigns) do
    assigns = assign(assigns, :overdue?, DateTime.before?(assigns.row.task.due_at, assigns.now))

    ~H"""
    <li id={"coming-#{@row.task.id}"}>
      <time datetime={DateTime.to_iso8601(@row.task.due_at)}>
        {when_words(@organisation, @row.task.due_at)}
      </time>
      <p>
        <.state :if={@overdue?} kind="alert">Overdue</.state>
        <.state :if={!@overdue?} kind="info">Coming</.state>
        <.link navigate={~p"/o/#{@organisation.short_name}/tasks/#{@row.task.id}"}>
          {@row.task.title}
        </.link>
      </p>
      <small :if={@row.via}>{RescordWeb.CareComponents.via_words(@row.via)}</small>
    </li>
    """
  end

  # The id of a line, from its head: its subject, its kind, its record and
  # its instant, so that the focus stays when the page reads again.
  defp line_id(%{head: head}) do
    record = Map.get(head.record, :id) || "none"
    "line-#{head.subject}-#{head.kind}-#{record}-#{DateTime.to_unix(head.at, :microsecond)}"
  end

  # The shape of an event: the kind of an entry, or what happened to the
  # stay, the place, a condition or a group.
  defp shape(%{subject: :entry, record: entry}), do: Icons.entry_kind(entry.kind)
  defp shape(%{subject: :name}), do: "pencil"
  defp shape(%{subject: :arrival}), do: "door-in"
  defp shape(%{subject: :departure}), do: "door-out"
  defp shape(%{subject: :absence, kind: :ended}), do: "door-in"
  defp shape(%{subject: :absence}), do: "map-pin"
  defp shape(%{subject: :placement}), do: Icons.section(:housing)
  defp shape(%{subject: :episode, kind: :resolved}), do: "check"
  defp shape(%{subject: :episode, kind: :reopened}), do: "arrow-uturn-left"
  defp shape(%{subject: :episode, kind: :ruled_out}), do: "no-symbol"
  defp shape(%{subject: :episode}), do: Icons.section(:conditions)
  defp shape(%{subject: :allergy, kind: :ruled_out}), do: "no-symbol"
  defp shape(%{subject: :allergy}), do: "exclamation-triangle"
  defp shape(%{subject: :group_member}), do: Icons.section(:groups)
  defp shape(%{subject: :task, kind: :done}), do: "check"
  defp shape(%{subject: :task}), do: "forward"
  defp shape(_event), do: nil

  def when_words(organisation, instant),
    do: JournalWords.time(Accounts.local_time(organisation, instant))

  # The person of an event, or `nil` for an event that has none on record.
  # A root user is not a member, and reads their own events as their own.
  def person(_people, %{user_id: nil}, _user), do: nil

  def person(people, %{user_id: id}, user) do
    cond do
      Map.has_key?(people, id) -> people[id]
      id == user.id -> to_string(user.email)
      true -> "a former member"
    end
  end
end
