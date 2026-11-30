defmodule RescordWeb.CareComponents do
  @moduledoc """
  What a carer needs at the side of a resident (issue 43, ADR 0136): the
  block "Now" on the page of a resident, with its allergies, the tasks of
  today, the medication that runs, its open conditions and how to handle
  it.

  The page reads the facts with `facts/5` and draws them with `now/1`. A
  part with nothing in it is left out. The page of a task that gives a
  dose has two cards from here: `dose_card/1` and `about_card/1`, whose
  facts `about/3` reads.
  """

  use RescordWeb, :html

  alias Rescord.{Accounts, Dosage, Journal, Residents, Tasks}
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
    assigns =
      assign(assigns, task: assigns.row.task, phase: Tasks.phase(assigns.row.task, assigns.at))

    ~H"""
    <li id={"now-task-#{@task.id}"} data-item-id={@task.id}>
      <.link navigate={~p"/o/#{@organisation.short_name}/tasks/#{@task.id}"}>{@task.title}</.link>
      <.state kind={TaskWords.phase_kind(@phase)}>{TaskWords.phase(@phase)}</.state>
      <RescordWeb.TaskComponents.urgent task={@task} />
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

  @doc """
  The facts of a resident beside a task that gives a dose (issue 43,
  ADR 0136), read as the person of `opts`: the resident, its newest body
  weight of each kind (a mass, as the dose calculator chooses, ADR 0072),
  its open conditions, and its handling.
  """
  @spec about(Ecto.UUID.t(), Date.t(), keyword) :: map | nil
  def about(resident_id, %Date{} = today, opts) do
    with {:ok, %{} = resident} <- Residents.resident_with_facts(resident_id, opts),
         {:ok, entries} <- Journal.latest_measurements(resident_id, opts),
         {:ok, episodes} <- Journal.episodes_of(resident_id, opts) do
      %{
        resident: resident,
        weights:
          for entry <- entries,
              {:ok, quantity} <- [Journal.quantity(entry.measurement)],
              Dosage.weight?(quantity) do
            %{
              kind: to_string(entry.measurement.measure_kind.label),
              quantity: quantity,
              on: Accounts.local_date(opts[:tenant], entry.happened_at)
            }
          end,
        conditions: Enum.filter(episodes, &(is_nil(&1.ended_on) and &1.certainty != :ruled_out)),
        temperaments: Enum.map(resident.resident_temperaments, &to_string(&1.temperament.label)),
        markings: resident.markings,
        today: today
      }
    else
      _refused -> nil
    end
  end

  @doc """
  The card of a prescription on the page of its task: the medication, its
  dose, route and last day, and when it was given.
  """
  attr :course, :map, required: true, doc: "a value of `Rescord.Journal.course_of/3`"
  attr :organisation, :any, required: true
  attr :people, :map, required: true

  def dose_card(assigns) do
    ~H"""
    <section id="task-dose" aria-labelledby="task-dose-heading" data-card>
      <h2 id="task-dose-heading">The dose</h2>
      <.list>
        <:item title="Medication">{@course.prescription.medication}</:item>
        <:item title="Dose, route and days">{course_line(@course.prescription)}</:item>
        <:item title="Given">{given_words(@course, @organisation, @people)}</:item>
      </.list>
    </section>
    """
  end

  @doc """
  The card of the resident on the page of a task that gives a dose: its
  allergies (the slot), its newest weight, its open conditions and how to
  handle it.
  """
  attr :about, :map, required: true, doc: "a value of `about/3`"
  attr :organisation, :any, required: true
  slot :allergies

  def about_card(assigns) do
    assigns = assign(assigns, name: assigns.about.resident.name || "the resident")

    ~H"""
    <section id="task-about" aria-labelledby="task-about-heading" data-card>
      <h2 id="task-about-heading">About {@name}</h2>
      {render_slot(@allergies)}
      <.list>
        <:item title="Weight">
          <span :if={@about.weights == []}>No weight recorded yet.</span>
          <span :for={weight <- @about.weights}>
            {weight_words(weight, @about.today)}
          </span>
        </:item>
        <:item :if={@about.temperaments != []} title="Temperament">
          {Locale.list(@about.temperaments)}
        </:item>
        <:item :if={@about.markings} title="Markings">{@about.markings}</:item>
      </.list>
      <ConditionComponents.condition_list
        :if={@about.conditions != []}
        episodes={@about.conditions}
        organisation={@organisation}
        today={@about.today}
        id_prefix="about-condition"
        aria-label={"Open conditions of #{@name}"}
      />
      <p :if={@about.conditions == []}>No open condition.</p>
    </section>
    """
  end

  # `Weight: 4.2 kg on 26 November 2026, 3 days ago`.
  defp weight_words(weight, today) do
    days =
      case Date.diff(today, weight.on) do
        0 -> "today"
        1 -> "yesterday"
        n -> "#{Locale.count(n, "day", "days")} ago"
      end

    "#{weight.kind}: #{RescordWeb.UnitWords.quantity(weight.quantity)} on #{ResidentWords.date(weight.on)}, #{days}"
  end

  @doc """
  The row "Add a record" of the page of a resident (issue 43, part 6): the
  forms that a carer opens most, each a link that opens its form. Only for
  a role that writes in the journal. "Record a weight" names the one measure
  kind whose standard unit is a mass; with none or several it is "Record a
  measurement", with no kind. "Record a dose" shows while a prescription
  runs.
  """
  attr :organisation, :any, required: true
  attr :resident, :any, required: true
  attr :can_write?, :boolean, required: true
  attr :weight_kind, :any, default: nil
  attr :dose?, :boolean, default: false

  def add_record(assigns) do
    assigns =
      assign(assigns,
        journal:
          ~p"/o/#{assigns.organisation.short_name}/residents/#{assigns.resident.id}/journal",
        measurements:
          ~p"/o/#{assigns.organisation.short_name}/residents/#{assigns.resident.id}/measurements"
      )

    ~H"""
    <nav :if={@can_write?} aria-label="Add a record" data-add-record>
      <ul>
        <li>
          <.link navigate={"#{@journal}?#{URI.encode_query(new: "general")}"}>
            <.icon name="pencil" /> Write a note
          </.link>
        </li>
        <li>
          <.link navigate={"#{@measurements}?#{URI.encode_query(new: @weight_kind || "")}"}>
            <.icon name="scale" /> {if @weight_kind,
              do: "Record a weight",
              else: "Record a measurement"}
          </.link>
        </li>
        <li :if={@dose?}>
          <.link navigate={"#{@journal}?#{URI.encode_query(new: "dose")}"}>
            <.icon name="pill" /> Record a dose
          </.link>
        </li>
        <li>
          <.link navigate={"#{@journal}?#{URI.encode_query(new: "diagnosis")}"}>
            <.icon name="stethoscope" /> Record a diagnosis
          </.link>
        </li>
      </ul>
    </nav>
    """
  end

  @doc """
  The one measure kind whose standard unit is a mass, as the forms offer
  it, or nil when there is none or more than one (issue 43, call 9).
  """
  @spec weight_kind(RescordWeb.MeasurementUnits.t()) :: String.t() | nil
  def weight_kind(%RescordWeb.MeasurementUnits{} = lists) do
    mass =
      for {id, kind} <- lists.kinds,
          not kind.retired,
          standard = RescordWeb.MeasurementUnits.standard(lists, id),
          not is_nil(standard),
          unit = Enum.find(lists.units, &(&1.id == standard)),
          match?({:ok, %{dimension: :mass}}, Rescord.Lists.known_unit(unit)),
          do: id

    case mass do
      [id] -> id
      _none_or_several -> nil
    end
  end

  @doc """
  "To finish the intake" (issue 43, part 7): the lines of
  `Rescord.Intake.steps/2`, each a link to its form. Nothing with no line.
  """
  attr :steps, :list, required: true
  attr :organisation, :any, required: true
  attr :resident, :any, required: true
  attr :weight_kind, :any, default: nil

  def intake(%{steps: []} = assigns), do: ~H""

  def intake(assigns) do
    ~H"""
    <section id="intake" aria-labelledby="intake-heading" data-intake>
      <h2 id="intake-heading">To finish the intake</h2>
      <p>Rescord works these out from the records. A line goes when it is done.</p>
      <ul aria-labelledby="intake-heading">
        <li :for={step <- @steps} id={"intake-#{step}"}>
          <%!-- The identifier is on this page: a link to its form. --%>
          <a :if={step == :identifier} href="#identifier-details">{step_words(step)}</a>
          <.link
            :if={step != :identifier}
            navigate={step_path(step, @organisation, @resident, @weight_kind)}
          >
            {step_words(step)}
          </.link>
        </li>
      </ul>
    </section>
    """
  end

  defp step_words(:place), do: "Give it a place in the housing"
  defp step_words(:identifier), do: "Add an identifier"
  defp step_words(:weight), do: "Record its first weight"
  defp step_words(:photo), do: "Add a photo"
  defp step_words(:examination), do: "Record an examination"
  defp step_words(:routines), do: "Plan its routines"

  defp step_path(:place, organisation, _resident, _kind),
    do: ~p"/o/#{organisation.short_name}/housing"

  defp step_path(:weight, organisation, resident, kind),
    do:
      ~p"/o/#{organisation.short_name}/residents/#{resident.id}/measurements?#{[new: kind || ""]}"

  defp step_path(:photo, organisation, resident, _kind),
    do: ~p"/o/#{organisation.short_name}/residents/#{resident.id}/photos"

  defp step_path(:examination, organisation, resident, _kind),
    do: ~p"/o/#{organisation.short_name}/residents/#{resident.id}/journal?#{[new: "examination"]}"

  defp step_path(:routines, organisation, _resident, _kind),
    do: ~p"/o/#{organisation.short_name}/routines"
end
