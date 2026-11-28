defmodule RescordWeb.ExportLive do
  @moduledoc """
  The export of the data of an organisation, at `/o/<short name>/export`
  (ADR 0054). A person whose role has the power `export` chooses a date,
  today at first, and downloads one ZIP with a CSV file for each table, as
  the data stood at the end of that day.

  The form posts to `RescordWeb.ExportController`, because a page of
  LiveView cannot send a file. A person without the power reads why there is
  no form.
  """

  use RescordWeb, :live_view

  alias Rescord.Accounts

  @impl true
  def mount(_params, _session, socket) do
    today = Accounts.today(socket.assigns.organisation)

    {:ok,
     assign(socket,
       page_title: "Export the data",
       can_export?: Accounts.role_can_export?(socket.assigns.role),
       today: Date.to_iso8601(today)
     )}
  end

  @impl true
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
      section={:home}
    >
      <.header icon={Icons.section(:export)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}"}>{@organisation.name}</:crumb>
        Export the data
        <:subtitle>A copy of the data of {@organisation.name}, as files of CSV.</:subtitle>
      </.header>

      <section aria-labelledby="export-heading">
        <h2 id="export-heading">What the export holds</h2>
        <p>
          One ZIP file, with a CSV file for each table: the residents and their facts, the
          families and the groups, the housing and the placements, the journal with its
          medical details and its conditions, the records of the photos and the albums, the
          tasks and the routines, the inventory and the suppliers, the expenses and their
          receipts, the comments, the requests and the settings of privacy, the lists of
          values, the roles and the members. A file <code>README.txt</code>
          says what each file and column holds, and how the files name each other.
        </p>
        <p>
          The data is as it stood at the end of the day that you choose, in the time zone of
          the organisation. The tasks, the routines and the members keep no history, so they
          are as they are now. The files themselves are not in the export: the photos, the
          PDFs of the journal and the receipts have their records in it, and not their
          contents.
        </p>
      </section>

      <section :if={@can_export?} aria-labelledby="download-heading">
        <h2 id="download-heading">Download</h2>
        <.form
          for={%{}}
          as={:export}
          id="export"
          action={~p"/o/#{@organisation.short_name}/export"}
          method="post"
        >
          <.input
            id="export-on"
            name="export[on]"
            type="date"
            label="Day"
            hint="The export holds the data as it was at the end of this day."
            value={@today}
            max={@today}
            required
          />
          <footer>
            <button type="submit"><.icon name="arrow-down-tray" /> Download the export</button>
          </footer>
        </.form>
      </section>

      <p :if={!@can_export?} id="no-export">
        Your role cannot export the data. An administrator can allow it for your role on the
        page of the roles.
      </p>
    </Layouts.app>
    """
  end
end
