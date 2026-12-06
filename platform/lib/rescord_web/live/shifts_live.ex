defmodule RescordWeb.ShiftsLive do
  @moduledoc """
  The shifts of the roster of an organisation, at
  `/o/<short name>/roster/shifts` (ADR 0139): the times at which volunteers
  come. A person whose role keeps the roster adds a shift, changes one at
  `/o/<short name>/roster/shifts/<id>/edit`, and removes one. Each member
  reads them.

  The page reads again when a shift changes (ADR 0096). It reads only the
  fields that it knows from what the browser sends, and makes no atom from
  it.
  """

  use RescordWeb, :live_view

  import RescordWeb.ShiftComponents

  alias Rescord.{Accounts, Rosters}

  @impl true
  def mount(_params, _session, socket) do
    role = socket.assigns.role

    {:ok,
     socket
     |> LiveChanges.listen([Rosters], &read_again/1)
     |> assign(
       page_title: "Shifts",
       problems: [],
       refused_form?: false,
       can_start?: Rosters.role_can_shift?(role, :start),
       can_revise?: Rosters.role_can_shift?(role, :revise),
       can_remove?: Rosters.role_can_shift?(role, :remove)
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    socket = read_again(socket)

    case socket.assigns.live_action do
      :edit ->
        case Enum.find(socket.assigns.shifts, &(&1.id == params["id"])) do
          nil ->
            {:noreply, push_navigate(socket, to: path(socket))}

          shift ->
            {:noreply, socket |> assign(editing: shift) |> assign_form(fields_of(shift))}
        end

      _index ->
        {:noreply,
         socket
         |> assign(editing: nil)
         |> assign_form(new_fields(socket.assigns.today))}
    end
  end

  # After a change of another person (ADR 0096): the form stays as it is.
  defp read_again(socket) do
    {:ok, shifts} = Rosters.shifts_in_order(options(socket))
    assign(socket, shifts: shifts, today: Accounts.today(socket.assigns.organisation))
  end

  defp options(socket) do
    [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]
  end

  defp path(socket), do: ~p"/o/#{socket.assigns.organisation.short_name}/roster/shifts"

  defp new_fields(today) do
    %{
      "pattern" => "daily",
      "start_time" => "07:00",
      "end_time" => "09:00",
      "needed" => "1",
      "starts_on" => Date.to_iso8601(today),
      "weekdays" => []
    }
  end

  # A shift as the fields of the form.
  defp fields_of(shift) do
    %{
      "name" => shift.name,
      "location" => shift.location,
      "note" => shift.note,
      "pattern" => to_string(shift.pattern),
      "every" => shift.every && to_string(shift.every),
      "weekdays" => Enum.map(shift.weekdays, &to_string/1),
      "start_time" => Calendar.strftime(shift.start_time, "%H:%M"),
      "end_time" => Calendar.strftime(shift.end_time, "%H:%M"),
      "needed" => to_string(shift.needed),
      "starts_on" => Date.to_iso8601(shift.starts_on),
      "ends_on" => shift.ends_on && Date.to_iso8601(shift.ends_on)
    }
  end

  defp assign_form(socket, fields) do
    fields = text_fields(fields)

    assign(socket,
      form: typed_form(fields, as: :shift),
      pattern: fields["pattern"],
      weekdays: List.wrap(fields["weekdays"])
    )
  end

  # The facts of a shift from the fields of the form. Ash reads each value:
  # a pattern that it does not know is an error, and no atom.
  defp facts(fields) do
    %{
      name: non_blank(fields["name"]),
      location: non_blank(fields["location"]),
      note: non_blank(fields["note"]),
      pattern: non_blank(fields["pattern"]),
      every: non_blank(fields["every"]),
      weekdays: fields["weekdays"] |> List.wrap() |> Enum.filter(&is_binary/1),
      start_time: time(fields["start_time"]),
      end_time: time(fields["end_time"]),
      needed: non_blank(fields["needed"]),
      starts_on: non_blank(fields["starts_on"]),
      ends_on: non_blank(fields["ends_on"])
    }
  end

  # A time of a form is `08:00`. A value that is no time stays as it is, and
  # Ash refuses it.
  defp time(value) do
    case non_blank(value) do
      nil -> nil
      <<_hour::binary-size(2), ":", _minute::binary-size(2)>> = short -> short <> ":00"
      other -> other
    end
  end

  @impl true
  def handle_event("shape", %{"shift" => fields}, socket) when is_map(fields),
    do: {:noreply, assign_form(socket, fields)}

  def handle_event("save", %{"shift" => fields}, socket) when is_map(fields) do
    options = options(socket)

    result =
      case socket.assigns.editing do
        nil -> Rosters.start_shift(facts(fields), options)
        shift -> Rosters.revise_shift(shift, facts(fields), options)
      end

    case result do
      {:ok, shift} ->
        words =
          if socket.assigns.editing,
            do: "The shift #{shift.name} is saved.",
            else: "The shift #{shift.name} is added."

        {:noreply, socket |> put_flash(:info, words) |> push_navigate(to: path(socket))}

      {:error, error} ->
        {:noreply,
         socket
         |> assign(
           problems: Accounts.error_messages(error),
           # The form is on the page of a person who can add or change a shift.
           refused_form?: socket.assigns.can_start? or not is_nil(socket.assigns.editing)
         )
         |> assign_form(fields)}
    end
  end

  def handle_event("remove", %{"shift_id" => id}, socket) when is_binary(id) do
    case Enum.find(socket.assigns.shifts, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      shift ->
        case Rosters.remove_shift(shift, options(socket)) do
          :ok ->
            {:noreply,
             socket
             |> put_flash(:info, "The shift #{shift.name} is removed.")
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
      <.header icon={Icons.section(:roster)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/tasks"}>Tasks</:crumb>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/roster"}>Roster</:crumb>
        <:crumb :if={@editing} navigate={~p"/o/#{@organisation.short_name}/roster/shifts"}>
          Shifts
        </:crumb>
        Shifts
        <:subtitle>
          The times at which volunteers come, and how many people each one needs. A shift
          runs on the days of a pattern, as a routine does.
        </:subtitle>
      </.header>

      <.problems :if={not @refused_form?} list={@problems} />

      <.new_shift
        :if={!@editing and @can_start?}
        form={@form}
        pattern={@pattern}
        weekdays={@weekdays}
        problems={@problems}
        refused_form?={@refused_form?}
      />

      <.edit_shift
        :if={@editing}
        editing={@editing}
        form={@form}
        pattern={@pattern}
        weekdays={@weekdays}
        problems={@problems}
        refused_form?={@refused_form?}
        organisation={@organisation}
      />

      <.shifts_table
        :if={!@editing}
        shifts={@shifts}
        today={@today}
        can_start?={@can_start?}
        organisation={@organisation}
        can_revise?={@can_revise?}
        can_remove?={@can_remove?}
      />
    </Layouts.app>
    """
  end
end
