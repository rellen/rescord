defmodule RescordWeb.TimelineLive do
  @moduledoc """
  The timeline of a resident, at
  `/o/<short name>/residents/<id>/timeline` (ADR 0035 and ADR 0145): its
  journal entries together with the changes that Rescord recorded, the
  newest first, in pages of whole days.

  `?to=<day>` opens the page whose newest day is that day; a day that is
  no date is ignored. "Older events" links to the next page, and "Back to
  the newest" to the page with no `to`.

  The page reads only. A member writes an entry on the journal page, and
  records a change on the page of the resident, of a group or of a location.
  """

  use RescordWeb, :live_view

  import RescordWeb.TimelineComponents

  alias Rescord.{Accounts, Locations, Residents, Timeline}
  alias RescordWeb.TimelineWords

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    options = [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]

    with {:ok, _uuid} <- Ecto.UUID.cast(id),
         {:ok, %{} = resident} <- Residents.resident(id, [load: [:name]] ++ options) do
      {:ok, tree} = Locations.tree(options)
      {:ok, groups} = Residents.groups_with_facts(options)

      {:ok,
       assign(socket,
         resident: resident,
         options: options,
         page_title: "Timeline of #{name(resident)}",
         people: Accounts.labels(options),
         names: %{
           locations:
             for({node, _depth} <- Locations.flat(tree), into: %{}) do
               {node.location.id, node.location.name}
             end,
           groups: Map.new(groups, &{&1.id, TimelineWords.group(&1)})
         }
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
  def handle_params(params, _uri, socket) do
    to = day(params["to"])

    {:ok, page} =
      Timeline.page(socket.assigns.resident.id, [to: to] ++ socket.assigns.options)

    {:noreply,
     assign(socket,
       to: to,
       days: page.days,
       next: page.next,
       today: Accounts.today(socket.assigns.organisation)
     )}
  end

  # A day of the address, or `nil` for one that is no date.
  defp day(text) when is_binary(text) do
    case Date.from_iso8601(text) do
      {:ok, date} -> date
      {:error, _reason} -> nil
    end
  end

  defp day(_nothing), do: nil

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

      <p :if={@days == [] and is_nil(@to)}>
        Nothing yet. The journal entries, and the changes to the stay, the location and the groups of the resident, show here.
      </p>

      <section :if={@days != [] or @to} id="timeline" aria-labelledby="happened-heading">
        <h2 id="happened-heading">What happened</h2>

        <p :if={@to}>
          <.link patch={timeline_path(@organisation, @resident)}>Back to the newest</.link>
        </p>

        <.timeline_day
          :for={{day, events} <- @days}
          :key={Date.to_iso8601(day)}
          day={day}
          today={@today}
          events={events}
          organisation={@organisation}
          names={@names}
          people={@people}
          current_user={@current_user}
        />

        <p :if={@next}>
          <.link patch={timeline_path(@organisation, @resident) <> "?to=#{Date.to_iso8601(@next)}"}>
            Older events
          </.link>
        </p>
      </section>
    </Layouts.app>
    """
  end
end
