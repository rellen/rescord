defmodule RescordWeb.TaskComponents do
  @moduledoc """
  The parts of the page of the tasks (ADR 0032 and ADR 0037): the
  collection of the tasks of a day with what a member can do with each
  (ADR 0097), and the form of a new task.
  """

  use RescordWeb, :html

  alias Rescord.{Accounts, Tasks}
  alias RescordWeb.{RoutineComponents, TaskWords}

  @doc "The form of a new task, in a part of the page that is closed at first."
  attr :refused_form?, :any, required: true
  attr :problems, :any, required: true
  attr :form, :any, required: true
  attr :kinds, :any, required: true
  attr :residents, :any, required: true
  attr :groups, :any, required: true
  attr :locations, :any, required: true
  attr :members, :any, required: true

  attr :can_repeat?, :boolean,
    default: false,
    doc: "the person can start a routine, so the form asks how the task repeats (ADR 0150)"

  def new_task(assigns) do
    pattern = assigns.can_repeat? && chosen_pattern(assigns.form)

    assigns =
      assign(assigns,
        pattern: pattern || "",
        repeats?: is_binary(pattern),
        weekdays: ticked_days(assigns.form)
      )

    ~H"""
    <details id="new-task">
      <summary data-shortcut="n" aria-keyshortcuts="n"><.icon name="plus" /> New task</summary>
      <.problems :if={@refused_form?} list={@problems} />
      <.form for={@form} id="task" phx-change={Drafts.event(:form)} phx-submit="plan">
        <.input field={@form[:title]} type="text" label="What to do" maxlength="120" required />
        <.input
          field={@form[:kind_id]}
          type="select"
          label="Kind"
          prompt="Not recorded"
          options={@kinds}
        />
        <.input
          field={@form[:date]}
          type="date"
          label={if @repeats?, do: "First day", else: "Day"}
          required
        />
        <.input field={@form[:time]} type="time" label="Time" required />
        <.input
          :if={@can_repeat?}
          field={@form[:pattern]}
          type="select"
          label="Repeats"
          prompt="Does not repeat"
          options={TaskWords.pattern_options()}
          hint={
            if @repeats?,
              do: "A task that repeats is a routine. Change, pause or end it under Routines."
          }
        />
        <%= if @repeats? do %>
          <RoutineComponents.pattern_fields
            form={@form}
            name="task"
            pattern={@pattern}
            weekdays={@weekdays}
          />
          <RoutineComponents.more_times form={@form} />
          <.input field={@form[:ends_on]} type="date" label="Last day, if there is one" />
        <% end %>
        <.input
          field={@form[:resident_id]}
          type="select"
          label="For a resident"
          prompt="No resident"
          options={@residents}
        />
        <.input
          field={@form[:group_id]}
          type="select"
          label="For a group"
          prompt="No group"
          options={@groups}
        />
        <.input
          field={@form[:location_id]}
          type="select"
          label="For a location"
          prompt="No location"
          options={@locations}
        />
        <.input
          field={@form[:urgent]}
          type="checkbox"
          label="Urgent"
          hint={
            if @repeats?,
              do: "Each task of the routine is urgent: it comes before the other tasks of its day.",
              else:
                "An urgent task comes before the other tasks of its day, on this page and on the first page."
          }
        />
        <.input
          field={@form[:remind_before]}
          type="select"
          label="Remind"
          prompt="No reminder"
          options={TaskWords.remind_options()}
          hint={
            if @repeats?,
              do:
                "Each task of the routine reminds the members whom it is for at that time. A task for anybody reminds nobody.",
              else:
                "Each member whom the task is for gets a notification at that time. A task for anybody reminds nobody."
          }
        />
        <.members_field form={@form} name="task" members={@members} />
        <.input field={@form[:note]} type="text" label="Note" maxlength="1000" />
        <footer>
          <.button type="submit">
            {if @repeats?, do: "Start the routine", else: "Plan the task"}
          </.button>
        </footer>
      </.form>
    </details>
    """
  end

  # The pattern that the form names, or nil for a task that does not repeat.
  # A value that is no pattern is no pattern: the action refuses it.
  defp chosen_pattern(form) do
    value = form[:pattern].value

    if Enum.any?(TaskWords.pattern_options(), fn {_words, pattern} -> pattern == value end),
      do: value
  end

  # The ticked days of the week. Before the person has touched the boxes,
  # the day of the week of the day of the form is ticked.
  defp ticked_days(form) do
    case form[:weekdays].value do
      nil ->
        case Date.from_iso8601(to_string(form[:date].value)) do
          {:ok, date} -> [to_string(Date.day_of_week(date))]
          _no_date -> []
        end

      days ->
        List.wrap(days)
    end
  end

  @doc """
  "Urgent" beside a task that is urgent (ADR 0140), as a word and a shape;
  nothing for a normal task.
  """
  attr :task, :map, required: true

  def urgent(assigns) do
    ~H"""
    <.state :if={TaskWords.urgent?(@task)} kind="alert">{TaskWords.priority(:urgent)}</.state>
    """
  end

  attr :day, Date, required: true
  attr :today, Date, required: true
  attr :query, :any, required: true, doc: "the query of `Rescord.Tasks.query_to_day/2`"
  attr :url_state, :any, required: true
  attr :organisation, :map, required: true
  attr :members, :list, required: true
  attr :kinds, :list, required: true, doc: "each kind of task, as the choices of the filter"

  attr :people, :map,
    default: %{},
    doc: "the labels of `Rescord.Accounts.labels/1`, for a member who left"

  attr :for_person, :any, required: true, doc: "the function of the filter \"Who\""
  attr :user, :map, required: true
  attr :role, :atom, required: true
  attr :now, :any, required: true

  attr :can_choose?, :boolean,
    default: false,
    doc: "the person can mark several tasks done, or take them, at once (issue 39)"

  attr :chosen, :any,
    default: MapSet.new(),
    doc: "the ids of the chosen tasks, which `RescordWeb.Choice` holds (ADR 0137)"

  attr :drafts, :map, default: %{}, doc: "what the person typed and has not sent (issue 48)"

  attr :allergies, :map,
    default: %{},
    doc:
      "the allergies of each prescription, from `Rescord.Journal.medication_allergies/1` (ADR 0133)"

  slot :view, doc: "the saved view of the member, above the collection (ADR 0137)"

  @doc """
  The tasks of a day, as a collection of Cinder (ADR 0097): a search on the
  title, filters on the state, the kind and the person, and pages. Each row
  has what a member can do with the task. On the page of today, the tasks
  of earlier days that are still due come first, each with its day.

  A person who can complete or take a task chooses open tasks with the
  checkbox of each row, and marks them done or takes them with one press
  in the bar of the chosen tasks (ADR 0137), at the end of the section.
  """
  def tasks(assigns) do
    ~H"""
    <section id="day-tasks" aria-labelledby="day-heading">
      <h2 id="day-heading">Tasks of the day</h2>
      <%!-- The words are on each day, so that the list does not move up and
           down from day to day. --%>
      <p>Today also lists the overdue tasks of earlier days, first, each with its day.</p>
      {render_slot(@view)}
      <Cinder.collection
        id="tasks"
        query={@query}
        actor={@user}
        tenant={@organisation}
        url_state={@url_state}
        page_size={[default: 50, options: [50, 100, 200]]}
        search={[label: "Search", placeholder: "A word of the title"]}
        selectable={if @can_choose?, do: &(&1.state == :due), else: false}
        on_selection_change={:chosen}
        on_query_change={:collection_read}
        click={fn _task -> nil end}
      >
        <:controls :let={controls}><.filter_block controls={controls} /></:controls>
        <:filter
          field="who"
          type="select"
          label="Who"
          prompt="All tasks"
          options={who_options(@members)}
          fn={@for_person}
        />
        <:filter field="kind_id" type="select" label="Kind" prompt="Any kind" options={@kinds} />
        <:filter
          field="priority"
          type="select"
          label="Priority"
          prompt="Any priority"
          options={TaskWords.priority_options()}
        />
        <:empty :let={found}>
          <p :if={found.filtered?}>No task matches the search and the filters.</p>
          <p :if={not found.filtered? and not repeat_offered?(@role)}>
            There is no task on this day. Plan one with New task, or make tasks that repeat with a routine.
          </p>
          <p :if={not found.filtered? and repeat_offered?(@role)}>
            There is no task on this day. Plan one with New task. To make it repeat, choose how under Repeats.
          </p>
        </:empty>
        <:col :let={task} field="title" label="Task" search>
          <%!-- The place of a link from the first page or a calendar:
               `tasks#task-<id>`. Cinder writes the row, with no id. --%>
          <.link id={"task-#{task.id}"} navigate={~p"/o/#{@organisation.short_name}/tasks/#{task.id}"}>
            {task.title}
          </.link>
          <small :if={task.kind}>{task.kind.label}</small>
          <small :if={task.routine_id}>From a routine</small>
          <small :if={task.note}>{task.note}</small>
          <small :if={task.skip_reason}>Skipped: {task.skip_reason}</small>
          <RescordWeb.AllergyComponents.task_allergies allergies={
            @allergies[task.prescription_id || task.vaccination_id]
          } />
        </:col>
        <%!-- The field is `rank`, so Cinder keeps the order of the query:
             it drops each sort of the query that names no column (ADR 0140). --%>
        <:col :let={task} field="rank" label="Priority">
          <span data-label="Priority">
            <.urgent task={task} />{if not TaskWords.urgent?(task), do: TaskWords.priority(:normal)}
          </span>
        </:col>
        <:col :let={task} field="due_at" label="Due">
          <span data-label="Due">{due(task, @organisation, earlier?(task, @organisation, @day))}</span>
        </:col>
        <:col :let={task} label="For">
          <span data-label="For">{for_words(task)}</span>
        </:col>
        <:col :let={task} field="assignee_ids" label="Who">
          <span data-label="Who">{who(task, @members, @user, @people)}</span>
        </:col>
        <:col
          :let={task}
          field="state"
          label="State"
          filter={[type: :select, prompt: "Any state", options: TaskWords.state_options()]}
        >
          <.state kind={TaskWords.phase_kind(Tasks.phase(task, @now))}>
            {TaskWords.phase(Tasks.phase(task, @now))}
          </.state>
        </:col>
        <:col :let={task} label="Actions">
          <.actions task={task} user={@user} role={@role} drafts={@drafts} />
        </:col>
      </Cinder.collection>
      <.chosen_bar
        id="chosen-tasks"
        label="Chosen tasks"
        count={RescordWeb.Choice.count(@chosen)}
        one="task"
        many="tasks"
      >
        <.button
          :if={Tasks.role_can?(@role, :complete)}
          type="button"
          variant="primary"
          phx-click="complete_chosen"
        >
          <.icon name="check" /> Mark done
        </.button>
        <.button :if={Tasks.role_can?(@role, :take)} type="button" phx-click="take_chosen">
          <.icon name="user" /> Take
        </.button>
      </.chosen_bar>
    </section>
    """
  end

  attr :task, :map, required: true
  attr :user, :map, required: true
  attr :role, :atom, required: true
  attr :drafts, :map, default: %{}

  # What a member can do with a task.
  defp actions(assigns) do
    ~H"""
    <.button
      :if={
        @task.state == :due and @user.id not in @task.assignee_ids and
          Tasks.role_can?(@role, :take)
      }
      phx-click="take"
      phx-value-id={@task.id}
      aria-label={"Take the task #{@task.title}"}
    >
      <.icon name="user" /> Take
    </.button>
    <.button
      :if={@task.state == :due and Tasks.role_can_complete?(@role, @task)}
      phx-click="complete"
      phx-value-id={@task.id}
      aria-label={"Done with the task #{@task.title}"}
    >
      <.icon name="check" /> Done
    </.button>
    <small :if={
      @task.state == :due and Tasks.role_can?(@role, :complete) and
        not Tasks.role_can_complete?(@role, @task)
    }>
      Only a member who can write in the journal can mark a dose or a booster done: it records it there.
    </small>
    <.button
      :if={@task.state != :due and Tasks.role_can?(@role, :reopen)}
      phx-click="reopen"
      phx-value-id={@task.id}
      aria-label={"Open again the task #{@task.title}"}
    >
      <.icon name="arrow-uturn-left" /> Open again
    </.button>
    <details
      :if={@task.state == :due and Tasks.role_can?(@role, :skip)}
      id={"skip-details-#{@task.id}"}
    >
      <summary aria-label={"Skip the task #{@task.title}"}><.icon name="forward" /> Skip</summary>
      <form
        id={"skip-#{@task.id}"}
        phx-change={Drafts.event("skip-#{@task.id}")}
        phx-submit="skip"
      >
        <input type="hidden" name="task_id" value={@task.id} />
        <.input
          id={"skip-#{@task.id}-reason"}
          name="skip[reason]"
          type="text"
          label={"Why you skip #{@task.title}"}
          value={Drafts.value(@drafts, "skip-#{@task.id}", ["skip", "reason"], "")}
          maxlength="200"
          required
        />
        <footer><.button type="submit">Skip the task</.button></footer>
      </form>
    </details>
    """
  end

  # "New task" shows to the person, with its field Repeats.
  defp repeat_offered?(role),
    do: Tasks.role_can?(role, :plan) and Tasks.role_can_routine?(role, :start)

  # The choices of the filter "Who": the person who reads, the tasks that
  # name no member, and each member.
  @doc "The choices of the filter Who, for the collection and for a saved view."
  def who_options(members),
    do: [{"Given to me", "me"}, {"My shift", "shift"}, {"Open to anybody", "anybody"} | members]

  # Whether a task is of a day before the day of the page: it then shows
  # its day with its time.
  defp earlier?(task, organisation, day),
    do: Date.before?(Accounts.local_date(organisation, task.due_at), day)

  def due(task, organisation, with_day?) do
    local = Accounts.local_time(organisation, task.due_at)

    if with_day?,
      do: "#{RescordWeb.ResidentWords.date(DateTime.to_date(local))}, #{TaskWords.time(local)}",
      else: TaskWords.time(local)
  end

  def for_words(task) do
    case Tasks.subject_names(task) do
      [] -> "Nothing in particular"
      names -> Enum.join(names, ", ")
    end
  end

  def who(task, members, user, people \\ %{})
  def who(%{assignee_ids: []}, _members, _user, _people), do: "Anybody"

  # A root user is not a member, and reads a task that they took as their own.
  # A former member is in `people` (ADR 0105).
  def who(%{assignee_ids: ids}, members, user, people) do
    ids
    |> Enum.map_join(", ", fn id ->
      Enum.find_value(members, fn {email, user_id} -> if user_id == id, do: email end) ||
        cond do
          id == user.id -> to_string(user.email)
          Map.has_key?(people, id) -> people[id]
          true -> "A former member"
        end
    end)
  end

  @doc """
  The members that a task or a routine is for, as a box for each member.
  With no box ticked, it is for anybody. When one of them completes a task,
  it is done.
  """
  attr :form, :any, required: true
  attr :name, :string, required: true, doc: "the name of the form in the fields"
  attr :members, :list, required: true

  def members_field(assigns) do
    assigns = assign(assigns, chosen: List.wrap(assigns.form[:assignee_ids].value))

    ~H"""
    <fieldset id={"#{@name}-members"} aria-describedby={"#{@name}-members-hint"}>
      <legend>Who does it</legend>
      <small id={"#{@name}-members-hint"}>
        Tick one or more members, or none so that anybody can. The task is done when one of them does it.
      </small>
      <%!-- With no box ticked, the browser would send nothing, and a page
           that merges the fields (issue 48) would tick the old boxes
           again. --%>
      <input type="hidden" name={"#{@name}[assignee_ids][]"} value="" />
      <label :for={{email, id} <- @members}>
        <input type="checkbox" name={"#{@name}[assignee_ids][]"} value={id} checked={id in @chosen} />
        {email}
      </label>
    </fieldset>
    """
  end
end
