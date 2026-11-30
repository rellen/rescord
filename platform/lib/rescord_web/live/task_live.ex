defmodule RescordWeb.TaskLive do
  @moduledoc """
  One task, at `/o/<short name>/tasks/<id>` (issue 29): what it is, when it
  is due, whom it is for, who does it and its state, and its comments.

  The page of the tasks links each title here. A member takes a task and
  completes it here or on the page of its day, and skips it or opens it
  again there. A task that gives a dose shows the dose and the facts of
  its resident (issue 43, ADR 0136). The page reads again when a task or
  the journal changes (ADR 0096), so a dose that another member gives
  shows.

  A task that the person cannot read, and one that is not there, give the
  same answer: the page of the tasks.
  """

  use RescordWeb, :live_view

  import RescordWeb.TaskComponents, only: [due: 3, for_words: 1, urgent: 1, who: 3]

  alias Rescord.{Accounts, Journal, Tasks}
  alias RescordWeb.{AllergyComponents, CareComponents, ResidentWords, TaskWords}
  alias RescordWeb.Widgets.Comments

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case read(socket, id) do
      {:ok, task} ->
        {:ok, members} = Accounts.members([load: [:email]] ++ options(socket))

        {:ok,
         socket
         |> LiveChanges.listen([Tasks, Journal], &read_again/1)
         |> assign(
           problems: [],
           people: Accounts.labels(options(socket)),
           members: members |> Enum.map(&{to_string(&1.email), &1.user_id}) |> Enum.sort()
         )
         |> put_task(task)
         |> Comments.assign_widget(:comments, {:task, task.id})}

      :error ->
        {:ok,
         socket
         |> put_flash(:error, "There is no such task.")
         |> redirect(to: ~p"/o/#{socket.assigns.organisation.short_name}/tasks")}
    end
  end

  defp options(socket),
    do: [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]

  defp read(socket, id) do
    with true <- is_binary(id),
         {:ok, _uuid} <- Ecto.UUID.cast(id),
         {:ok, %{} = task} <- Tasks.task_with_facts(id, options(socket)) do
      {:ok, task}
    else
      _no_task -> :error
    end
  end

  defp put_task(socket, task) do
    today = Accounts.today(socket.assigns.organisation)
    {course, about} = medication(socket, task, today)

    assign(socket,
      task: task,
      course: course,
      about: about,
      allergies: allergies(socket, task),
      page_title: task.title,
      day: Accounts.local_date(socket.assigns.organisation, task.due_at),
      now: DateTime.utc_now()
    )
  end

  # The prescription of a task that gives a dose, with its doses, and the
  # facts of its resident, read as the person; nil and nil for another
  # task, or one whose prescription the person cannot read.
  defp medication(_socket, %{prescription_id: nil}, _today), do: {nil, nil}

  defp medication(socket, task, today) do
    case Journal.course_of(task.prescription_id, today, options(socket)) do
      {:ok, %{entry: entry} = course} ->
        {course, CareComponents.about(entry.resident_id, today, options(socket))}

      _none ->
        {nil, nil}
    end
  end

  @impl true
  def handle_event("take", %{"id" => id}, socket),
    do: act(socket, id, "is yours", &Tasks.take_task(&1, options(socket)))

  def handle_event("complete", %{"id" => id}, socket),
    do: act(socket, id, "is done", &Tasks.complete_task(&1, %{}, options(socket)))

  # Ignore an event that this page does not know.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # Done and Take, as on the page of the day: only the task of this page.
  # The action refuses a task that another member finished first, and the
  # page then shows it as it is.
  defp act(socket, id, done, action) do
    task = socket.assigns.task

    if id == task.id do
      socket =
        case action.(task) do
          {:ok, _task} ->
            socket
            |> assign(problems: [])
            |> put_flash(:info, "The task #{task.title} #{done}.")

          {:error, error} ->
            assign(socket, problems: Accounts.error_messages(error))
        end

      {:noreply, read_again(socket)}
    else
      {:noreply, socket}
    end
  end

  # The allergies of the resident of a medication task or of a booster
  # (ADR 0133, ADR 0134), or nil.
  defp allergies(_socket, %{prescription_id: nil, vaccination_id: nil}), do: nil

  defp allergies(socket, task) do
    case Journal.medication_allergies(options(socket)) do
      {:ok, by_detail} ->
        Map.get(by_detail, task.prescription_id || task.vaccination_id, %{
          resident: nil,
          allergies: [],
          warnings: []
        })

      {:error, _error} ->
        nil
    end
  end

  # Another person changed a task (ADR 0096). A task that went is gone from
  # the page too.
  defp read_again(socket) do
    case read(socket, socket.assigns.task.id) do
      {:ok, task} ->
        put_task(socket, task)

      :error ->
        socket
        |> put_flash(:info, "That task is no longer there.")
        |> push_navigate(to: ~p"/o/#{socket.assigns.organisation.short_name}/tasks")
    end
  end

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
      <.header icon={Icons.section(:tasks)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/tasks?#{[day: Date.to_iso8601(@day)]}"}>
          Tasks of {ResidentWords.date(@day)}
        </:crumb>
        {@task.title}
        <:subtitle>
          <.state kind={TaskWords.phase_kind(Tasks.phase(@task, @now))}>
            {TaskWords.phase(Tasks.phase(@task, @now))}
          </.state>
          <.urgent task={@task} />
        </:subtitle>
      </.header>

      <.problems list={@problems} />

      <CareComponents.dose_card
        :if={@course}
        course={@course}
        organisation={@organisation}
        people={@people}
      />

      <CareComponents.about_card :if={@about} about={@about} organisation={@organisation}>
        <:allergies>
          <AllergyComponents.allergy_facts
            :if={@allergies}
            id="task-allergies"
            allergies={@allergies.allergies}
          />
        </:allergies>
      </CareComponents.about_card>

      <dl>
        <dt>Due</dt>
        <dd>{due(@task, @organisation, true)}</dd>
        <dt>For</dt>
        <dd>{for_words(@task)}</dd>
        <dt>Who</dt>
        <dd>{who(@task, @members, @current_user)}</dd>
        <dt :if={@task.kind}>Kind</dt>
        <dd :if={@task.kind}>{@task.kind.label}</dd>
        <dt :if={@task.routine_id}>Routine</dt>
        <dd :if={@task.routine_id}>From a routine</dd>
        <dt :if={@task.plan_run_id}>Plan</dt>
        <dd :if={@task.plan_run_id}>From a plan of care</dd>
        <dt :if={@task.remind_before}>Reminder</dt>
        <dd :if={@task.remind_before}>{TaskWords.remind(@task.remind_before)}</dd>
        <dt :if={@task.note}>Note</dt>
        <dd :if={@task.note}>{@task.note}</dd>
        <dt :if={@task.skip_reason}>Why it was skipped</dt>
        <dd :if={@task.skip_reason}>{@task.skip_reason}</dd>
      </dl>

      <AllergyComponents.allergy_warning
        :if={@allergies}
        id="task-allergy-warning"
        warnings={@allergies.warnings}
      />
      <AllergyComponents.allergy_facts
        :if={@allergies && is_nil(@about)}
        id="task-allergies"
        allergies={@allergies.allergies}
        name={@allergies.resident}
      />

      <p :if={@task.state == :due}>
        <.button
          :if={@current_user.id not in @task.assignee_ids and Tasks.role_can?(@role, :take)}
          phx-click="take"
          phx-value-id={@task.id}
          aria-label={"Take the task #{@task.title}"}
        >
          <.icon name="user" /> Take
        </.button>
        <.button
          :if={Tasks.role_can_complete?(@role, @task)}
          phx-click="complete"
          phx-value-id={@task.id}
          aria-label={"Done with the task #{@task.title}"}
        >
          <.icon name="check" /> Done
        </.button>
      </p>
      <p>
        Skip the task, or open it again, on the <.link navigate={
          ~p"/o/#{@organisation.short_name}/tasks?#{[day: Date.to_iso8601(@day)]}"
        }>tasks of its day</.link>.
      </p>

      <Comments.render state={@comments} record="this task" />
    </Layouts.app>
    """
  end
end
