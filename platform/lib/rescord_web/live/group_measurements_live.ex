defmodule RescordWeb.GroupMeasurementsLive do
  @moduledoc """
  One kind of measurement for each member of a group, at
  `/o/<short name>/groups/<id>/measurements` (ADR 0080): the weights of a
  litter.

  Each member has a tile with its newest value, its change, and a small
  chart with its line in front of the lines of the other members. Each
  tile has the same scale, so the eye compares two tiles.

  `?kind=<id>` chooses the kind, and `?range=90` the time. With no kind the
  page shows the kind that the members have the most measurements of.

  A person who can write to the journal records one kind for each member
  that is in care with the form "Record for the group" (issue 39): one
  value for each row, one unit and one time for all. The rows are written
  together or not at all (`Rescord.Journal.record_measurements/3`). After a
  save the page opens again with the form open, the same kind and unit,
  and the focus on the first value (`?again=1&unit=<id>`).
  """

  use RescordWeb, :live_view

  import RescordWeb.MeasurementComponents

  alias Rescord.{Accounts, Journal, Residents}
  alias Rescord.Journal.Series
  alias RescordWeb.{Chart, MeasurementUnits, MeasurementWords, ResidentWords}

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    options = options(socket)

    with true <- is_binary(id),
         {:ok, %{} = group} <- Residents.group_with_facts(id, options) do
      residents = Enum.map(group.members, & &1.resident)
      {:ok, series} = Journal.series_of(Enum.map(residents, & &1.id), options)

      {:ok,
       socket
       |> assign(
         group: group,
         page_title: "Measurements of #{Residents.group_name(group)}",
         residents: residents,
         series: series,
         kinds: kinds(series),
         can_write?: Journal.role_can_write?(socket.assigns.role),
         problems: [],
         refused: nil
       )
       |> assign_lists()}
    else
      _no_group ->
        {:ok,
         socket
         |> put_flash(:error, "There is no such group.")
         |> redirect(to: ~p"/o/#{socket.assigns.organisation.short_name}/groups")}
    end
  end

  defp options(socket) do
    [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]
  end

  # The kinds that the members have a measurement of, each as its id, its
  # name and the number of its measurements, in the order of the names.
  defp kinds(series) do
    series
    |> Map.values()
    |> List.flatten()
    |> Enum.group_by(&{&1.kind_id, &1.label}, &length(&1.points ++ &1.others))
    |> Enum.map(fn {{id, label}, counts} -> %{id: id, label: label, count: Enum.sum(counts)} end)
    |> Enum.sort_by(&String.downcase(&1.label))
  end

  @impl true
  def handle_params(params, _uri, socket) do
    kinds = socket.assigns.kinds
    range = if days(params["range"]), do: params["range"], else: "all"

    # The kind of the address, when the members have it. With none, the kind
    # with the most measurements.
    kind =
      Enum.find(kinds, &(&1.id == params["kind"])) ||
        Enum.max_by(kinds, & &1.count, fn -> nil end)

    {:noreply,
     socket
     |> assign(range: range, kind: kind, again?: params["again"] == "1")
     |> assign_members()
     |> assign_record(params)}
  end

  # The kinds and the units of the form, and the members that it weighs:
  # the ones in care, in the order of the group.
  defp assign_lists(%{assigns: %{can_write?: false}} = socket),
    do: assign(socket, record_kinds: [], measurement_units: %MeasurementUnits{}, weighed: [])

  defp assign_lists(socket) do
    lists = MeasurementUnits.read(options(socket))

    kinds =
      for kind <-
            lists.kinds |> Map.values() |> Enum.sort_by(&String.downcase(to_string(&1.label))),
          not kind.retired,
          do: {to_string(kind.label), kind.id}

    weighed =
      case Residents.in_care(Enum.map(socket.assigns.residents, & &1.id), options(socket)) do
        {:ok, ids} -> Enum.filter(socket.assigns.residents, &MapSet.member?(ids, &1.id))
        {:error, _error} -> []
      end

    assign(socket, record_kinds: kinds, measurement_units: lists, weighed: weighed)
  end

  # The form of the group, empty. Its kind is the one of `?kind=` or the
  # kind that the page shows, else Weight; its unit is the one of `?unit=`,
  # else the standard unit of the kind, else the unit of the charts.
  defp assign_record(%{assigns: %{can_write?: false}} = socket, _params),
    do: assign(socket, record: nil)

  defp assign_record(socket, params) do
    kinds = socket.assigns.record_kinds
    known? = &(is_binary(&1) and Enum.any?(kinds, fn {_label, id} -> id == &1 end))
    shown = socket.assigns.kind && socket.assigns.kind.id

    kind_id =
      cond do
        known?.(params["kind"]) -> params["kind"]
        known?.(shown) -> shown
        true -> weight(kinds)
      end

    record_form(socket, %{"measure_kind_id" => kind_id, "unit_id" => params["unit"]})
  end

  defp weight(kinds) do
    Enum.find_value(kinds, fn {label, id} -> String.downcase(label) == "weight" && id end) ||
      Enum.find_value(kinds, fn {_label, id} -> id end)
  end

  # The form with the fields that a person typed or chose. When the kind
  # changes, or the unit is not one of the kind, the unit is the usual one.
  defp record_form(socket, fields, row_errors \\ %{}) do
    lists = socket.assigns.measurement_units
    kind_id = fields["measure_kind_id"]
    units = MeasurementUnits.options(lists, kind_id)
    unit_id = fields["unit_id"]

    fields =
      if kind_id != get_in(socket.assigns, [:record, :kind_id]) and
           not Enum.any?(units, fn {_label, id} -> id == unit_id end),
         do: Map.put(fields, "unit_id", usual_unit(socket, kind_id, units)),
         else: fields

    assign(socket,
      record: %{
        form: typed_form(Map.drop(fields, ["values", "notes"]), as: :group_measurement),
        kind_id: kind_id,
        units: units,
        unit_needed?: MeasurementUnits.needed?(lists, kind_id),
        values: row_fields(fields["values"]),
        notes: row_fields(fields["notes"]),
        row_errors: row_errors
      }
    )
  end

  defp usual_unit(socket, kind_id, units) do
    standard = MeasurementUnits.standard(socket.assigns.measurement_units, kind_id)

    newest =
      socket.assigns.series
      |> Map.values()
      |> List.flatten()
      |> Enum.filter(&(&1.kind_id == kind_id and &1.points != []))
      |> Enum.max_by(&DateTime.to_unix(Series.newest(&1).at, :microsecond), fn -> nil end)

    cond do
      standard -> standard
      newest && Enum.any?(units, fn {_label, id} -> id == newest.unit_id end) -> newest.unit_id
      true -> ""
    end
  end

  # The values or the notes of the rows, by the id of the resident: only
  # text, as the browser sent it.
  defp row_fields(fields) when is_map(fields),
    do: for({id, value} <- fields, is_binary(id) and is_binary(value), into: %{}, do: {id, value})

  defp row_fields(_fields), do: %{}

  # Each member with its series of the kind, in the unit of the member that
  # was measured last, and the points of the time range.
  defp assign_members(%{assigns: %{kind: nil}} = socket),
    do: assign(socket, members: [], scale: nil, unit: nil)

  defp assign_members(socket) do
    %{residents: residents, series: series, kind: kind, organisation: organisation} =
      socket.assigns

    from = since(organisation, days(socket.assigns.range))

    of_kind =
      for resident <- residents do
        {resident, Enum.find(Map.get(series, resident.id, []), &(&1.kind_id == kind.id))}
      end

    # The series that the others follow: the one with the newest point.
    lead =
      of_kind
      |> Enum.map(&elem(&1, 1))
      |> Enum.filter(&(&1 && &1.points != []))
      |> Enum.max_by(&DateTime.to_unix(Series.newest(&1).at, :microsecond), fn -> nil end)

    members =
      for {resident, own} <- of_kind do
        case own && lead && Series.like(own, lead) do
          {:ok, like} ->
            %{resident: resident, series: like, shown: Series.since(like, from), charted?: true}

          :error ->
            %{resident: resident, series: own, shown: nil, charted?: false}

          nil ->
            %{resident: resident, series: nil, shown: nil, charted?: false}
        end
      end

    points = Enum.flat_map(members, &((&1.shown && &1.shown.points) || []))

    assign(socket, members: members, scale: Chart.scale(points), unit: lead)
  end

  defp since(_organisation, nil), do: nil

  defp since(organisation, days) do
    {from, _next_day} =
      Accounts.day_range(organisation, Date.add(Accounts.today(organisation), -days))

    from
  end

  @impl true
  def handle_event("kind", %{"kind" => id}, socket) when is_binary(id) do
    {:noreply,
     push_patch(socket,
       to: page_path(socket.assigns.organisation, socket.assigns.group, id, socket.assigns.range)
     )}
  end

  def handle_event("choose", %{"group_measurement" => fields}, socket)
      when is_map(fields) and socket.assigns.can_write? do
    {:noreply, record_form(socket, fields)}
  end

  def handle_event("record", %{"group_measurement" => fields}, socket)
      when is_map(fields) and socket.assigns.can_write? do
    {:noreply, record(socket, fields)}
  end

  # Ignore an event that this page does not know.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # Writes a measurement for each row with a value. A row with no value
  # records nothing. A refusal writes nothing, and its problem is at the
  # field of its row.
  defp record(socket, fields) do
    values = row_fields(fields["values"])
    notes = row_fields(fields["notes"])
    kind_id = text(fields["measure_kind_id"])
    unit_id = text(fields["unit_id"])

    rows =
      for resident <- socket.assigns.weighed,
          value = non_blank(values[resident.id]),
          do: %{resident_id: resident.id, value: value, note: non_blank(notes[resident.id])}

    with {:rows, [_ | _]} <- {:rows, rows},
         {:ok, instant} <- Accounts.instant(socket.assigns.organisation, text(fields["at"])),
         {:ok, entries} <-
           Journal.record_measurements(
             %{
               measure_kind_id: non_blank(kind_id),
               unit_id: non_blank(unit_id),
               happened_at: instant
             },
             rows,
             options(socket)
           ) do
      socket
      |> put_flash(:info, recorded_words(length(entries)))
      |> push_navigate(to: again_path(socket.assigns, kind_id, unit_id))
    else
      {:rows, []} ->
        socket
        |> assign(problems: ["Type a value for at least one resident."], refused: nil)
        |> record_form(fields)

      {:error, {resident_id, error}} ->
        socket
        |> assign(problems: Accounts.error_messages(error), refused: resident_id)
        |> record_form(fields, row_errors(resident_id, error))

      {:error, error} ->
        socket
        |> assign(problems: Accounts.error_messages(error), refused: nil)
        |> record_form(fields)
    end
  end

  defp text(value) when is_binary(value), do: value
  defp text(_value), do: nil

  # The problems of a refused row at its fields: those about the note at
  # the note, and the others at the value, so that the row shows each one.
  defp row_errors(nil, _error), do: %{}

  defp row_errors(resident_id, error) do
    {notes, values} =
      error |> Accounts.field_errors() |> Enum.split_with(fn {field, _} -> field == :note end)

    values =
      case values do
        [] when notes == [] -> Accounts.error_messages(error)
        values -> Enum.map(values, &elem(&1, 1))
      end

    %{resident_id => %{value: values, note: Enum.map(notes, &elem(&1, 1))}}
  end

  defp recorded_words(1), do: "Recorded 1 measurement."
  defp recorded_words(count), do: "Recorded #{count} measurements."

  # The page again after a save, with the kind of the save, its unit, and
  # the form open.
  defp again_path(assigns, kind_id, unit_id) do
    query =
      %{again: "1", kind: kind_id, range: assigns.range, unit: unit_id}
      |> Map.reject(fn {key, value} -> value in [nil, ""] or {key, value} == {:range, "all"} end)

    ~p"/o/#{assigns.organisation.short_name}/groups/#{assigns.group.id}/measurements?#{query}"
  end

  # The name of each value of the form: its kind, and its unit.
  defp value_label(record, kinds) do
    kind = Enum.find_value(kinds, "Value", fn {label, id} -> id == record.kind_id && label end)
    unit_id = record.form[:unit_id].value
    unit = Enum.find_value(record.units, fn {label, id} -> id == unit_id && label end)

    if unit, do: "#{kind}, in #{unit}", else: kind
  end

  # The newest value of a resident of the kind of the form, in words, so a
  # typing mistake shows beside it.
  defp newest_words(assigns, resident) do
    with %Series{} = series <-
           Enum.find(
             Map.get(assigns.series, resident.id, []),
             &(&1.kind_id == assigns.record.kind_id)
           ),
         %{} = newest <- Series.newest(series) do
      date = MeasurementWords.date_of(series, assigns.organisation)
      "Newest: #{MeasurementWords.shown(series, newest)}, #{date.(newest.at)}"
    else
      _none -> nil
    end
  end

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  # The address of the page with a kind and a time range.
  defp page_path(organisation, group, kind_id, range) do
    query = if range == "all", do: [kind: kind_id], else: [kind: kind_id, range: range]
    ~p"/o/#{organisation.short_name}/groups/#{group.id}/measurements?#{query}"
  end

  # What each tile has in common: the unit, and the scale in value and in time.
  defp scale_words(nil, lead, _organisation), do: unit_words(lead)

  defp scale_words(%Chart.Scale{} = scale, lead, organisation) do
    date = &ResidentWords.date(Accounts.local_date(organisation, &1))
    lowest = MeasurementWords.value(lead, List.first(scale.ticks))
    highest = MeasurementWords.value(lead, List.last(scale.ticks))

    "#{unit_words(lead)} Each chart is from #{lowest} to #{highest}, " <>
      "and from #{date.(scale.from)} to #{date.(scale.to)}."
  end

  defp unit_words(%Series{unit_label: nil} = lead), do: "#{lead.label}."
  defp unit_words(%Series{unit_label: unit} = lead), do: "#{lead.label} in #{unit}."

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      organisation={@organisation}
      inbox={@inbox}
      ruby={@ruby?}
      section={:groups}
    >
      <.header icon={Icons.section(:measurements)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/groups"}>Groups</:crumb>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/groups/#{@group.id}"}>
          {Residents.group_name(@group)}
        </:crumb>
        Measurements of {Residents.group_name(@group)}
        <:subtitle>
          A chart for each resident in the group, with the others in grey behind it
        </:subtitle>
      </.header>

      <.problems list={@problems} />

      <.group_record_form
        :if={@can_write? and @weighed != [] and @record_kinds != []}
        record={@record}
        kinds={@record_kinds}
        weighed={@weighed}
        open?={@again? or @problems != []}
        again?={@again?}
        newest={&newest_words(assigns, &1)}
        value_label={value_label(@record, @record_kinds)}
      />

      <p :if={@residents == []}>The group has no resident yet.</p>
      <p :if={@residents != [] and @kinds == []}>No resident in the group has a measurement yet.</p>

      <form :if={length(@kinds) > 1} id="kind" phx-change="kind">
        <.input
          id="kind-choice"
          name="kind"
          type="select"
          label="Kind of measurement"
          value={@kind.id}
          options={Enum.map(@kinds, &{&1.label, &1.id})}
        />
      </form>

      <.range_choice
        :if={@kind}
        chosen={days(@range)}
        path={&page_path(@organisation, @group, @kind.id, &1)}
      />

      <p :if={@unit} data-scale>{scale_words(@scale, @unit, @organisation)}</p>

      <.member_tiles
        :if={@kind}
        members={@members}
        scale={@scale}
        organisation={@organisation}
        range={@range}
      />
    </Layouts.app>
    """
  end
end
