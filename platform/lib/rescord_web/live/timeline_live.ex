defmodule RescordWeb.TimelineLive do
  @moduledoc """
  The timeline of a resident, at
  `/o/<short name>/residents/<id>/timeline` (ADR 0035 and ADR 0145): its
  journal entries together with the changes that Rescord recorded, the
  newest first, in pages of whole days.

  The filter is in the address (part 6 of issue 45): `what` is one choice
  of a fixed list, found by its text, and `from` and `to` are days of the
  organisation; a value that is not one of those is ignored. `to` is also
  the newest day of a page: "Older events" links to the next page, and
  "Back to the newest" to the page with no `to`.

  The page reads only. A member writes an entry on the journal page, and
  records a change on the page of the resident, of a group or of a location.
  """

  use RescordWeb, :live_view

  import RescordWeb.TimelineComponents

  alias Rescord.{Accounts, Journal, Locations, Residents, Tasks, Timeline}
  alias RescordWeb.LiveChanges
  alias RescordWeb.TimelineWords

  # The choices of "What": the text in the address, the words, and what
  # the timeline reads.
  @choices [
    {"everything", "Everything", []},
    {"journal", "Journal", [only: [:entry]]},
    {"medical", "Medical history",
     [only: [:entry, :episode, :allergy], kinds: Rescord.Journal.EntryKind.medical()]},
    {"stay", "Stay", [only: [:name, :arrival, :departure, :absence]]},
    {"housing", "Housing", [only: [:placement]]},
    {"groups", "Groups", [only: [:group_member]]},
    {"conditions", "Conditions", [only: [:entry, :episode], kinds: [:diagnosis]]},
    {"tasks", "Tasks", [only: [:task]]},
    {"own-tasks", "Its own tasks only", [only: [:task], own_tasks: true]}
  ]

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    options = [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]

    with {:ok, _uuid} <- Ecto.UUID.cast(id),
         {:ok, %{} = resident} <- Residents.resident(id, [load: [:name]] ++ options) do
      {:ok,
       socket
       |> LiveChanges.listen([Journal, Residents, Locations, Tasks], &read_again/1)
       |> assign(
         resident: resident,
         options: options,
         page_title: "Timeline of #{name(resident)}",
         people: Accounts.labels(options),
         names: names(options)
       )}
    else
      _no_resident ->
        {:ok,
         socket
         |> put_flash(:error, "That resident is not in the register.")
         |> push_navigate(to: ~p"/o/#{socket.assigns.organisation.short_name}/residents")}
    end
  end

  @impl true
  def handle_params(params, _uri, socket), do: {:noreply, read(socket, params)}

  # The newest page reads again after a change of the journal, the
  # residents, the locations or the tasks (part 8 of issue 45). An older
  # page does not: nothing new enters it.
  defp read_again(%{assigns: %{to: nil, params: params}} = socket) do
    socket
    |> assign(:names, names(socket.assigns.options))
    |> read(params)
  end

  defp read_again(socket), do: socket

  # The names of the locations and of the groups, which the lines name.
  defp names(options) do
    {:ok, tree} = Locations.tree(options)
    {:ok, groups} = Residents.groups_with_facts(options)

    %{
      locations:
        for({node, _depth} <- Locations.flat(tree), into: %{}) do
          {node.location.id, node.location.name}
        end,
      groups: Map.new(groups, &{&1.id, TimelineWords.group(&1)})
    }
  end

  defp read(socket, params) do
    {what, reads} = choice(params["what"])
    from = day(params["from"])
    to = day(params["to"])

    {:ok, page} =
      Timeline.page(
        socket.assigns.resident.id,
        [from: from, to: to] ++ reads ++ socket.assigns.options
      )

    now = DateTime.utc_now()
    tasks? = is_nil(reads[:only]) or :task in reads[:only]

    {:ok, coming} =
      if is_nil(to) and tasks?,
        do:
          Timeline.coming(
            socket.assigns.resident.id,
            [now: now, own_tasks: reads[:own_tasks] || false] ++ socket.assigns.options
          ),
        else: {:ok, []}

    assign(socket,
      params: params,
      what: what,
      from: from,
      to: to,
      coming: coming,
      now: now,
      filtered?: what != "everything" or not is_nil(from) or not is_nil(to),
      choices: for({value, words, _reads} <- @choices, do: {words, value}),
      days: page.days,
      next: page.next,
      today: Accounts.today(socket.assigns.organisation)
    )
  end

  # A choice of the address, or "Everything" for one that is not in the list.
  defp choice(text) do
    case List.keyfind(@choices, text, 0) do
      {value, _words, reads} -> {value, reads}
      nil -> {"everything", []}
    end
  end

  # A day of the address, or `nil` for one that is no date.
  defp day(text) when is_binary(text) do
    case Date.from_iso8601(text) do
      {:ok, date} -> date
      {:error, _reason} -> nil
    end
  end

  defp day(_nothing), do: nil

  # A change of the filter starts at the newest page of it.
  @impl true
  def handle_event("filter", params, socket) do
    query =
      for key <- ["what", "from", "to"],
          value = params[key],
          value not in [nil, "", "everything"],
          do: {key, value}

    {:noreply, push_patch(socket, to: address(socket.assigns, query))}
  end

  # Ignore an event that this page does not know.
  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  defp name(resident), do: resident.name || "a resident with no name"

  defp resident_path(organisation, resident),
    do: ~p"/o/#{organisation.short_name}/residents/#{resident.id}"

  defp timeline_path(organisation, resident),
    do: resident_path(organisation, resident) <> "/timeline"

  # The address of the timeline with a query, its values in the order given.
  defp address(assigns, []), do: timeline_path(assigns.organisation, assigns.resident)

  defp address(assigns, query),
    do: timeline_path(assigns.organisation, assigns.resident) <> "?" <> URI.encode_query(query)

  # The filter of the page as a query, with the newest day `to`.
  defp filter_query(assigns, to) do
    for {key, value} <- [
          what: if(assigns.what != "everything", do: assigns.what),
          from: assigns.from && Date.to_iso8601(assigns.from),
          to: to && Date.to_iso8601(to)
        ],
        value,
        do: {key, value}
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
      <.header icon={Icons.section(:timeline)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/residents"}>Residents</:crumb>
        <:crumb navigate={resident_path(@organisation, @resident)}>{name(@resident)}</:crumb>
        Timeline of {name(@resident)}
        <:subtitle>
          The journal entries and the changes that Rescord recorded, the newest first
        </:subtitle>
        <:actions>
          <.link
            navigate={resident_path(@organisation, @resident) <> "/journal"}
            data-variant="secondary"
          >
            The journal
          </.link>
        </:actions>
      </.header>

      <form
        id="timeline-filter"
        aria-label="Filter the timeline"
        action={timeline_path(@organisation, @resident)}
        phx-change="filter"
        phx-submit="filter"
      >
        <.input
          id="timeline-what"
          name="what"
          type="select"
          label="What"
          options={@choices}
          value={@what}
          hint="What the timeline shows. From and To are days, both kept."
        />
        <.input id="timeline-from" name="from" type="date" label="From" value={@from} />
        <.input id="timeline-to" name="to" type="date" label="To" value={@to} />
        <noscript><button type="submit">Filter</button></noscript>
      </form>

      <section :if={@coming != []} id="coming" aria-labelledby="coming-heading" data-future>
        <h2 id="coming-heading">Due and coming</h2>
        <ol aria-labelledby="coming-heading">
          <.coming_task
            :for={row <- @coming}
            :key={row.task.id}
            row={row}
            now={@now}
            organisation={@organisation}
          />
        </ol>
      </section>

      <p :if={@days == [] and @coming == [] and not @filtered?}>
        Nothing yet. The journal entries, the tasks and the changes to the stay, the housing and the groups show here.
      </p>

      <p :if={@days == [] and @filtered?} id="timeline-nothing">
        Nothing matches the filter.
        <.link patch={timeline_path(@organisation, @resident)}>Clear the filter</.link>
      </p>

      <section :if={@days != []} id="timeline" aria-labelledby="happened-heading">
        <h2 id="happened-heading">What happened</h2>

        <p :if={@to}>
          <.link patch={address(assigns, filter_query(assigns, nil))}>Back to the newest</.link>
        </p>

        <.timeline_day
          :for={{day, lines} <- @days}
          :key={Date.to_iso8601(day)}
          day={day}
          today={@today}
          lines={lines}
          organisation={@organisation}
          names={@names}
          people={@people}
          current_user={@current_user}
        />

        <p :if={@next}>
          <.link patch={address(assigns, filter_query(assigns, @next))}>
            Older events
          </.link>
        </p>
      </section>
    </Layouts.app>
    """
  end
end
