defmodule RescordWeb.ResidentsLive do
  @moduledoc """
  The residents of an organisation, at `/o/<short name>/residents`.

  Each member sees the list, with a search by name or by markings, a filter
  by species, by sex and by status, a sort, and a choice of how many
  residents a page shows. Rescord calculates the status of each resident at
  the instant of the read.

  The address holds the search, the filters, the sort and the page
  (ADR 0084), so a member who opens a resident and goes back finds the list
  as it was, and can keep or send the address of a filtered list. Cinder
  reads those parameters, and this page reads none of them.

  The profile picture of each resident shows beside its name (ADR 0055).
  Cinder reads the residents, and the pictures are in another domain, so
  the page reads the pictures of the organisation once, when it opens.

  A person who can put a resident in a group or move it chooses residents
  with the box of each row, and acts on them in the bar of the chosen
  residents (issue 49, ADR 0137): put them in a group, and move them to a
  location. `RescordWeb.Choice` holds the choice.

  Each member can keep a view of the list, which it opens with when the
  address has no filter (`RescordWeb.SavedViews`, ADR 0137). Its hook is
  declared before `use Cinder.UrlSync`, so that it runs first.
  """

  use RescordWeb, :live_view
  use Cinder.UrlSync

  alias Rescord.{Accounts, Lists, Locations, Photos, Residents}

  alias RescordWeb.{
    Choice,
    PhotoComponents,
    ResidentComponents,
    ResidentWords,
    SavedViewComponents
  }

  on_mount {RescordWeb.SavedViews, :residents}
  @impl true
  def mount(_params, _session, socket) do
    role = socket.assigns.role
    can_group? = Residents.role_can?(role, :group_member, :put_in_group)
    can_move? = Locations.role_can?(role, :placement, :place_residents)

    {:ok,
     socket
     |> Choice.start()
     |> assign(
       page_title: "Residents",
       portraits: portraits(socket),
       species: species(socket),
       can_register?: Residents.role_can?(role, :resident, :register),
       can_group?: can_group?,
       can_move?: can_move?,
       problems: [],
       groups: if(can_group?, do: groups(socket), else: []),
       locations: if(can_move?, do: locations(socket), else: [])
     )}
  end

  # A new address is a new filter, search, sort or page: the choice holds
  # only the rows on the screen (ADR 0137). The query of the list is made
  # here, once for each address: Cinder clears its choice when the query
  # changes, and the query holds the instant of the read.
  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply,
     socket
     |> Choice.changed("residents", socket.assigns[:params], params)
     |> assign(params: params)
     |> assign_query()}
  end

  defp assign_query(socket) do
    assign(socket,
      residents_query:
        Residents.query_to_residents(%{},
          load: Residents.summary(),
          query: [sort: [name: :asc]],
          actor: socket.assigns.current_user,
          tenant: socket.assigns.organisation
        )
    )
  end

  defp options(socket),
    do: [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]

  # The open groups of the organisation, by name.
  defp groups(socket) do
    case Residents.groups_with_facts(options(socket)) do
      {:ok, groups} -> groups |> Enum.map(&{Residents.group_name(&1), &1.id}) |> Enum.sort()
      {:error, _error} -> []
    end
  end

  # The locations, as a tree, as the tasks page draws it.
  defp locations(socket) do
    case Locations.tree(options(socket)) do
      {:ok, tree} ->
        for {node, depth} <- Locations.flat(tree),
            do: {String.duplicate("– ", depth) <> node.location.name, node.location.id}

      {:error, _error} ->
        []
    end
  end

  # Each species of the organisation, as the choices of the filter. A
  # species that an administrator retired is one of them: a resident can
  # still have it.
  defp species(socket) do
    options = [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]

    case Lists.values(:species, options) do
      {:ok, values} -> Enum.map(values, &{to_string(&1.label), &1.id})
      {:error, _error} -> []
    end
  end

  # The link to the thumbnail of the profile picture of each resident that has
  # one, by the id of the resident. A person who cannot read the pictures
  # gets none, and the page shows the list without them.
  defp portraits(socket) do
    organisation = socket.assigns.organisation

    case Photos.all_profile_photos(actor: socket.assigns.current_user, tenant: organisation) do
      {:ok, photos} ->
        Map.new(photos, fn {resident_id, photo} ->
          {resident_id, PhotoComponents.thumbnail_url(organisation, photo)}
        end)

      {:error, _error} ->
        %{}
    end
  end

  # The names of the address that a saved view keeps, in the words of the
  # filters (ADR 0137).
  defp view_fields(assigns) do
    [
      {"species_id", "Species", assigns.species},
      {"sex", "Sex", ResidentWords.options(:sex)},
      {"status", "Status", ResidentWords.options(:status)},
      {"search", "Search", nil},
      {"sort", "Sort",
       [{"Name", "name"}, {"Species", "species_label"}, {"Arrived", "arrived_on"}]},
      {"page_size", "Residents on a page", nil}
    ]
  end

  # The search of the list: the text is in the name or in the markings of a
  # resident. The markings have no column, so Cinder cannot search them by
  # itself.
  defp search(query, _columns, text), do: Residents.with_text(query, text)

  @impl true
  def handle_event("put_in_group", %{"group_id" => group_id}, socket) when is_binary(group_id) do
    group = Enum.find(socket.assigns.groups, fn {_name, id} -> id == group_id end)

    act(socket, fn query, opts ->
      with {:ok, ids} <- Residents.choosable(query, opts),
           {:ok, result} <- Residents.put_in_group(group_id, ids, opts) do
        {:ok, put_words(result, group)}
      end
    end)
  end

  def handle_event("move_chosen", %{"location_id" => location_id} = fields, socket)
      when is_binary(location_id) do
    location = Enum.find(socket.assigns.locations, fn {_name, id} -> id == location_id end)

    case Accounts.instant(socket.assigns.organisation, fields["at"]) do
      {:ok, at} ->
        act(socket, fn query, opts ->
          with {:ok, ids} <- Residents.choosable(query, opts),
               {:ok, count} <- Locations.place_residents(ids, location_id, at, opts) do
            {:ok, move_words(count, location)}
          end
        end)

      {:error, error} ->
        {:noreply, assign(socket, problems: Accounts.error_messages(error))}
    end
  end

  def handle_event("clear_choice", _params, socket) do
    {:noreply,
     socket
     |> Choice.clear("residents")
     |> push_event("focus", %{to: "main h1"})}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # An action on the chosen residents: the status says what changed, the
  # choice is cleared, and the focus goes to the heading of the list,
  # because the bar is gone. A refusal names the resident, changes none,
  # and keeps the choice.
  defp act(socket, action) do
    case Choice.run(socket, action, socket.assigns.residents_query) do
      {:ok, words} when is_binary(words) ->
        {:noreply,
         socket
         |> assign(problems: [])
         |> Choice.clear("residents")
         |> assign_query()
         |> put_flash(:info, words)
         |> push_event("focus", %{to: "main h1"})}

      {:error, error} ->
        {:noreply,
         socket
         |> assign(problems: Accounts.error_messages(error))
         |> push_event("focus", %{to: "main h1"})}

      _other ->
        {:noreply, socket}
    end
  end

  defp put_words(%{put: 0, already: already}, {name, _id}),
    do: "#{the(already)} in #{name} already."

  defp put_words(%{put: put, already: 0}, {name, _id}),
    do: "Put #{RescordWeb.Locale.count(put, "resident", "residents")} in #{name}."

  defp put_words(%{put: put, already: already}, {name, _id}),
    do:
      "Put #{RescordWeb.Locale.count(put, "resident", "residents")} in #{name}. " <>
        "#{RescordWeb.Locale.count(already, "was", "were")} in it already."

  defp put_words(%{put: put}, nil),
    do: "Put #{RescordWeb.Locale.count(put, "resident", "residents")} in the group."

  defp the(1), do: "The resident was"
  defp the(count), do: "The #{RescordWeb.Locale.count(count, "resident", "residents")} were"

  defp move_words(count, location) do
    name = if location, do: elem(location, 0) |> String.trim_leading("– "), else: "the location"
    "Moved #{RescordWeb.Locale.count(count, "resident", "residents")} to #{name}."
  end

  # The choice of the rows, as Cinder tells it, and each read of the list:
  # a chosen resident that left the list leaves the choice (ADR 0137).
  @impl true
  def handle_info({:chosen, %{component_id: "residents"} = payload}, socket),
    do: {:noreply, Choice.heard(socket, payload)}

  def handle_info({:collection_read, %{id: "residents", query: query}}, socket),
    do: {:noreply, Choice.read(socket, "residents", query, &Residents.choosable/2)}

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
      section={:residents}
    >
      <.header icon={Icons.section(:residents)}>
        Residents
        <:subtitle>The animals in the care of {@organisation.name}</:subtitle>
        <:actions>
          <.link
            navigate={~p"/o/#{@organisation.short_name}/residents/conditions"}
            data-variant="secondary"
          >
            <.icon name="pulse" /> Conditions
          </.link>
          <.link
            :if={@can_register?}
            navigate={~p"/o/#{@organisation.short_name}/residents/new"}
            data-variant="primary"
            data-shortcut="n"
            aria-keyshortcuts="n"
          >
            <.icon name="plus" /> New resident
          </.link>
          <RescordWeb.ReportComponents.report_link
            id="register-report"
            href={~p"/o/#{@organisation.short_name}/reports/register.pdf"}
          >
            Register (PDF)
          </RescordWeb.ReportComponents.report_link>
        </:actions>
      </.header>

      <.problems list={@problems} />

      <SavedViewComponents.saved_view view={@saved_view} fields={view_fields(assigns)} />

      <section id="residents-list" aria-label="The residents">
        <SavedViewComponents.your_view applied?={@view_applied?} whole_list={@whole_list} />
        <Cinder.collection
          id="residents"
          query={@residents_query}
          actor={@current_user}
          tenant={@organisation}
          url_state={@url_state}
          page_size={[default: 25, options: [25, 50, 100]]}
          search={[placeholder: "Name or markings", fn: &search/3]}
          selectable={@can_group? or @can_move?}
          on_selection_change={:chosen}
          on_query_change={:collection_read}
          click={fn _resident -> nil end}
        >
          <:controls :let={controls}><.filter_block controls={controls} /></:controls>
          <:filter
            field="species_id"
            type="select"
            label="Species"
            prompt="Any species"
            options={@species}
          />
          <:empty :let={found}>
            <p :if={found.filtered?}>No resident matches the search and the filters.</p>
            <p :if={not found.filtered?}>
              The register has no resident yet.{if @can_register?, do: " Add one with New resident."}
            </p>
          </:empty>
          <:col :let={resident} field="name" label="Name" sort search>
            <.link navigate={~p"/o/#{@organisation.short_name}/residents/#{resident.id}"}>
              <PhotoComponents.portrait url={@portraits[resident.id]} name={resident.name} />
              {resident.name || "A resident with no name"}
            </.link>
          </:col>
          <:col :let={resident} field="species_label" label="Species" sort>
            <span data-label="Species">{resident.species_label}</span>
          </:col>
          <:col
            :let={resident}
            field="sex"
            label="Sex"
            filter={[type: :select, prompt: "Any sex", options: ResidentWords.options(:sex)]}
          >
            <span data-label="Sex">{ResidentWords.sex(resident.sex)}</span>
          </:col>
          <:col
            :let={resident}
            field="status"
            label="Status"
            filter={[type: :select, prompt: "Any status", options: ResidentWords.options(:status)]}
          >
            <span data-label="Status">
              <.state kind={ResidentWords.status_kind(resident.status)}>
                {ResidentWords.status(resident.status)}
              </.state>
            </span>
          </:col>
          <:col :let={resident} field="arrived_on" label="Arrived" sort>
            <span data-label="Arrived">{ResidentWords.date(resident.arrived_on) || "Not yet"}</span>
          </:col>
        </Cinder.collection>
        <ResidentComponents.chosen_residents
          count={Choice.count(@chosen)}
          groups={@groups}
          locations={@locations}
          can_group?={@can_group?}
          can_move?={@can_move?}
        />
      </section>
    </Layouts.app>
    """
  end
end
