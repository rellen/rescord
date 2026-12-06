defmodule RescordWeb.RootFaultsLive do
  @moduledoc """
  The faults of the server, for a root user, at `/root/faults` (ADR 0125,
  issue 42): the reporters that are on, the DSN of the sender in the
  format of Sentry and its test, and the faults of the store, with resolve
  and mute. `/root/faults/:id` shows one fault, its frames, its last
  samples, and the event that the sender writes for it. The live session
  lets only a root user in, and the policies refuse each other person.

  No setting of the faults is in the environment (ADR 0068): this page is
  where they are set. The DSN goes from its form to the action and nowhere
  else: no assign holds it, and the page never sends one back.
  """

  use RescordWeb, :live_view
  use Cinder.UrlSync

  import RescordWeb.FaultComponents

  alias Rescord.Faults
  alias Rescord.Faults.Reporters

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "Faults", problems: [], dsn_problems: [], testing?: false, fault: nil)
     |> load()}
  end

  @impl true
  def handle_params(%{"id" => id}, _uri, socket) do
    case Ecto.UUID.cast(id) do
      {:ok, id} ->
        {:noreply, assign(socket, fault: Faults.fault(id, actor: socket.assigns.current_user))}

      :error ->
        {:noreply, assign(socket, fault: nil)}
    end
  end

  def handle_params(_params, _uri, socket), do: {:noreply, assign(socket, fault: nil)}

  defp load(socket) do
    actor = socket.assigns.current_user
    settings = Faults.settings(actor: actor)

    assign(socket,
      settings: settings,
      form: settings_form_of(settings),
      count: Faults.open_count(actor: actor)
    )
  end

  defp settings_form_of(settings) do
    to_form(
      %{
        "reporters" => Enum.map(settings.reporters, &to_string/1),
        "keep_days" => to_string(settings.keep_days),
        "alert" => to_string(settings.alert?)
      },
      as: :faults
    )
  end

  defp reload_fault(%{assigns: %{fault: %{id: id}}} = socket),
    do: assign(socket, fault: Faults.fault(id, actor: socket.assigns.current_user))

  defp reload_fault(socket), do: socket

  @impl true
  def handle_event("save", %{"faults" => params}, socket) when is_map(params) do
    attributes = %{
      reporters: chosen(params["reporters"]),
      keep_days: params["keep_days"],
      alert?: params["alert"] == "true"
    }

    case Faults.save_settings(attributes, actor: socket.assigns.current_user) do
      {:ok, _settings} ->
        {:noreply,
         socket
         |> assign(problems: [])
         |> put_flash(:info, "The settings of faults are saved.")
         |> load()}

      {:error, error} ->
        {:noreply,
         assign(socket, problems: Faults.problems(error), form: to_form(params, as: :faults))}
    end
  end

  def handle_event("save_dsn", %{"faults" => %{"sentry_dsn" => dsn}}, socket)
      when is_binary(dsn) do
    case Faults.save_dsn(dsn, actor: socket.assigns.current_user) do
      {:ok, _settings} ->
        {:noreply,
         socket |> assign(dsn_problems: []) |> put_flash(:info, "The DSN is saved.") |> load()}

      {:error, error} ->
        problems =
          Enum.map(Faults.problems(error), fn
            {nil, words} -> {:sentry_dsn, words}
            problem -> problem
          end)

        {:noreply, assign(socket, dsn_problems: problems)}
    end
  end

  def handle_event("forget_dsn", _params, socket) do
    case Faults.delete_dsn(actor: socket.assigns.current_user) do
      {:ok, _settings} -> {:noreply, socket |> put_flash(:info, "The DSN is deleted.") |> load()}
      {:error, _error} -> {:noreply, put_flash(socket, :error, "That did not work.")}
    end
  end

  def handle_event("test", _params, socket) do
    if socket.assigns.testing? do
      {:noreply, socket}
    else
      actor = socket.assigns.current_user

      {:noreply,
       socket
       |> assign(testing?: true)
       |> start_async(:test, fn -> Faults.send_test(actor: actor) end)}
    end
  end

  def handle_event(event, %{"id" => id}, socket) when event in ["resolve", "mute", "reopen"] do
    actor = socket.assigns.current_user

    with %{} = fault <- Faults.fault(id, actor: actor),
         {:ok, _fault} <- change(event, fault, actor) do
      {:noreply,
       socket
       |> put_flash(:info, fault_words(event))
       |> load()
       |> reload_fault()
       |> Cinder.refresh_table("faults", silent: true)}
    else
      _other -> {:noreply, put_flash(socket, :error, "That did not work.")}
    end
  end

  def handle_event("forget_all", _params, socket) do
    case Faults.forget_all(actor: socket.assigns.current_user) do
      :ok ->
        {:noreply,
         socket
         |> put_flash(:info, "Each fault is deleted.")
         |> load()
         |> Cinder.refresh_table("faults")
         |> push_patch(to: ~p"/root/faults")}

      {:error, _error} ->
        {:noreply, put_flash(socket, :error, "The faults were not deleted.")}
    end
  end

  # Ignore an event that this page does not know.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp fault_words("resolve"), do: "The fault is resolved."
  defp fault_words("mute"), do: "The fault is muted."
  defp fault_words("reopen"), do: "The fault is open again."

  defp change("resolve", fault, actor), do: Faults.resolve_fault(fault, actor: actor)
  defp change("mute", fault, actor), do: Faults.mute_fault(fault, actor: actor)
  defp change("reopen", fault, actor), do: Faults.reopen_fault(fault, actor: actor)

  @impl true
  def handle_async(:test, {:ok, {:ok, _settings}}, socket) do
    {:noreply, socket |> assign(testing?: false) |> load()}
  end

  def handle_async(:test, _failed, socket) do
    {:noreply,
     socket
     |> assign(testing?: false)
     |> put_flash(:error, "The test did not run. Save a DSN, and try again.")}
  end

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  # The keys of the reporters that the code knows, from the text of the
  # form. Never an atom made from what a browser sent.
  defp chosen(values) when is_list(values) do
    for reporter <- Reporters.all(), to_string(reporter.key()) in values, do: reporter.key()
  end

  defp chosen(_values), do: []

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} section={:root}>
      <.header icon={Icons.section(:faults)}>
        <:crumb navigate={~p"/root"}>Root</:crumb>
        <:crumb :if={@fault} navigate={~p"/root/faults"}>Faults</:crumb>
        {if @fault, do: "A fault", else: "Faults"}
        <:subtitle>
          The warnings, the errors and the crashes of the server, and where they go.
        </:subtitle>
      </.header>

      <.fault :if={@fault} fault={@fault} />

      <%= if !@fault do %>
        <.faults current_user={@current_user} url_state={@url_state} count={@count} />
        <.settings_form
          form={@form}
          settings={@settings}
          reporters={Reporters.all()}
          problems={@problems}
        />
        <.sender settings={@settings} problems={@dsn_problems} testing?={@testing?} />
      <% end %>
    </Layouts.app>
    """
  end
end
