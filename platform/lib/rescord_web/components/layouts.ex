defmodule RescordWeb.Layouts do
  @moduledoc """
  The layouts of the application.

  `root.html.heex` holds the HTML skeleton. `app/1` holds the landmarks
  that every page shares: a skip link, the site header with its nav, the
  main content, the site footer and the flash messages. `plain/1` holds
  the same landmarks for a page that knows no person, such as the page of
  an error. The markup is classless (ADR 0004).
  """
  use RescordWeb, :html

  # Embed all files in layouts/* within this module.
  embed_templates "layouts/*"

  # The version of Rescord, which the footer shows to a person who is
  # signed in.
  @version Mix.Project.config()[:version]

  @doc """
  The title of a document: the title of the page, or the words of an error
  page (ADR 0090). The root layout adds the name of the site after it.
  """
  def title(assigns) do
    assigns[:page_title] || error_title(assigns[:status] || status_of(assigns[:conn]))
  end

  defp status_of(%Plug.Conn{status: status}), do: status
  defp status_of(_other), do: nil

  defp error_title(status) when is_integer(status) and status >= 400,
    do: RescordWeb.ErrorHTML.words(status).title

  defp error_title(_status), do: nil

  @doc """
  Renders the app layout around the content of a page.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :current_user, :map, default: nil, doc: "the user who is signed in, if any"
  attr :organisation, :map, default: nil, doc: "the organisation of the page, if it has one"

  attr :inbox, :integer,
    default: nil,
    doc: "the number of new notifications of the person, from `RescordWeb.Inbox`"

  attr :ruby, :boolean,
    default: false,
    doc: "the person can ask Ruby, from `RescordWeb.RubyLink`: the site bar links to it"

  attr :section, :atom,
    default: nil,
    values:
      [nil, :home, :tasks, :residents, :groups, :housing, :inventory, :expenses, :tools, :reports] ++
        [:lists, :members, :settings, :ruby, :notifications, :root],
    doc: "the part of the site that the page is in, which the site nav marks"

  attr :rest, :global, doc: "the attributes of `<main>`, such as the `data-` attribute of a page"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <a href="#main">{gettext("Skip to content")}</a>

    <header>
      <nav aria-label={gettext("Site")}>
        <%!-- The mark leads home: to the first page of the organisation of
        the page, or of the server for a page with none (ADR 0151). --%>
        <.link :if={@organisation} navigate={~p"/o/#{@organisation.short_name}"}>
          <.icon name="mark" /> <span>Rescord</span>
        </.link>
        <a :if={!@organisation} href={~p"/"}><.icon name="mark" /> <span>Rescord</span></a>
        <.link
          :if={@ruby && @organisation}
          navigate={~p"/o/#{@organisation.short_name}/ruby"}
          aria-current={current(@section, :ruby)}
        >
          <.icon name={Icons.section(:ruby)} /> Ruby
        </.link>
        <a :if={!@current_user} href={~p"/sign-in"}><.icon name="door-in" /> {gettext("Sign in")}</a>
        <.inbox_link
          :if={@current_user && @organisation}
          organisation={@organisation}
          count={@inbox || 0}
          current={@section == :notifications}
        />
        <button :if={@current_user} type="button" popovertarget="site-menu">
          <.icon name="bars" /> {gettext("Menu")}
        </button>
        <div :if={@current_user} id="site-menu" popover>
          <.link
            :if={@organisation}
            navigate={~p"/o/#{@organisation.short_name}"}
            data-shortcut="g h"
            aria-current={current(@section, :home)}
          >
            <.icon name={Icons.section(:home)} /> {@organisation.name}
          </.link>
          <.parts
            :if={@organisation}
            organisation={@organisation}
            section={@section}
            root?={@current_user.root?}
          />
          <ul>
            <li :if={@current_user.root?}>
              <.link navigate={~p"/root"} aria-current={current(@section, :root)}>
                <.icon name={Icons.section(:root)} /> {gettext("Root")}
              </.link>
            </li>
            <li>
              <span><.icon name="user-circle" /> {@current_user.email}</span>
            </li>
            <li>
              <.link href={~p"/sign-out"} method="delete">
                <.icon name="door-out" /> {gettext("Sign out")}
              </.link>
            </li>
          </ul>
        </div>
      </nav>
    </header>

    <main id="main" tabindex="-1" data-shortcuts={shortcuts(@current_user)} {@rest}>
      {render_slot(@inner_block)}
    </main>

    <.site_footer
      version={@current_user && version()}
      terms={Rescord.Privacy.terms_url()}
      shortcuts
    />

    <RescordWeb.Shortcuts.dialog />

    <.flash_group flash={@flash} />
    """
  end

  # The parts of an organisation in the site menu (ADR 0148). The parts of
  # each day are links of the bar of a wide screen. Those of the organisation
  # are under its button "More", a popover. A phone shows each group under
  # its name, and no button.
  attr :organisation, :map, required: true
  attr :section, :atom, required: true
  attr :root?, :boolean, required: true

  defp parts(assigns) do
    assigns = assign(assigns, :base, ~p"/o/#{assigns.organisation.short_name}")

    ~H"""
    <ul>
      <li>
        <.part navigate={"#{@base}/tasks"} section={:tasks} at={@section} data-shortcut="g t">
          {gettext("Tasks")}
        </.part>
      </li>
      <li>
        <span id="menu-animals">{gettext("Animals")}</span>
        <ul aria-labelledby="menu-animals">
          <li>
            <.part
              navigate={"#{@base}/residents"}
              section={:residents}
              at={@section}
              data-shortcut="g r"
            >
              {gettext("Residents")}
            </.part>
          </li>
          <li>
            <.part navigate={"#{@base}/groups"} section={:groups} at={@section} data-shortcut="g g">
              {gettext("Groups")}
            </.part>
          </li>
          <li>
            <.part navigate={"#{@base}/housing"} section={:housing} at={@section}>
              {gettext("Housing")}
            </.part>
          </li>
        </ul>
      </li>
      <li>
        <span id="menu-supplies">{gettext("Supplies")}</span>
        <ul aria-labelledby="menu-supplies">
          <li>
            <.part
              navigate={"#{@base}/inventory"}
              section={:inventory}
              at={@section}
              data-shortcut="g i"
            >
              {gettext("Inventory")}
            </.part>
          </li>
          <li>
            <.part
              navigate={"#{@base}/expenses"}
              section={:expenses}
              at={@section}
              data-shortcut="g e"
            >
              {gettext("Expenses")}
            </.part>
          </li>
        </ul>
      </li>
      <li>
        <span id="menu-organisation">{gettext("Organisation")}</span>
        <button type="button" popovertarget="site-more">
          <.icon name="bars" /> {gettext("More")} <.icon name="chevron-down" />
        </button>
        <ul id="site-more" popover aria-labelledby="menu-organisation">
          <li>
            <.part navigate={"#{@base}/tools"} section={:tools} at={@section}>
              {gettext("Tools")}
            </.part>
          </li>
          <li>
            <.part navigate={"#{@base}/reports"} section={:reports} at={@section}>
              {gettext("Reports")}
            </.part>
          </li>
          <li>
            <.part navigate={"#{@base}/lists"} section={:lists} at={@section}>
              {gettext("Lists")}
            </.part>
          </li>
          <li>
            <.part navigate={"#{@base}/members"} section={:members} at={@section}>
              {gettext("Members")}
            </.part>
          </li>
          <li>
            <.part navigate={"#{@base}/settings"} section={:settings} at={@section}>
              {gettext("Settings")}
            </.part>
          </li>
          <%!-- The way to another organisation for a member of several. A
          root user has the link Root for that. --%>
          <li :if={!@root?}>
            <.link href={~p"/"}>
              <.icon name={Icons.section(:home)} /> {gettext("Your organisations")}
            </.link>
          </li>
        </ul>
      </li>
    </ul>
    """
  end

  # A link to a part, with the shape of the part and the mark of the part
  # that the page is in.
  attr :navigate, :string, required: true
  attr :section, :atom, required: true
  attr :at, :atom, required: true, doc: "the part that the page is in"
  attr :rest, :global, doc: "the `data-shortcut` of the link (issue 40)"
  slot :inner_block, required: true

  defp part(assigns) do
    ~H"""
    <.link navigate={@navigate} aria-current={current(@at, @section)} {@rest}>
      <.icon name={Icons.section(@section)} /> {render_slot(@inner_block)}
    </.link>
    """
  end

  # The letter shortcuts are on for a visitor and by default, and off for a
  # person who turned them off (issue 40).
  defp shortcuts(%{keyboard_shortcuts?: false}), do: "off"
  defp shortcuts(_user), do: "on"

  @doc """
  Renders the landmarks around a page that knows no person: the skip link,
  the site header with the name of the site alone, the main content and
  the site footer. The page of an error uses it, because an error can come
  before Rescord knows who asks, and must not depend on what failed.

  ## Examples

      <Layouts.plain>
        <h1>Rescord has no page at this address</h1>
      </Layouts.plain>

  """
  slot :inner_block, required: true

  def plain(assigns) do
    ~H"""
    <a href="#main">{gettext("Skip to content")}</a>

    <header>
      <nav aria-label={gettext("Site")}>
        <a href={~p"/"}><.icon name="mark" /> Rescord</a>
      </nav>
    </header>

    <main id="main" tabindex="-1">
      {render_slot(@inner_block)}
    </main>

    <.site_footer />
    """
  end

  @doc """
  Renders the site footer: the landmark `contentinfo` of each page, with
  the links to what Rescord is and how it is built (ADR 0090), to the
  privacy notice of the server, and to its terms of use when it has terms
  (issue 52). A page of an error passes no terms: it reads nothing.

  A person who is signed in also sees the version. A visitor does not: the
  version of a server is of use to a person who looks for a known fault.
  """
  attr :version, :string,
    default: nil,
    doc: "the version of Rescord, for a person who is signed in"

  attr :shortcuts, :boolean,
    default: false,
    doc: "the page has the dialog of the keyboard shortcuts (issue 40): a button opens it"

  attr :terms, :string, default: nil, doc: "the address of the terms of use of the server, if any"

  def site_footer(assigns) do
    ~H"""
    <footer>
      <nav aria-label={gettext("About Rescord")}>
        <ul>
          <li><a href={~p"/colophon"}>{gettext("Colophon")}</a></li>
          <li><a href={~p"/accessibility"}>{gettext("Accessibility")}</a></li>
          <li :if={@shortcuts}>
            <button
              type="button"
              command="show-modal"
              commandfor="shortcuts"
              data-shortcut="?"
              aria-keyshortcuts="?"
              aria-haspopup="dialog"
            >
              {gettext("Keyboard shortcuts")}
            </button>
          </li>
          <li><a href={~p"/privacy"}>{gettext("Privacy")}</a></li>
          <li :if={@terms}><a href={@terms}>{gettext("Terms")}</a></li>
          <li><a href="https://github.com/rellen/rescord">{gettext("Source code")}</a></li>
        </ul>
      </nav>
      <p :if={@version}>Rescord {@version}</p>
    </footer>
    """
  end

  @doc """
  The link of the site bar to the notifications of the person (issue 29),
  with the number of new ones. It is in the bar on each screen, so a phone
  shows it without the menu; there the words are for a screen reader only.
  The number is a shape and a number, never a colour alone.
  """
  attr :organisation, :map, required: true
  attr :count, :integer, required: true
  attr :current, :boolean, default: false

  def inbox_link(assigns) do
    ~H"""
    <.link
      navigate={~p"/o/#{@organisation.short_name}/notifications"}
      aria-current={@current && "true"}
    >
      <.icon name="bell" /><span>{gettext("Notifications")}</span>
      <data :if={@count > 0} value={@count}>{@count}<span>{gettext("new")}</span></data>
    </.link>
    """
  end

  @doc "The version of Rescord that runs."
  def version, do: @version

  # The link of the part that the page is in says so (ADR 0061). The page
  # can be a page below that link, so the value is `true` and not `page`.
  defp current(section, section), do: "true"
  defp current(_section, _link), do: nil

  @doc """
  Shows the flash group with standard titles and content.

  The two messages about the connection are hidden until LiveView marks a
  client or a server error, and are hidden again when it connects.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("No connection.")}
        phx-disconnected={
          JS.show(to: ".phx-client-error #client-error", display: "flex")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext(
          "Rescord is trying again. What you typed stays on this page: send it when this note goes."
        )}
        <.icon name="arrow-path" spin />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("This page stopped.")}
        phx-disconnected={
          JS.show(to: ".phx-server-error #server-error", display: "flex")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Rescord is starting it again. What you typed stays on this page.")}
        <.icon name="arrow-path" spin />
      </.flash>
    </div>
    """
  end
end
