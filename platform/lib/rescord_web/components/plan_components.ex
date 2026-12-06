defmodule RescordWeb.PlanComponents do
  @moduledoc """
  The parts of the plans of care (issue 46, ADR 0141): the list of the
  plans and the form of a plan, on the page of the plans, and the runs of a
  resident with the form that applies a plan, on the page of the resident.
  """

  use RescordWeb, :html

  alias RescordWeb.{ResidentWords, TaskWords}

  @doc "The form of a new plan, in a part of the page that is closed at first."
  attr :form, :any, required: true
  attr :rows, :integer, required: true
  attr :kinds, :list, required: true
  attr :most_steps, :integer, required: true
  attr :problems, :list, required: true
  attr :refused_form?, :boolean, required: true

  def new_plan(assigns) do
    ~H"""
    <details id="new-plan" open={@refused_form?}>
      <summary data-shortcut="n" aria-keyshortcuts="n"><.icon name="plus" /> New plan</summary>
      <.plan_form
        button="Add the plan"
        form={@form}
        rows={@rows}
        kinds={@kinds}
        most_steps={@most_steps}
        problems={@problems}
        refused_form?={@refused_form?}
      />
    </details>
    """
  end

  @doc "The form that changes a plan, on its own page."
  attr :editing, :any, required: true
  attr :form, :any, required: true
  attr :rows, :integer, required: true
  attr :kinds, :list, required: true
  attr :most_steps, :integer, required: true
  attr :problems, :list, required: true
  attr :refused_form?, :boolean, required: true
  attr :organisation, :any, required: true

  def edit_plan(assigns) do
    ~H"""
    <section aria-labelledby="edit-heading">
      <h2 id="edit-heading">Change the plan {@editing.name}</h2>
      <p>
        A plan that a member applied already keeps its steps as they were: a change is for
        the next time that a member applies the plan.
      </p>
      <.plan_form
        button="Save the plan"
        form={@form}
        rows={@rows}
        kinds={@kinds}
        most_steps={@most_steps}
        problems={@problems}
        refused_form?={@refused_form?}
        cancel={~p"/o/#{@organisation.short_name}/plans"}
      />
    </section>
    """
  end

  attr :form, :any, required: true
  attr :button, :string, required: true
  attr :rows, :integer, required: true
  attr :kinds, :list, required: true
  attr :most_steps, :integer, required: true
  attr :problems, :list, required: true
  attr :refused_form?, :boolean, required: true
  attr :cancel, :string, default: nil

  # The form of a plan: its name, a note, and a row of fields for each
  # step. A row with no title is no step.
  defp plan_form(assigns) do
    assigns = assign(assigns, steps: assigns.form[:steps].value || %{})

    ~H"""
    <.form for={@form} id="plan" phx-change="shape" phx-submit="save">
      <.problems :if={@refused_form?} list={@problems} />
      <.input
        field={@form[:name]}
        type="text"
        label="Name"
        maxlength="120"
        required
        hint="Such as Kitten vaccines, or After a surgery."
      />
      <.input field={@form[:note]} type="text" label="Note" maxlength="1000" />
      <p id="plan-steps-hint">
        Each step is a task that comes a number of days after day 0, the day on which a
        member applies the plan to a resident. Day 0 is the first day. A row with no task is
        left out.
      </p>
      <fieldset :for={index <- 0..(@rows - 1)} id={"plan-step-#{index}"}>
        <legend>Step {index + 1}</legend>
        <.input
          id={"plan-step-#{index}-title"}
          name={"plan[steps][#{index}][title]"}
          value={step_value(@steps, index, "title")}
          type="text"
          label={"Task of step #{index + 1}"}
          maxlength="120"
        />
        <.input
          id={"plan-step-#{index}-day"}
          name={"plan[steps][#{index}][day]"}
          value={step_value(@steps, index, "day")}
          type="number"
          label={"Day of step #{index + 1}"}
          min="0"
          max="400"
          hint="The number of days after day 0: 0 is the day the plan is applied."
        />
        <.input
          id={"plan-step-#{index}-time"}
          name={"plan[steps][#{index}][time]"}
          value={step_value(@steps, index, "time")}
          type="time"
          label={"Time of step #{index + 1}"}
        />
        <.input
          id={"plan-step-#{index}-days"}
          name={"plan[steps][#{index}][days]"}
          value={step_value(@steps, index, "days")}
          type="number"
          label={"Days in a row of step #{index + 1}"}
          min="1"
          max="30"
          hint="Leave it empty for 1. With 3, the task comes on that day and the 2 days after it."
        />
        <.input
          id={"plan-step-#{index}-kind"}
          name={"plan[steps][#{index}][kind_id]"}
          value={step_value(@steps, index, "kind_id")}
          type="select"
          label={"Kind of step #{index + 1}"}
          prompt="Not recorded"
          options={@kinds}
        />
        <.input
          id={"plan-step-#{index}-urgent"}
          name={"plan[steps][#{index}][urgent]"}
          value={step_value(@steps, index, "urgent")}
          type="checkbox"
          label={"Step #{index + 1} is urgent"}
          hint="The task comes before the other tasks of its day."
        />
        <.input
          id={"plan-step-#{index}-remind"}
          name={"plan[steps][#{index}][remind_before]"}
          value={step_value(@steps, index, "remind_before")}
          type="select"
          label={"Remind of step #{index + 1}"}
          prompt="No reminder"
          options={TaskWords.remind_options()}
        />
      </fieldset>
      <p :if={@rows < @most_steps}>
        <.button type="button" phx-click="more_steps">
          <.icon name="plus" /> Add a step
        </.button>
      </p>
      <footer>
        <.button type="submit">{@button}</.button>
        <.button :if={@cancel} navigate={@cancel}>Cancel</.button>
      </footer>
    </.form>
    """
  end

  defp step_value(steps, index, key) do
    case steps do
      %{} -> get_in(steps, [Integer.to_string(index), key])
      _other -> nil
    end
  end

  defp running?(run, today), do: elem(TaskWords.run_state(run, today), 0) == "Running"

  @doc "The plans, each with its steps and its actions."
  attr :plans, :list, required: true
  attr :organisation, :any, required: true
  attr :can_add?, :boolean, default: false
  attr :can_revise?, :boolean, required: true
  attr :can_remove?, :boolean, required: true

  def plans_list(assigns) do
    ~H"""
    <section aria-labelledby="plans-heading">
      <h2 id="plans-heading">The plans</h2>
      <p :if={@plans == []}>
        No plan yet. A plan of care is a course of tasks with a known shape, such as the
        vaccines of a kitten or the checks after a surgery. A member applies it to a resident
        on the page of the resident, and it makes each task at once.{if @can_add?,
          do: " Add one with New plan."}
      </p>
      <ul :if={@plans != []}>
        <li :for={plan <- @plans} id={"plan-#{plan.id}"}>
          <article aria-labelledby={"plan-#{plan.id}-name"}>
            <h3 id={"plan-#{plan.id}-name"}>{plan.name}</h3>
            <p :if={plan.note}>{plan.note}</p>
            <ol aria-label={"The steps of #{plan.name}"}>
              <li :for={step <- Enum.sort_by(plan.steps, &{&1.day, &1.time})}>
                {TaskWords.step(step)}: {step.title}
                <RescordWeb.TaskComponents.urgent task={step} />
              </li>
            </ol>
            <footer :if={@can_revise? or @can_remove?}>
              <.link
                :if={@can_revise?}
                navigate={~p"/o/#{@organisation.short_name}/plans/#{plan.id}/edit"}
                aria-label={"Change the plan #{plan.name}"}
              >
                Change
              </.link>
              <.confirm
                :if={@can_remove?}
                id={"remove-details-#{plan.id}"}
                summary="Remove"
                label={"Remove the plan #{plan.name}"}
                icon="trash"
              >
                <form id={"remove-#{plan.id}"} phx-submit="remove">
                  <input type="hidden" name="plan_id" value={plan.id} />
                  <p>
                    The plan goes from the list. Each resident that has it keeps its tasks.
                  </p>
                  <.button type="submit" variant="danger">Remove the plan {plan.name}</.button>
                </form>
              </.confirm>
            </footer>
          </article>
        </li>
      </ul>
    </section>
    """
  end

  @doc """
  The plans of care of a resident: each run, with where it stands and a
  stop, and the form that applies a plan.
  """
  attr :runs, :list, required: true
  attr :plans, :list, required: true
  attr :members, :list, required: true
  attr :form, :any, required: true
  attr :today, :any, required: true
  attr :organisation, :any, required: true
  attr :can_apply?, :boolean, required: true
  attr :can_stop?, :boolean, required: true
  attr :problems, :list, required: true
  attr :problems_at, :any, required: true

  def resident_plans(assigns) do
    ~H"""
    <section :if={@runs != [] or (@can_apply? and @plans != [])} aria-labelledby="plans-heading">
      <h2 id="plans-heading">Plans of care</h2>
      <.problems list={@problems} at={@problems_at} here={:plans} />
      <ul :if={@runs != []}>
        <li :for={run <- @runs} id={"run-#{run.id}"}>
          <strong>{run.plan_name}</strong>
          <.state kind={elem(TaskWords.run_state(run, @today), 1)}>
            {elem(TaskWords.run_state(run, @today), 0)}
          </.state>
          <small>
            From {ResidentWords.date(run.starts_on)} to {ResidentWords.date(
              Date.add(run.starts_on, TaskWords.last_day(run.steps))
            )}, {RescordWeb.Locale.count(length(run.steps), "step", "steps")}
          </small>
          <.confirm
            :if={@can_stop? and running?(run, @today)}
            id={"stop-details-#{run.id}"}
            summary="Stop"
            label={"Stop the plan #{run.plan_name}"}
            icon="no-symbol"
          >
            <form id={"stop-#{run.id}"} phx-submit="stop_run">
              <input type="hidden" name="run_id" value={run.id} />
              <p>
                The tasks of this plan that are due after now are cancelled. The tasks that are
                done, skipped or overdue stay.
              </p>
              <.button type="submit" variant="danger">Stop the plan {run.plan_name}</.button>
            </form>
          </.confirm>
        </li>
      </ul>
      <details :if={@can_apply? and @plans != []} id="apply-plan" open={@problems_at == :plans}>
        <summary><.icon name="plus" /> Apply a plan</summary>
        <.form for={@form} id="plan-run" phx-change={Drafts.event(:plan_form)} phx-submit="apply_plan">
          <.input
            field={@form[:plan_id]}
            type="select"
            label="Plan"
            options={Enum.map(@plans, &{&1.name, &1.id})}
            required
          />
          <.input
            field={@form[:starts_on]}
            type="date"
            label="Day 0"
            required
            hint="The first day of the plan. Each step comes a number of days after it."
          />
          <RescordWeb.TaskComponents.members_field form={@form} name="plan_run" members={@members} />
          <footer><.button type="submit">Apply the plan</.button></footer>
        </.form>
      </details>
    </section>
    """
  end
end
