defmodule RescordWeb.ResidentLive do
  @moduledoc """
  One resident, at `/o/<short name>/residents/<id>`.

  The page shows each fact of the resident, and its stay: the arrival, an
  absence, and the departure. A member records each of those here, and adds
  or removes an identifier. The policy of each resource decides when the
  action runs.

  A resident that the person cannot read, and one that is not there, give
  the same answer: the list of the residents.
  """

  use RescordWeb, :live_view

  import RescordWeb.ResidentComponents

  alias Rescord.{Journal, Lists, Locations, Photos, Residents, Tasks}
  alias RescordWeb.{CareComponents, ResidentWords}
  alias RescordWeb.Widgets.Comments

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case load(socket, id) do
      {:ok, socket} ->
        {:ok, kinds} = Lists.offered_values(:identifier_kind, options(socket))

        {:ok,
         socket
         |> assign(
           problems: [],
           problems_at: nil,
           today: Rescord.Accounts.today(socket.assigns.organisation)
         )
         |> assign(identifier_kinds: Enum.map(kinds, &{to_string(&1.label), &1.id}))
         |> assign(people: Rescord.Accounts.labels(options(socket)))
         |> assign_weight_kind()
         |> assign_plans()
         |> read_now()
         |> LiveChanges.listen([Tasks, Journal], &read_again/1)
         |> assign_forms()
         |> Comments.assign_widget(:comments, {:resident, socket.assigns.resident.id})}

      :error ->
        {:ok,
         socket
         |> put_flash(:error, "There is no such resident.")
         |> redirect(to: ~p"/o/#{socket.assigns.organisation.short_name}/residents")}
    end
  end

  defp options(socket) do
    [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]
  end

  defp load(socket, id) do
    with true <- is_binary(id),
         {:ok, %{} = resident} <- Residents.resident_with_facts(id, options(socket)) do
      {:ok,
       assign(socket,
         resident: resident,
         page_title: resident.name || "A resident with no name",
         names: Residents.name_history(resident.id, options(socket)),
         desex_statuses: Residents.desex_history(resident.id, options(socket)),
         relations: Residents.relations(resident.id, options(socket)),
         homes: homes(resident.id, options(socket)),
         measurements: measurements(resident.id, options(socket)),
         episodes: episodes(resident.id, options(socket)),
         allergies: allergies(resident.id, options(socket)),
         runs: runs(resident.id, options(socket)),
         profile_photo: profile_photo(resident.id, options(socket))
       )
       |> assign_choices()}
    else
      _no_resident -> :error
    end
  end

  # The residents and the families that a form of the relations offers.
  defp assign_choices(socket) do
    {:ok, residents} = Residents.residents([load: [:name]] ++ options(socket))
    {:ok, families} = Residents.families(options(socket))
    relations = socket.assigns.relations
    in_family = MapSet.new(relations.families, & &1.family_id)

    assign(socket,
      other_residents:
        residents
        |> Enum.reject(&(&1.id == socket.assigns.resident.id))
        |> Enum.map(&{&1.name || "A resident with no name", &1.id})
        |> Enum.sort(),
      other_families:
        families
        |> Enum.reject(&MapSet.member?(in_family, &1.id))
        |> Enum.map(&{&1.name, &1.id})
        |> Enum.sort(),
      parent_form: to_form(%{"parent_id" => "", "role" => "mother"}, as: :parent),
      family_form: to_form(%{"family_id" => "", "name" => ""}, as: :family)
    )
  end

  # The profile picture of the resident, or nil (ADR 0055).
  defp profile_photo(resident_id, options) do
    {:ok, photo} = Photos.profile_photo(resident_id, options)
    photo
  end

  # The conditions that the resident has and had (ADR 0083).
  defp episodes(resident_id, options) do
    {:ok, episodes} = Journal.episodes_of(resident_id, options)
    episodes
  end

  # The allergies and the reactions of the resident (ADR 0133).
  defp allergies(resident_id, options) do
    {:ok, allergies} = Journal.allergies_of(resident_id, options)
    allergies
  end

  # The plans of care applied to the resident (ADR 0141), the newest first.
  defp runs(resident_id, options) do
    {:ok, runs} = Tasks.runs_of_resident(resident_id, options)
    runs
  end

  # The plans that a member can apply, the members that the tasks can be
  # for, and the form, for a person whose role applies a plan.
  defp assign_plans(socket) do
    if Tasks.role_can_run?(socket.assigns.role, :apply) do
      {:ok, plans} = Tasks.plans(options(socket))
      {:ok, members} = Rescord.Accounts.members([load: [:email]] ++ options(socket))

      assign(socket,
        plans: plans,
        plan_members: members |> Enum.map(&{to_string(&1.email), &1.user_id}) |> Enum.sort(),
        plan_form: plan_form(socket.assigns.today)
      )
    else
      assign(socket, plans: [], plan_members: [], plan_form: plan_form(socket.assigns.today))
    end
  end

  defp plan_form(today),
    do: to_form(%{"plan_id" => "", "starts_on" => Date.to_iso8601(today)}, as: :plan_run)

  # The measurements of each kind over time, for example the weight: the
  # page shows the newest of each, with a sparkline.
  defp measurements(resident_id, options) do
    {:ok, series} = Journal.series(resident_id, options)
    series
  end

  defp homes(resident_id, options) do
    {:ok, homes} = Locations.home(resident_id, options)
    homes
  end

  # The one measure kind whose standard unit is a mass, for "Record a
  # weight" (issue 43), for a person who writes in the journal.
  defp assign_weight_kind(socket) do
    kind =
      if Journal.role_can_write?(socket.assigns.role),
        do: CareComponents.weight_kind(RescordWeb.MeasurementUnits.read(options(socket)))

    assign(socket, weight_kind: kind)
  end

  # The block "Now" (issue 43, ADR 0136): the tasks of today of the
  # resident, of its groups and of where it lives, and the medication that
  # runs today. It reads the relations and the homes as the page has them.
  defp read_now(socket) do
    %{resident: resident, today: today, relations: relations, homes: homes} = socket.assigns

    {:ok, intake} =
      Rescord.Intake.steps(resident, [role: socket.assigns.role, today: today] ++ options(socket))

    assign(socket,
      now: CareComponents.facts(resident, today, relations, homes, options(socket)),
      intake: intake,
      now_at: DateTime.utc_now()
    )
  end

  # After a change of the tasks or of the journal by another person
  # (ADR 0096): the block, the conditions, the allergies and the newest
  # measurements. No form is assigned, so what the person typed stays.
  defp read_again(socket) do
    id = socket.assigns.resident.id

    socket
    |> assign(
      today: Rescord.Accounts.today(socket.assigns.organisation),
      episodes: episodes(id, options(socket)),
      allergies: allergies(id, options(socket)),
      runs: runs(id, options(socket)),
      measurements: measurements(id, options(socket))
    )
    |> read_now()
  end

  defp assign_forms(socket) do
    today = Date.to_iso8601(socket.assigns.today)

    assign(socket,
      arrival_form: to_form(%{"kind" => "", "arrived_on" => today, "note" => ""}, as: :arrival),
      departure_form:
        to_form(%{"kind" => "", "departed_on" => today, "note" => ""}, as: :departure),
      absence_form: to_form(%{"reason" => "", "expected_back_on" => ""}, as: :absence),
      identifier_form: to_form(%{"kind_id" => "", "value" => ""}, as: :identifier)
    )
  end

  @impl true
  def handle_event("record_arrival", %{"arrival" => params}, socket) when is_map(params) do
    %{
      resident_id: socket.assigns.resident.id,
      kind: params["kind"],
      arrived_on: params["arrived_on"],
      note: non_blank(params["note"])
    }
    |> Residents.record_arrival(options(socket))
    |> after_write(socket, :stay, "The arrival is recorded.")
  end

  def handle_event("record_departure", %{"departure" => params}, socket) when is_map(params) do
    %{
      resident_id: socket.assigns.resident.id,
      kind: params["kind"],
      departed_on: params["departed_on"],
      note: non_blank(params["note"])
    }
    |> Residents.record_departure(options(socket))
    |> after_write(socket, :stay, "The departure is recorded.")
  end

  def handle_event("withdraw_departure", _params, socket) do
    case socket.assigns.resident.departure do
      nil ->
        {:noreply, socket}

      departure ->
        departure
        |> Residents.withdraw_departure(options(socket))
        |> after_write(socket, :stay, "The departure is withdrawn.")
    end
  end

  def handle_event("start_absence", %{"absence" => params}, socket) when is_map(params) do
    at(socket, params["at"], "The absence is recorded.", fn options ->
      Residents.start_absence(
        %{
          resident_id: socket.assigns.resident.id,
          reason: params["reason"],
          expected_back_on: non_blank(params["expected_back_on"])
        },
        options
      )
    end)
  end

  def handle_event("finish_absence", params, socket) do
    case socket.assigns.resident.absence do
      nil ->
        {:noreply, socket}

      absence ->
        at(
          socket,
          get_in(params, ["back", "at"]),
          "The resident is back.",
          &Residents.finish_absence(absence, &1)
        )
    end
  end

  def handle_event("add_identifier", %{"identifier" => params}, socket) when is_map(params) do
    %{
      resident_id: socket.assigns.resident.id,
      kind_id: non_blank(params["kind_id"]),
      value: params["value"]
    }
    |> Residents.add_identifier(options(socket))
    |> after_write(socket, :identifiers, "The identifier is added.")
  end

  def handle_event("record_parent", %{"parent" => params}, socket) when is_map(params) do
    %{
      resident_id: socket.assigns.resident.id,
      parent_id: non_blank(params["parent_id"]),
      role: params["role"]
    }
    |> Residents.record_parent(options(socket))
    |> after_write(socket, :relations, "The parent is recorded.")
  end

  def handle_event("remove_parent", %{"id" => id}, socket) when is_binary(id) do
    case Enum.find(socket.assigns.relations.parents, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      link ->
        link
        |> Residents.remove_parent(options(socket))
        |> after_write(socket, :relations, "The parent is removed.")
    end
  end

  # A family that is there, or a new one with the name that the person gave.
  def handle_event("add_to_family", %{"family" => params}, socket) when is_map(params) do
    family =
      case {non_blank(params["family_id"]), non_blank(params["name"])} do
        {nil, nil} -> {:error, :nothing}
        {nil, name} -> Residents.name_family(name, options(socket))
        {id, _name} -> {:ok, %{id: id}}
      end

    case family do
      {:ok, %{id: family_id}} ->
        %{resident_id: socket.assigns.resident.id, family_id: family_id}
        |> Residents.add_to_family(options(socket))
        |> after_write(socket, :relations, "The resident is in the family.")

      {:error, :nothing} ->
        {:noreply, refuse(socket, :relations, ["Choose a family, or give a new one a name."])}

      {:error, error} ->
        {:noreply, refuse(socket, :relations, Rescord.Accounts.error_messages(error))}
    end
  end

  def handle_event("remove_from_family", %{"id" => id}, socket) when is_binary(id) do
    case Enum.find(socket.assigns.relations.families, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      membership ->
        membership
        |> Residents.remove_from_family(options(socket))
        |> after_write(socket, :relations, "The resident is out of the family.")
    end
  end

  def handle_event("remove_resident", _params, socket) do
    case Residents.remove_resident(socket.assigns.resident, options(socket)) do
      :ok ->
        {:noreply,
         socket
         |> put_flash(:info, "The resident is removed.")
         |> push_navigate(to: ~p"/o/#{socket.assigns.organisation.short_name}/residents")}

      {:error, error} ->
        {:noreply, refuse(socket, :removal, Rescord.Accounts.error_messages(error))}
    end
  end

  def handle_event("remove_identifier", %{"id" => id}, socket) when is_binary(id) do
    # Only an identifier of this resident: the page has them in hand.
    case Enum.find(socket.assigns.resident.identifiers, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      identifier ->
        identifier
        |> Residents.remove_identifier(options(socket))
        |> after_write(socket, :identifiers, "The identifier is removed.")
    end
  end

  # Done on a task of the block "Now". Only a task that the block shows:
  # another id does nothing. The action refuses a task that another member
  # finished first. The block reads again, with no navigation, so the focus
  # stays near (ADR 0090).
  def handle_event("complete", %{"id" => id}, socket) when is_binary(id) do
    with %{tasks: rows} <- socket.assigns.now,
         %{task: task} <- Enum.find(rows, &(&1.task.id == id)) do
      case Tasks.complete_task(task, %{}, options(socket)) do
        {:ok, _task} ->
          {:noreply,
           socket
           |> assign(problems: [], problems_at: nil)
           |> put_flash(:info, "The task #{task.title} is done.")
           |> read_again()}

        {:error, error} ->
          {:noreply,
           socket
           |> refuse(:now, Rescord.Accounts.error_messages(error))
           |> read_again()}
      end
    else
      _not_on_the_page -> {:noreply, socket}
    end
  end

  # The allergies of the resident (ADR 0133). A change or a removal is of
  # an allergy of this page: the page has them in hand.
  def handle_event("record_allergy", %{"allergy" => fields}, socket) when is_map(fields) do
    socket
    |> options()
    |> then(
      &Journal.record_allergy(
        Map.put(allergy_facts(fields), :resident_id, socket.assigns.resident.id),
        &1
      )
    )
    |> after_write(socket, :page, "The allergy is recorded.")
  end

  def handle_event("revise_allergy", %{"allergy_id" => id, "allergy" => fields}, socket)
      when is_binary(id) and is_map(fields) do
    case Enum.find(socket.assigns.allergies, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      allergy ->
        allergy
        |> Journal.revise_allergy(allergy_facts(fields), options(socket))
        |> after_write(socket, :page, "The allergy #{allergy.substance} is saved.")
    end
  end

  def handle_event("remove_allergy", %{"id" => id}, socket) when is_binary(id) do
    case Enum.find(socket.assigns.allergies, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      allergy ->
        allergy
        |> Journal.remove_allergy(options(socket))
        |> after_write(socket, :page, "The allergy #{allergy.substance} is removed.")
    end
  end

  # A plan of care applied to this resident from day 0 (ADR 0141). The plan
  # is read again by its id as the person, inside the action.
  def handle_event("apply_plan", %{"plan_run" => fields}, socket) when is_map(fields) do
    assignee_ids =
      fields["assignee_ids"]
      |> List.wrap()
      |> Enum.filter(&is_binary/1)
      |> Enum.reject(&(&1 == ""))

    with plan_id when is_binary(plan_id) <- non_blank(fields["plan_id"]),
         {:ok, starts_on} <- Date.from_iso8601(to_string(fields["starts_on"])) do
      plan_id
      |> Tasks.apply_plan([socket.assigns.resident.id], starts_on, assignee_ids, options(socket))
      |> after_write(socket, :plans, "The plan is applied.")
    else
      _no_plan_or_day ->
        {:noreply, refuse(socket, :plans, ["Choose a plan and its day 0"])}
    end
  end

  # A stop of a run of this page: the page has them in hand.
  def handle_event("stop_run", %{"run_id" => id}, socket) when is_binary(id) do
    case Enum.find(socket.assigns.runs, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      run ->
        run
        |> Tasks.stop_run(options(socket))
        |> after_write(socket, :plans, "The plan #{run.plan_name} is stopped.")
    end
  end

  # Ignore an event that this page does not know.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  # The facts of an allergy from its form. A category and a certainty that
  # Rescord does not know are no value: the action refuses them.
  defp allergy_facts(fields) do
    %{
      substance: non_blank(fields["substance"]),
      category: non_blank(fields["category"]),
      reaction: non_blank(fields["reaction"]),
      severe: fields["severe"] == "true",
      certainty: non_blank(fields["certainty"]) || "confirmed",
      last_reacted_on: non_blank(fields["last_reacted_on"])
    }
  end

  # Opens the page again after a write, or shows what was wrong. A new page
  # reads the resident again, and its forms are empty: a form that stays on
  # the page keeps what the person typed.
  # Runs a write at the time that the member gave, which is a local time of
  # the organisation and never after now, or at this instant with no time.
  defp at(socket, text, words, write) do
    case Rescord.Accounts.instant(socket.assigns.organisation, text) do
      {:ok, nil} ->
        socket |> options() |> write.() |> after_write(socket, :stay, words)

      {:ok, instant} ->
        ([as_of: instant] ++ options(socket)) |> write.() |> after_write(socket, :stay, words)

      {:error, error} ->
        {:noreply, refuse(socket, :stay, Rescord.Accounts.error_messages(error))}
    end
  end

  # The problems of a refused write, with the part of the page whose form
  # was sent: the part draws them (issue 35). A person can send the event of
  # the removal, which the page does not draw for them: the problems are
  # then below the header.
  defp refuse(socket, :removal, problems) do
    at = if can?(socket.assigns.role, :resident, :remove), do: :removal, else: :page
    assign(socket, problems: problems, problems_at: at)
  end

  defp refuse(socket, at, problems), do: assign(socket, problems: problems, problems_at: at)

  defp after_write(result, socket, at, words) do
    case result do
      {:error, error} ->
        {:noreply, refuse(socket, at, Rescord.Accounts.error_messages(error))}

      _done ->
        socket = put_flash(socket, :info, words)

        {:noreply,
         push_navigate(socket,
           to:
             ~p"/o/#{socket.assigns.organisation.short_name}/residents/#{socket.assigns.resident.id}"
         )}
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
      section={:residents}
    >
      <.header icon={Icons.section(:residents)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/residents"}>Residents</:crumb>
        {@resident.name || "A resident with no name"}
        <:subtitle>
          {@resident.species.label} · {ResidentWords.sex(@resident.sex)} ·
          <.state kind={ResidentWords.status_kind(@resident.status)}>
            {ResidentWords.status(@resident.status)}
          </.state>
        </:subtitle>
        <:actions>
          <.link
            :if={@ruby?}
            navigate={~p"/o/#{@organisation.short_name}/ruby?#{[about: "resident:#{@resident.id}"]}"}
            data-variant="secondary"
            id="ask-ruby"
          >
            <.icon name={Icons.section(:ruby)} /> Ask Ruby
          </.link>
          <.link
            :if={can?(@role, :resident, :revise)}
            navigate={~p"/o/#{@organisation.short_name}/residents/#{@resident.id}/edit"}
            data-variant="secondary"
          >
            <.icon name="pencil" /> Change the facts
          </.link>
        </:actions>
      </.header>

      <.problems list={@problems} at={@problems_at} here={:page} />

      <RescordWeb.PhotoComponents.profile
        photo={@profile_photo}
        organisation={@organisation}
        resident={@resident}
      />

      <CareComponents.now
        now={@now}
        resident={@resident}
        organisation={@organisation}
        role={@role}
        today={@today}
        at={@now_at}
        people={@people}
        problems={@problems}
        problems_at={@problems_at}
      />

      <CareComponents.add_record
        :if={@resident.status != :left}
        organisation={@organisation}
        resident={@resident}
        can_write?={Journal.role_can_write?(@role)}
        weight_kind={@weight_kind}
        dose?={@now != nil and @now.medication != []}
      />

      <CareComponents.intake
        steps={@intake}
        organisation={@organisation}
        resident={@resident}
        weight_kind={@weight_kind}
      />

      <.journal_summary
        measurements={@measurements}
        organisation={@organisation}
        resident={@resident}
        can_write?={Journal.role_can_write?(@role)}
        weight_kind={@weight_kind}
      />

      <RescordWeb.ConditionComponents.resident_conditions
        episodes={@episodes}
        organisation={@organisation}
        resident={@resident}
        today={@today}
        can_write?={Journal.role_can_write?(@role)}
      />

      <RescordWeb.AllergyComponents.resident_allergies
        allergies={@allergies}
        resident={@resident}
        today={@today}
        can_record?={Journal.role_can_allergy?(@role, :record)}
        can_remove?={Journal.role_can_allergy?(@role, :remove)}
        drafts={@drafts}
      />

      <RescordWeb.PlanComponents.resident_plans
        runs={@runs}
        plans={@plans}
        members={@plan_members}
        form={@plan_form}
        today={@today}
        organisation={@organisation}
        can_apply?={Tasks.role_can_run?(@role, :apply)}
        can_stop?={Tasks.role_can_run?(@role, :stop)}
        problems={@problems}
        problems_at={@problems_at}
      />

      <.stay
        homes={@homes}
        organisation={@organisation}
        resident={@resident}
        role={@role}
        arrival_form={@arrival_form}
        absence_form={@absence_form}
        departure_form={@departure_form}
        problems={@problems}
        problems_at={@problems_at}
      />

      <.about resident={@resident} today={@today} />

      <.relations
        relations={@relations}
        organisation={@organisation}
        role={@role}
        other_residents={@other_residents}
        parent_form={@parent_form}
        family_form={@family_form}
        other_families={@other_families}
        problems={@problems}
        problems_at={@problems_at}
      />

      <.identifiers
        resident={@resident}
        role={@role}
        identifier_kinds={@identifier_kinds}
        identifier_form={@identifier_form}
        problems={@problems}
        problems_at={@problems_at}
      />

      <.facts_history
        :if={length(@names) > 1 or length(@desex_statuses) > 1}
        names={@names}
        organisation={@organisation}
        desex_statuses={@desex_statuses}
      />
      <RescordWeb.ReportComponents.resident_documents
        organisation={@organisation}
        resident={@resident}
      />
      <Comments.render state={@comments} record={@resident.name || "this resident"} />
      <.removal
        :if={can?(@role, :resident, :remove)}
        resident={@resident}
        problems={@problems}
        problems_at={@problems_at}
      />
    </Layouts.app>
    """
  end
end
