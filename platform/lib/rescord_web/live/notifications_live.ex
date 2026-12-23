defmodule RescordWeb.NotificationsLive do
  @moduledoc """
  The notifications of the person, at `/o/<short name>/notifications`
  (issue 29, ADR 0106).

  The page lists the newest notifications of the person in this
  organisation, each with a link to its record and the words of its
  comment, and marks them all as read on a press. Opening the record marks
  its notifications as read too (`RescordWeb.Widgets.Comments`).

  It also holds how the notifications leave the app, where the server has
  the channel:

    * "This device": the hook `Push` (`assets/js/push.ts`) asks the browser
      for a subscription of Web Push and sends it here. A browser that
      cannot, and an iPhone that has not put Rescord on its Home Screen,
      get words instead of the button.
    * "Your devices": each device of the person, with a button to take it
      off.
    * "ntfy": a topic of the person's own, with its address, a new address,
      and a stop.
    * "What goes where": the channels of each kind of notification.
    * "The morning list": its hour and its channels, or none (ADR 0143).
    * "Keyboard shortcuts": the letter shortcuts of the person on or off
      (issue 40, WCAG 2.1.4).

  A device and a topic are of the person, not of the organisation: they
  get the notifications of each organisation of the person. The page acts
  only on a device that it read as the person.
  """

  use RescordWeb, :live_view

  import RescordWeb.DeviceComponents
  import RescordWeb.NotificationComponents

  alias Rescord.{Comments, Notifications, Transfers}
  alias RescordWeb.{CommentWords, DeviceEvents, Markdown, ResidentWords}

  @device_events DeviceEvents.events()

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "Notifications", problems: [], offer: Notifications.offer())
     |> LiveChanges.listen([Notifications], &read/1)
     |> read()}
  end

  defp options(socket),
    do: [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]

  defp read(socket) do
    opts = options(socket)
    {:ok, notifications} = Notifications.notifications_with_records(opts)

    assign(socket,
      notifications: Enum.map(notifications, &row(&1, socket)),
      people: Comments.people(for(%{comment: %{} = comment} <- notifications, do: comment), opts),
      inbox: Notifications.unread_count(opts),
      devices: Notifications.devices(opts),
      ntfy: Notifications.ntfy_topic(opts),
      ntfy_address: Notifications.ntfy_address(opts),
      preferences: Notifications.preferences(opts),
      morning: Notifications.morning_list(opts)
    )
  end

  # The morning list (ADR 0143): a link to the first page.
  defp row(%{kind: :digest} = notification, socket) do
    %{
      notification: notification,
      comment: nil,
      task: nil,
      kind: :digest,
      name: "Your morning list",
      href: ~p"/o/#{socket.assigns.organisation.short_name}"
    }
  end

  # The reminder of a task (ADR 0142): its title, and a link to its page.
  defp row(%{kind: :due, task: task} = notification, socket) do
    short = socket.assigns.organisation.short_name

    %{
      notification: notification,
      comment: nil,
      task: task,
      kind: :task,
      name: task.title,
      href: ~p"/o/#{short}/tasks/#{task.id}"
    }
  end

  # A shift that changed (ADR 0139): its name, and a link to the roster. A
  # shift that was removed has no name to read.
  defp row(%{kind: :roster, shift: shift} = notification, socket) do
    %{
      notification: notification,
      comment: nil,
      task: nil,
      kind: :roster,
      name: if(match?(%{name: _}, shift), do: shift.name, else: "A shift that was removed"),
      href: ~p"/o/#{socket.assigns.organisation.short_name}/roster"
    }
  end

  # A notification with what the page shows of its record.
  defp row(notification, socket) do
    comment = notification.comment
    {kind, id} = Comments.Subject.of(comment)
    short = socket.assigns.organisation.short_name

    {name, path} =
      case kind do
        :resident ->
          {comment.resident && comment.resident.name, ~p"/o/#{short}/residents/#{id}"}

        :task ->
          {comment.task && comment.task.title, ~p"/o/#{short}/tasks/#{id}"}

        :expense ->
          {comment.expense && comment.expense.description, ~p"/o/#{short}/expenses/#{id}"}

        :transfer ->
          {transfer_name(socket, id), ~p"/o/#{short}/transfers/#{id}"}

        :journal_entry ->
          entry_row(comment.journal_entry, short, id)
      end

    %{
      notification: notification,
      comment: comment,
      task: nil,
      kind: kind,
      name: name || CommentWords.record(kind),
      href: path <> "#comment-#{comment.id}"
    }
  end

  # An entry names its resident; the page of the journal shows the one entry.
  defp entry_row(%{resident_id: resident_id} = entry, short, id) do
    name = entry.resident && "An entry about #{entry.resident.name}"
    {name, ~p"/o/#{short}/residents/#{resident_id}/journal?entry=#{id}"}
  end

  defp entry_row(_none, short, _id), do: {nil, ~p"/o/#{short}/notifications"}

  defp transfer_name(socket, id) do
    case Transfers.transfer_of(socket.assigns.organisation, id,
           actor: socket.assigns.current_user
         ) do
      {:ok, %{resident_name: name}} when is_binary(name) -> "Transfer of #{name}"
      _other -> nil
    end
  end

  ## Events

  @impl true
  def handle_event("mark-all-read", _params, socket) do
    :ok = Notifications.mark_all_read(options(socket))
    {:noreply, socket |> put_flash(:info, "Each notification is marked read.") |> read()}
  end

  # The devices and the topic of ntfy (`RescordWeb.DeviceComponents`).
  def handle_event(event, params, socket) when event in @device_events,
    do: DeviceEvents.handle(event, params, socket, &read/1)

  def handle_event("save-preferences", %{"preferences" => %{} = chosen}, socket) do
    offered = offered(socket.assigns.offer)

    results =
      for kind <- Rescord.Notifications.Notification.channel_kinds() do
        picked = List.wrap(chosen[Atom.to_string(kind)])
        # A channel that the server does not offer keeps what it was.
        kept = Enum.reject(socket.assigns.preferences[kind], &(&1 in offered))
        channels = Enum.filter(offered, &(Atom.to_string(&1) in picked)) ++ kept
        Notifications.set_preference(kind, channels, options(socket))
      end

    case Enum.find(results, &match?({:error, _}, &1)) do
      nil ->
        {:noreply,
         socket
         |> assign(problems: [])
         |> put_flash(:info, "The preferences are saved.")
         |> read()}

      {:error, error} ->
        problems = for {_field, words} <- Notifications.problems(error), do: words
        {:noreply, assign(socket, problems: problems)}
    end
  end

  # The morning list of the person (ADR 0143). The hour is one of the list
  # of the form, and a channel one that the server offers: no atom is made
  # from what the browser sent.
  def handle_event("save-morning", %{"morning" => %{} = fields}, socket) do
    offered = offered(socket.assigns.offer)
    picked = List.wrap(fields["channels"])
    channels = Enum.filter(offered, &(Atom.to_string(&1) in picked))

    with hour when is_integer(hour) <- hour(fields["hour"]),
         {:ok, _morning} <- Notifications.set_morning_list(hour, channels, options(socket)) do
      {:noreply,
       socket
       |> assign(problems: [])
       |> put_flash(:info, "The morning list is saved.")
       |> read()}
    else
      {:error, error} ->
        {:noreply, assign(socket, problems: Rescord.Accounts.error_messages(error))}

      _no_hour ->
        {:noreply, assign(socket, problems: ["Choose the hour of the morning list"])}
    end
  end

  def handle_event("stop-morning", _params, socket) do
    case socket.assigns.morning do
      nil ->
        {:noreply, socket}

      morning ->
        case Notifications.stop_morning_list(morning, options(socket)) do
          :ok ->
            {:noreply,
             socket
             |> assign(problems: [])
             |> put_flash(:info, "The morning list is stopped.")
             |> read()}

          {:error, error} ->
            {:noreply, assign(socket, problems: Rescord.Accounts.error_messages(error))}
        end
    end
  end

  # The letter shortcuts of the keyboard of the person (issue 40). The page
  # changes only the user who is signed in.
  def handle_event("shortcuts", %{"shortcuts" => %{"on" => on}}, socket)
      when on in ["true", "false"] do
    user = socket.assigns.current_user

    case Rescord.Accounts.set_keyboard_shortcuts(user, on == "true", actor: user) do
      {:ok, changed} ->
        on? = changed.keyboard_shortcuts?

        {:noreply,
         socket
         |> assign(current_user: %{user | keyboard_shortcuts?: on?}, problems: [])
         |> put_flash(
           :info,
           if(on?, do: "The keyboard shortcuts are on.", else: "The keyboard shortcuts are off.")
         )}

      {:error, error} ->
        {:noreply, assign(socket, problems: Rescord.Accounts.error_messages(error))}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp hour(text) when is_binary(text) do
    Enum.find(0..23, &(Integer.to_string(&1) == text))
  end

  defp hour(_other), do: nil

  defp offered(offer) do
    for {key, on} <- [web_push: offer.web_push, ntfy: offer.ntfy], on, do: key
  end

  defp since(organisation, instant),
    do: ResidentWords.date(Rescord.Accounts.local_date(organisation, instant))

  ## The page

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :channels, offered(assigns.offer))

    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      organisation={@organisation}
      inbox={@inbox}
      ruby={@ruby?}
      section={:notifications}
    >
      <.header icon={Icons.section(:notifications)}>
        Notifications
        <:subtitle>
          {if @inbox == 0, do: "Nothing new", else: "#{RescordWeb.Locale.number(@inbox)} new"}, for {@organisation.name}
        </:subtitle>
        <:actions :if={@inbox > 0}>
          <button type="button" data-variant="secondary" phx-click="mark-all-read">
            Mark all as read
          </button>
        </:actions>
      </.header>

      <.problems list={@problems} />

      <section aria-labelledby="list-heading">
        <h2 id="list-heading">The newest</h2>
        <p :if={@notifications == []}>
          You have no notification yet. One comes here when a member tells you about a comment, when somebody comments on a record where you pressed Get notifications for this, when a task of yours with a reminder is near its time, and when a shift that you signed up for changes.
        </p>
        <ul :if={@notifications != []}>
          <li
            :for={row <- @notifications}
            id={"notification-#{row.notification.id}"}
            data-new={is_nil(row.notification.read_at)}
          >
            <p>
              <.link navigate={row.href}>{row.name}</.link>
              <.state :if={is_nil(row.notification.read_at)} kind="info">New</.state>
            </p>
            <small :if={row.kind == :roster}>
              A shift that you signed up for changed, on {since(
                @organisation,
                row.notification.inserted_at
              )}. The roster has it as it is now.
            </small>
            <small :if={row.kind == :digest}>
              What needs you on the first page, on {since(@organisation, row.notification.inserted_at)}.
            </small>
            <small :if={row.task}>
              Your task is due on {CommentWords.instant(@organisation, row.task.due_at)}.
            </small>
            <blockquote :if={row.comment}><Markdown.markdown text={row.comment.body} /></blockquote>
            <small :if={row.comment}>
              {CommentWords.notification(
                row.notification.kind,
                CommentWords.person(@people, row.comment.author_id),
                row.kind
              )} ·
              <time datetime={DateTime.to_iso8601(row.comment.inserted_at)}>
                {CommentWords.instant(@organisation, row.comment.inserted_at)}
              </time>
            </small>
          </li>
        </ul>
        <p>
          <small>Rescord deletes a notification 30 days after you read it, or 90 days after it came.</small>
        </p>
      </section>

      <.this_device :if={@offer.web_push} key={@offer.web_push} />

      <.device_list
        :if={@offer.web_push || @devices != []}
        devices={@devices}
        day={&since(@organisation, &1)}
        time={&CommentWords.instant(@organisation, &1)}
      >
        A device gets the notifications of each organisation that you are a member of.
      </.device_list>

      <.ntfy_topic :if={@offer.ntfy} topic={@ntfy} address={@ntfy_address} />

      <section :if={@channels != []} aria-labelledby="where-heading">
        <h2 id="where-heading">What goes where</h2>
        <form id="preferences-form" phx-submit="save-preferences">
          <fieldset
            :for={kind <- Rescord.Notifications.Notification.channel_kinds()}
            id={"preferences-#{kind}"}
          >
            <legend>{CommentWords.kind(kind)}</legend>
            <input type="hidden" name={"preferences[#{kind}][]"} value="" />
            <label :for={channel <- @channels}>
              <input
                type="checkbox"
                name={"preferences[#{kind}][]"}
                value={channel}
                checked={channel in @preferences[kind]}
              />
              {CommentWords.channel(channel)}
            </label>
          </fieldset>
          <p><small>Each notification is on this page in any case.</small></p>
          <footer><button type="submit">Save the preferences</button></footer>
        </form>
      </section>

      <.morning_list morning={@morning} channels={@channels} organisation={@organisation} />

      <section aria-labelledby="shortcuts-setting-heading">
        <h2 id="shortcuts-setting-heading">Keyboard shortcuts</h2>
        <form id="shortcuts-form" phx-change="shortcuts">
          <input type="hidden" name="shortcuts[on]" value="false" />
          <label>
            <input
              type="checkbox"
              name="shortcuts[on]"
              value="true"
              checked={@current_user.keyboard_shortcuts?}
              aria-describedby="shortcuts-setting-hint"
            /> Letter shortcuts, such as n for a new record
          </label>
          <p id="shortcuts-setting-hint">
            <small>
              The same on each device where you sign in. A screen reader or a voice control can use the
              same letters: turn them off then. Escape and Ctrl+Enter stay. Press ? for the list,
              or read it on the <a href={~p"/accessibility#keyboard-shortcuts"}>accessibility page</a>.
            </small>
          </p>
        </form>
      </section>
    </Layouts.app>
    """
  end
end
