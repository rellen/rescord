defmodule RescordWeb.CareComponents do
  @moduledoc """
  What a carer needs at the side of a resident (issue 43, ADR 0136): the
  block "Now" on the page of a resident, with its allergies, the tasks of
  today, the medication that runs, its open conditions and how to handle
  it.

  The page reads the facts with `now/2` and draws them with `now/1`. A part
  with nothing in it is left out.
  """

  use RescordWeb, :html

  alias Rescord.{Accounts, Journal, Residents, Tasks}
  alias RescordWeb.{ConditionComponents, JournalWords, Locale, ResidentWords, TaskWords}

  @doc """
  The facts of the block for a resident, read as the person of `opts`, or
  nil for a resident that left. `relations` and `homes` are the groups and
  the places of the resident, as the page has them: the tasks of each come
  too.
  """
  @spec facts(map, Date.t(), map, list, keyword) :: map | nil
  def facts(%{status: :left}, _today, _relations, _homes, _opts), do: nil

  def facts(resident, %Date{} = today, relations, homes, opts) do
    {:ok, rows} =
      Tasks.of_resident(
        resident.id,
        today,
        [
          group_ids: Enum.map(relations.groups, fn {_membership, group} -> group.id end),
          location_ids: Enum.map(homes, & &1.location.id)
        ] ++ opts
      )

    {:ok, medication} = Journal.medication(resident.id, today, opts)
    {:ok, allergies} = Journal.allergies_of(resident.id, opts)
    {:ok, episodes} = Journal.episodes_of(resident.id, opts)
    {due, finished} = Enum.split_with(rows, &(&1.task.state == :due))

    %{
      allergies: Enum.reject(allergies, &(&1.certainty == :ruled_out)),
      tasks: due,
      finished: finished,
      medication: medication,
      conditions: Enum.filter(episodes, &(is_nil(&1.ended_on) and &1.certainty != :ruled_out)),
      temperaments: Enum.map(resident.resident_temperaments, &to_string(&1.temperament.label)),
      markings: resident.markings
    }
  end

  @doc """
  The block "Now": a section below the header and the photo. Done is there
  for a role that can complete the task, and sends `complete` with the id.
  """
  attr :now, :any, required: true, doc: "a value of `facts/5`, or nil"
  attr :resident, :any, required: true
  attr :organisation, :any, required: true
  attr :role, :any, required: true
  attr :today, Date, required: true
  attr :at, :any, required: true, doc: "the instant of the read, for overdue"
  attr :people, :map, required: true, doc: "the labels of the people (`Accounts.labels/1`)"
  attr :problems, :list, default: []
  attr :problems_at, :any, default: nil

  def now(%{now: nil} = assigns), do: ~H""

  def now(assigns) do
    assigns =
      assign(assigns,
        name: assigns.resident.name || "this resident",
        empty?:
          assigns.now.allergies == [] and assigns.now.tasks == [] and
            assigns.now.finished == [] and assigns.now.medication == [] and
            assigns.now.conditions == [] and assigns.now.temperaments == [] and
            is_nil(assigns.now.markings)
      )

    ~H"""
    <section id="now" aria-labelledby="now-heading" data-now>
      <h2 id="now-heading">Now</h2>
      <p>
        What {@name} needs today: its allergies, its tasks, the medication that runs, its open conditions and how to handle it. A task of a group or of a place says so.
      </p>
      <.problems list={@problems} at={@problems_at} here={:now} />

      <p :if={@empty?}>
        Nothing is due for {@name} today.
        <.link
          :if={Tasks.role_can?(@role, :plan)}
          navigate={~p"/o/#{@organisation.short_name}/tasks"}
        >
          Plan a task on the page of the tasks.
        </.link>
      </p>

      <section :if={@now.allergies != []} data-allergies>
        <h3 id="now-allergies">Allergies and reactions</h3>
        <ul aria-labelledby="now-allergies">
          <li :for={allergy <- @now.allergies} id={"now-allergy-#{allergy.id}"}>
            <strong>{allergy.substance}</strong>
            <.state :if={allergy.severe} kind="alert">Severe</.state>
            <small>{RescordWeb.AllergyComponents.line(allergy)}</small>
          </li>
        </ul>
      </section>

      <section :if={@now.tasks != [] or @now.finished != []} data-now-tasks>
        <h3 id="now-tasks">Tasks</h3>
        <ul :if={@now.tasks != []} aria-labelledby="now-tasks">
          <.task_row
            :for={row <- @now.tasks}
            row={row}
            organisation={@organisation}
            role={@role}
            today={@today}
            at={@at}
          />
        </ul>
        <p :if={@now.tasks == []}>Nothing is left to do today.</p>
        <details :if={@now.finished != []} id="now-finished">
          <summary>
            Done or skipped today ({length(@now.finished)})
          </summary>
          <ul>
            <.task_row
              :for={row <- @now.finished}
              row={row}
              organisation={@organisation}
              role={@role}
              today={@today}
              at={@at}
            />
          </ul>
        </details>
      </section>

      <section :if={@now.medication != []} data-now-medication>
        <h3 id="now-medication">Medication today</h3>
        <ul aria-labelledby="now-medication">
          <li :for={course <- @now.medication} id={"now-medication-#{course.prescription.id}"}>
            <strong>{course.prescription.medication}</strong>
            <small>{course_line(course.prescription)}</small>
            <small>{given_words(course, @organisation, @people)}</small>
          </li>
        </ul>
      </section>

      <section :if={@now.conditions != []}>
        <h3 id="now-conditions">Conditions</h3>
        <ConditionComponents.condition_list
          episodes={@now.conditions}
          organisation={@organisation}
          today={@today}
          id="now-condition-list"
          id_prefix="now-condition"
          aria-labelledby="now-conditions"
        />
      </section>

      <section :if={@now.temperaments != [] or @now.markings}>
        <h3 id="now-handling">Handling</h3>
        <.list>
          <:item :if={@now.temperaments != []} title="Temperament">
            {Locale.list(@now.temperaments)}
          </:item>
          <:item :if={@now.markings} title="Markings">{@now.markings}</:item>
        </.list>
      </section>
    </section>
    """
  end

  attr :row, :map, required: true
  attr :organisation, :any, required: true
  attr :role, :any, required: true
  attr :today, Date, required: true
  attr :at, :any, required: true

  defp task_row(assigns) do
    assigns = assign(assigns, task: assigns.row.task, phase: Tasks.phase(assigns.row.task, assigns.at))

    ~H"""
    <li id={"now-task-#{@task.id}"} data-item-id={@task.id}>
      <.link navigate={~p"/o/#{@organisation.short_name}/tasks/#{@task.id}"}>{@task.title}</.link>
      <.state kind={TaskWords.phase_kind(@phase)}>{TaskWords.phase(@phase)}</.state>
      <small>{when_words(@task, @organisation, @today)}</small>
      <small :if={@row.via}>{via_words(@row.via)}</small>
      <small :if={@task.skip_reason}>Skipped: {@task.skip_reason}</small>
      <.button
        :if={@task.state == :due and Tasks.role_can_complete?(@role, @task)}
        phx-click="complete"
        phx-value-id={@task.id}
        aria-label={"Done with the task #{@task.title}"}
      >
        <.icon name="check" /> Done
      </.button>
    </li>
    """
  end

  # The time of a task, with its day when it is of an earlier day.
  defp when_words(task, organisation, today) do
    local = Accounts.local_time(organisation, task.due_at)
    day = DateTime.to_date(local)

    if Date.before?(day, today),
      do: "#{ResidentWords.date(day)}, #{TaskWords.time(local)}",
      else: TaskWords.time(local)
  end

  @doc "Where a task of the block comes from: `For Goat herd`, `For Barn`."
  def via_words(%Residents.Group{} = group), do: "For #{Residents.group_name(group)}"
  def via_words(%{name: name}), do: "For #{name}"

  @doc "The dose, the route and the last day of a prescription: `0.5 ml, by mouth, to 3 December 2026`."
  def course_line(prescription) do
    days =
      case {prescription.ends_on, prescription.course} do
        {%Date{} = last, _course} -> "to #{ResidentWords.date(last)}"
        {nil, :long_term} -> "long-term"
        {nil, _not_said} -> "no last day"
      end

    [prescription.dose, prescription.route && JournalWords.route(prescription.route), days]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(", ")
  end

  @doc """
  When the medication was given: `Given today at 8:10 am`, at each time of
  today, or `Not given today`, with the newest dose of an earlier day.
  """
  def given_words(%{given_today: [], newest: nil}, _organisation, _people), do: "Not given today."

  def given_words(%{given_today: [], newest: newest}, organisation, people) do
    local = Accounts.local_time(organisation, newest.at)

    "Not given today. Last given on #{ResidentWords.date(DateTime.to_date(local))} at #{TaskWords.time(local)} by #{person(people, newest.author_id)}."
  end

  def given_words(%{given_today: times, newest: newest}, organisation, people) do
    words = Locale.list(Enum.map(times, &TaskWords.time(Accounts.local_time(organisation, &1))))
    "Given today at #{words}, last by #{person(people, newest.author_id)}."
  end

  defp person(people, id), do: Map.get(people, id, "a former member")
end
