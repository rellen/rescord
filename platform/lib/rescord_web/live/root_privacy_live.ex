defmodule RescordWeb.RootPrivacyLive do
  @moduledoc """
  Privacy of the server, for a root user, at `/root/privacy` (ADR 0105):
  what the privacy notices say about the server, and the erasure of an
  account on request. The live session lets only a root user in.

  A person asks the operator to erase their account, by the contact of the
  notice of the server. The root user finds the account by its address, and
  the page shows whose it is: each organisation where the person is a member
  or was one, and their role there (ADR 0154). Only then is there a form to
  erase it. The root user says how the request came and how they checked who
  asked, chooses once for every organisation whether the comments of the
  person stay (issue 31, call 7), and types the address again.
  Each organisation where the person was a member gets a closed request
  that says so. A root user is never erased.
  """

  use RescordWeb, :live_view

  alias Rescord.{Accounts, Privacy}
  alias RescordWeb.PrivacyWords

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "Privacy of the server", problems: [])
     |> assign(found: nil, find_form: find_form(""), erase_form: erase_form())
     |> assign_settings()}
  end

  defp find_form(email), do: to_form(%{"email" => email}, as: :find)

  defp erase_form,
    do:
      to_form(%{"email" => "", "how_received" => "email", "identity" => "", "sure" => "false"},
        as: :account
      )

  defp assign_settings(socket) do
    server = Privacy.instance_settings()

    form =
      to_form(
        %{
          "operator_name" => server.operator_name || "",
          "operator_contact" => server.operator_contact || "",
          "hosting" => server.hosting || "",
          "mail_provider" => server.mail_provider || "",
          "backup_days" => to_string(server.backup_days),
          "terms_url" => server.terms_url || ""
        },
        as: :server
      )

    assign(socket, server: server, settings_form: form)
  end

  @impl true
  def handle_event("save", %{"server" => params}, socket) when is_map(params) do
    fields =
      params
      |> Map.take(~w(operator_name operator_contact hosting mail_provider backup_days terms_url))
      |> Map.new(fn {key, value} -> {key, if(value == "", do: nil, else: value)} end)

    case Privacy.save_instance_settings(fields, actor: socket.assigns.current_user) do
      {:ok, _settings} ->
        {:noreply,
         socket
         |> assign(problems: [])
         |> assign_settings()
         |> put_flash(:info, "The settings of privacy of the server are saved.")}

      {:error, error} ->
        {:noreply, assign(socket, problems: Accounts.error_messages(error))}
    end
  end

  def handle_event("find", %{"find" => %{"email" => email}}, socket) when is_binary(email) do
    socket = assign(socket, find_form: find_form(email), erase_form: erase_form())

    case Privacy.account(email, options(socket)) do
      {:ok, found} -> {:noreply, assign(socket, problems: [], found: found)}
      {:error, error} -> {:noreply, assign(socket, problems: refusal(error), found: nil)}
    end
  end

  def handle_event(
        "erase",
        %{"account" => %{"sure" => "true"} = params},
        %{assigns: %{found: %{user: %{email: email}}}} = socket
      ) do
    choices = %{
      keep_comments: params["comments"] == "keep",
      how_received: way(params["how_received"]),
      identity: params["identity"]
    }

    # The account is read again: it may have changed since the page found it.
    with true <- Privacy.same_address?(params["email"], email) || {:error, :other_address},
         {:ok, %{user: user}} <- Privacy.account(to_string(email), options(socket)),
         :ok <- Privacy.erase_account(user, choices, options(socket)) do
      {:noreply,
       socket
       |> assign(problems: [], found: nil, find_form: find_form(""), erase_form: erase_form())
       |> put_flash(:info, "The account of #{email} is erased.")}
    else
      {:error, error} -> {:noreply, assign(socket, problems: refusal(error))}
    end
  end

  def handle_event("erase", _params, %{assigns: %{found: %{}}} = socket),
    do: {:noreply, assign(socket, problems: ["Tick the box to say that you understand"])}

  # Ignore an event that this page does not know.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp options(socket), do: [actor: socket.assigns.current_user]

  defp refusal(:not_found), do: ["No account has that email address"]
  defp refusal(:root), do: ["A root user is never erased: revoke root first"]
  defp refusal(:closed), do: ["The account is erased already"]

  defp refusal(:other_address),
    do: ["The email address is not the one of this account. Nothing is erased"]

  defp refusal(error), do: Accounts.error_messages(error)

  defp way(text) do
    Enum.find_value([:email, :letter, :in_person], :email, &(to_string(&1) == text && &1))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} section={:root}>
      <.header icon={Icons.section(:privacy)}>
        <:crumb navigate={~p"/root"}>Root</:crumb>
        Privacy of the server
        <:subtitle>
          What the privacy notices say about this server, and the erasure of an account.
          The notice of the server is at <.link href={~p"/privacy"}>{url(~p"/privacy")}</.link>.
        </:subtitle>
      </.header>

      <.problems list={@problems} />

      <section id="server-settings" aria-labelledby="server-heading">
        <h2 id="server-heading">What the notices say about the server</h2>
        <.form
          for={@settings_form}
          id="server"
          phx-change={Drafts.event(:settings_form)}
          phx-submit="save"
        >
          <.input
            field={@settings_form[:operator_name]}
            type="text"
            label="Who runs this server"
            maxlength="200"
          />
          <.input
            field={@settings_form[:operator_contact]}
            type="text"
            label="Where a person writes to the operator about their account"
            maxlength="254"
          />
          <.input
            field={@settings_form[:hosting]}
            type="text"
            label="Where the servers and the files are: the country and the provider"
            maxlength="200"
          />
          <.input
            field={@settings_form[:mail_provider]}
            type="text"
            label="The provider that sends the email"
            maxlength="200"
          />
          <.input
            field={@settings_form[:backup_days]}
            type="number"
            label="The days that a backup keeps a dump (RESCORD_BACKUP_KEEP_DAYS)"
            min="1"
            max="3650"
            required
          />
          <.input
            field={@settings_form[:terms_url]}
            type="url"
            label="The address of the terms of use of this server"
            maxlength="2000"
            placeholder="https://"
            hint="Leave it empty when the server has no terms. Rescord writes no terms: the sign-in page and the footer of each page link the address that you give."
          />
          <footer><.button type="submit">Save the settings</.button></footer>
        </.form>
      </section>

      <section id="erase-account" aria-labelledby="erase-account-heading">
        <h2 id="erase-account-heading">Erase an account on request</h2>
        <p>
          The person becomes "Former member" and a number in each organisation where they were
          a member, and the account loses its email address, its sign-ins and its devices. The
          records that they wrote about the animals stay. The money records of each
          organisation keep their email for its money period. Take root away from a root user
          first. A member who is the last one able to change the members of an organisation
          stays until another person can.
        </p>
        <.form
          for={@find_form}
          id="find-account"
          phx-change={Drafts.event(:find_form)}
          phx-submit="find"
        >
          <.input
            field={@find_form[:email]}
            type="email"
            label="The email address of the account"
            autocomplete="off"
            required
          />
          <footer><.button type="submit">Find the account</.button></footer>
        </.form>
      </section>

      <section
        :if={@found}
        id="found-account"
        aria-labelledby="found-heading"
        tabindex="-1"
        phx-mounted={JS.focus()}
      >
        <h2 id="found-heading">The account of {@found.user.email}</h2>
        <p :if={@found.places == []}>
          This person is a member of no organisation, and was of none that still names them.
        </p>
        <.list :if={@found.places != []}>
          <:item :for={place <- @found.places} title={place.organisation.name}>
            {place.role}{if place.state == :former, do: ", until they left"}
          </:item>
        </.list>
        <.confirm
          id="erase-account-step"
          summary="Erase the account"
          label={"Erase the account of #{@found.user.email}"}
          final
        >
          <p>
            Rescord erases the account of {@found.user.email} now, in every organisation above.
          </p>
          <.form
            for={@erase_form}
            id="erase-account-form"
            phx-change={Drafts.event(:erase_form)}
            phx-submit="erase"
          >
            <.input
              field={@erase_form[:how_received]}
              type="select"
              label="How the request came"
              options={PrivacyWords.way_options()}
            />
            <.input
              field={@erase_form[:identity]}
              type="text"
              label="How you checked who asked"
              maxlength="300"
              required
            />
            <fieldset>
              <legend>Their comments, in every organisation</legend>
              <label>
                <input type="radio" name="account[comments]" value="delete" checked /> Delete them
              </label>
              <label>
                <input type="radio" name="account[comments]" value="keep" />
                Keep them, signed Former member and a number
              </label>
            </fieldset>
            <.input
              field={@erase_form[:sure]}
              type="checkbox"
              label="I understand that an erasure cannot be undone"
              required
            />
            <.input
              field={@erase_form[:email]}
              type="email"
              label="Type the email address of the account that you erase"
              autocomplete="off"
              required
            />
            <footer>
              <.button type="submit" variant="danger">
                Erase the account of {@found.user.email}
              </.button>
            </footer>
          </.form>
        </.confirm>
      </section>
    </Layouts.app>
    """
  end
end
