defmodule RescordWeb.PlansLive do
  @moduledoc """
  The plans of care of an organisation, at `/o/<short name>/plans`
  (issue 46, ADR 0141): a course of tasks with a known shape. A member
  with the power `routines` adds a plan, changes one at
  `/o/<short name>/plans/<id>/edit`, and removes one. Each member reads
  them, and applies one on the page of a resident.

  The form has a row of fields for each step, and "Add a step" gives it
  one more, up to the most steps of a plan. The page reads only the fields
  that it knows from what the browser sends, and makes no atom from it.
  """

  use RescordWeb, :live_view

  import RescordWeb.PlanComponents

  alias Rescord.{Accounts, Lists, Tasks}

  # The rows of steps of a new form.
  @first_rows 3
  # The steps of a plan at most, as `Rescord.Tasks.Plan` holds them.
  @most_steps 40
  # The fields of a step that the page reads.
  @step_fields ~w(title day time days kind_id urgent remind_before)

  @impl true
  def mount(_params, _session, socket) do
    {:ok, kinds} = Lists.offered_values(:task_kind, options(socket))
    role = socket.assigns.role

    {:ok,
     socket
     |> assign(
       page_title: "Plans of care",
       most_steps: @most_steps,
       problems: [],
       refused_form?: false,
       kinds: Enum.map(kinds, &{to_string(&1.label), &1.id}),
       can_add?: Tasks.role_can_plan?(role, :add),
       can_revise?: Tasks.role_can_plan?(role, :revise),
       can_remove?: Tasks.role_can_plan?(role, :remove)
     )
     |> LiveChanges.listen([Tasks], &read_again/1)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    socket = read_again(socket)

    case socket.assigns.live_action do
      :edit ->
        case Enum.find(socket.assigns.plans, &(&1.id == params["id"])) do
          nil ->
            {:noreply, push_navigate(socket, to: path(socket))}

          plan ->
            {:noreply, socket |> assign(editing: plan) |> assign_form(fields_of(plan))}
        end

      _index ->
        {:noreply, socket |> assign(editing: nil) |> assign_form(%{})}
    end
  end

  defp options(socket) do
    [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]
  end

  defp path(socket), do: ~p"/o/#{socket.assigns.organisation.short_name}/plans"

  # The plans, after a change by another person (ADR 0096). No form is
  # assigned, so what the person typed stays.
  defp read_again(socket) do
    {:ok, plans} = Tasks.plans(options(socket))
    assign(socket, plans: plans)
  end

  # A plan as the fields of the form: a row for each step.
  defp fields_of(plan) do
    steps =
      plan.steps
      |> Enum.with_index()
      |> Map.new(fn {step, index} ->
        {Integer.to_string(index),
         %{
           "title" => step.title,
           "day" => Integer.to_string(step.day),
           "time" => Calendar.strftime(step.time, "%H:%M"),
           "days" => Integer.to_string(step.days),
           "kind_id" => step.kind_id,
           "urgent" => to_string(step.priority == :urgent),
           "remind_before" => step.remind_before && to_string(step.remind_before)
         }}
      end)

    %{"name" => plan.name, "note" => plan.note, "steps" => steps}
  end

  defp assign_form(socket, fields) do
    steps = steps_of(fields)
    typed = Map.delete(fields, "steps")
    rows = max(map_size(steps), Map.get(socket.assigns, :rows, @first_rows))

    assign(socket,
      form: typed_form(typed, as: :plan) |> with_steps(steps),
      rows: min(max(rows, @first_rows), @most_steps)
    )
  end

  # The steps of the form: the fields that the page knows, of the rows that
  # it drew. A key that is no row number is left out.
  defp steps_of(fields) do
    case fields["steps"] do
      %{} = steps ->
        for {index, %{} = step} <- steps,
            row(index) != nil,
            into: %{},
            do: {index, Map.take(step, @step_fields)}

      _none ->
        %{}
    end
  end

  defp row(index) do
    case Integer.parse(index) do
      {number, ""} when number >= 0 and number < @most_steps -> number
      _other -> nil
    end
  end

  # The steps go beside the text fields, which `typed_form/2` makes text.
  defp with_steps(form, steps) do
    %{form | params: Map.put(form.params, "steps", steps)}
  end

  # The facts of a plan from the fields of the form. Ash reads each value.
  defp facts(fields) do
    steps =
      fields
      |> steps_of()
      |> Enum.sort_by(fn {index, _step} -> row(index) end)
      |> Enum.map(fn {_index, step} -> step end)
      |> Enum.filter(&non_blank(&1["title"]))
      |> Enum.map(fn step ->
        %{
          title: non_blank(step["title"]),
          day: non_blank(step["day"]),
          time: time(step["time"]),
          days: non_blank(step["days"]) || 1,
          kind_id: non_blank(step["kind_id"]),
          priority: if(step["urgent"] == "true", do: :urgent, else: :normal),
          remind_before: non_blank(step["remind_before"])
        }
      end)

    %{name: non_blank(fields["name"]), note: non_blank(fields["note"]), steps: steps}
  end

  # A time of a form is `08:00`. A value that is no time stays as it is, and
  # Ash refuses it.
  defp time(value) do
    case non_blank(value) do
      <<_hour::binary-size(2), ":", _minute::binary-size(2)>> = short -> short <> ":00"
      other -> other
    end
  end

  @impl true
  def handle_event("shape", %{"plan" => fields}, socket) when is_map(fields),
    do: {:noreply, assign_form(socket, fields)}

  def handle_event("more_steps", _params, socket) do
    rows = min(socket.assigns.rows + 1, @most_steps)
    {:noreply, assign(socket, rows: rows)}
  end

  def handle_event("save", %{"plan" => fields}, socket) when is_map(fields) do
    result =
      case socket.assigns.editing do
        nil -> Tasks.add_plan(facts(fields), options(socket))
        plan -> Tasks.revise_plan(plan, facts(fields), options(socket))
      end

    case result do
      {:ok, plan} ->
        words =
          if socket.assigns.editing,
            do: "The plan #{plan.name} is saved.",
            else: "The plan #{plan.name} is added."

        {:noreply, socket |> put_flash(:info, words) |> push_navigate(to: path(socket))}

      {:error, error} ->
        {:noreply,
         socket
         |> assign(
           problems: Accounts.error_messages(error),
           # The form is on the page of a person who can add or change a plan.
           refused_form?: socket.assigns.can_add? or not is_nil(socket.assigns.editing)
         )
         |> assign_form(fields)}
    end
  end

  def handle_event("remove", %{"plan_id" => id}, socket) when is_binary(id) do
    case Enum.find(socket.assigns.plans, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      plan ->
        case Tasks.remove_plan(plan, options(socket)) do
          :ok ->
            {:noreply,
             socket
             |> put_flash(:info, "The plan #{plan.name} is removed.")
             |> push_navigate(to: path(socket))}

          {:error, error} ->
            {:noreply,
             assign(socket, problems: Accounts.error_messages(error), refused_form?: false)}
        end
    end
  end

  # Ignore an event that this page does not know.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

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
      <.header icon={Icons.section(:plans)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/tasks"}>Tasks</:crumb>
        Plans of care
        <:subtitle>
          A course of tasks with a known shape, such as the vaccines of a kitten. Apply one on
          the page of a resident: it makes each of its tasks at once.
        </:subtitle>
      </.header>

      <.problems :if={not @refused_form?} list={@problems} />

      <.new_plan
        :if={!@editing and @can_add?}
        form={@form}
        rows={@rows}
        kinds={@kinds}
        most_steps={@most_steps}
        problems={@problems}
        refused_form?={@refused_form?}
      />

      <.edit_plan
        :if={@editing}
        editing={@editing}
        form={@form}
        rows={@rows}
        kinds={@kinds}
        most_steps={@most_steps}
        problems={@problems}
        refused_form?={@refused_form?}
        organisation={@organisation}
      />

      <.plans_list
        :if={!@editing}
        plans={@plans}
        can_add?={@can_add?}
        organisation={@organisation}
        can_revise?={@can_revise?}
        can_remove?={@can_remove?}
      />
    </Layouts.app>
    """
  end
end
