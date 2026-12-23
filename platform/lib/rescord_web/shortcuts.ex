defmodule RescordWeb.Shortcuts do
  @moduledoc """
  The keyboard shortcuts of Rescord (issue 40, ADR 0129): one list, which
  the dialog that `?` opens and the page of accessibility both show.

  The markup states each shortcut: a control has `data-shortcut` with its
  keys, and a shortcut of one key has `aria-keyshortcuts` too, so a screen
  reader says it. `assets/js/shortcuts.ts` reads the attributes of the page
  and binds nothing else, so a shortcut exists only where its control
  does. A sequence such as `g t` has no `aria-keyshortcuts`: ARIA reads a
  space there as a choice of two shortcuts, not as one key after another.

  The letter shortcuts work only while the focus is in no field, and a
  person turns them off on the page of their notifications (WCAG 2.1.4).
  Escape and Ctrl or Cmd with Enter stay: a field takes them too.
  """

  use Phoenix.Component

  @typedoc "A shortcut: its keys, one after the other, what it does, and where."
  @type shortcut :: %{keys: [String.t()], does: String.t(), where: String.t(), letter?: boolean}

  @shortcuts [
    %{keys: ["?"], does: "Shows this list", where: "Each page", letter?: true},
    %{
      keys: ["/"],
      does: "Goes to the search of the list",
      where: "A page with a list to search",
      letter?: true
    },
    %{
      keys: ["n"],
      does: "Opens the form of a new record and goes to its first field",
      where:
        "Tasks, residents, groups, measurements, journal, expenses, inventory, housing, routines, plans, shifts",
      letter?: true
    },
    %{
      keys: ["g", "h"],
      does: "Goes to the first page of the organisation",
      where: "Each page of an organisation",
      letter?: true
    },
    %{
      keys: ["g", "t"],
      does: "Goes to the tasks",
      where: "Each page of an organisation",
      letter?: true
    },
    %{
      keys: ["g", "r"],
      does: "Goes to the residents",
      where: "Each page of an organisation",
      letter?: true
    },
    %{
      keys: ["g", "g"],
      does: "Goes to the groups",
      where: "Each page of an organisation",
      letter?: true
    },
    %{
      keys: ["g", "i"],
      does: "Goes to the inventory",
      where: "Each page of an organisation",
      letter?: true
    },
    %{
      keys: ["g", "e"],
      does: "Goes to the expenses",
      where: "Each page of an organisation",
      letter?: true
    },
    %{
      keys: ["["],
      does: "Goes to the day before, or on the roster to the week before",
      where: "Tasks, roster",
      letter?: true
    },
    %{
      keys: ["]"],
      does: "Goes to the day after, or on the roster to the week after",
      where: "Tasks, roster",
      letter?: true
    },
    %{
      keys: ["Ctrl+Enter"],
      does: "Sends the form of the text area that has the focus (Cmd+Enter on a Mac)",
      where: "A form with a text area",
      letter?: false
    },
    %{
      keys: ["Escape"],
      does: "Closes the open form that has the focus, and goes back to its button",
      where: "A form that opens on the page",
      letter?: false
    }
  ]

  @doc """
  Each shortcut, in the order of the list.

      iex> RescordWeb.Shortcuts.all() |> hd() |> Map.fetch!(:keys)
      ["?"]
  """
  @spec all() :: [shortcut]
  def all, do: @shortcuts

  @doc """
  The list of the shortcuts, as a table: the keys, what each does, and
  where. The off switch turns off only those that say so.
  """
  attr :caption, :string, default: nil

  def list(assigns) do
    assigns = assign(assigns, shortcuts: @shortcuts)

    ~H"""
    <table>
      <caption :if={@caption}>{@caption}</caption>
      <thead>
        <tr>
          <th scope="col">Keys</th>
          <th scope="col">What it does</th>
          <th scope="col">Where</th>
        </tr>
      </thead>
      <tbody>
        <tr :for={shortcut <- @shortcuts}>
          <th scope="row">
            <.keys keys={shortcut.keys} />
          </th>
          <td>
            {shortcut.does}<small :if={not shortcut.letter?}> Always on.</small>
          </td>
          <td>{shortcut.where}</td>
        </tr>
      </tbody>
    </table>
    """
  end

  attr :keys, :list, required: true

  # Keys one after the other: "g then t".
  defp keys(assigns) do
    ~H"""
    <%= for {key, index} <- Enum.with_index(@keys) do %>
      <span :if={index > 0}> then </span><kbd>{key}</kbd>
    <% end %>
    """
  end

  @doc """
  The dialog of the shortcuts, which `?` and the button of the footer open.
  LiveView leaves it alone (`phx-update="ignore"`), so a patch does not
  close it.
  """
  def dialog(assigns) do
    ~H"""
    <dialog id="shortcuts" aria-labelledby="shortcuts-heading" phx-update="ignore">
      <h2 id="shortcuts-heading">Keyboard shortcuts</h2>
      <p>
        The letters work while the focus is in no field. Turn them off on the page of your
        notifications.
      </p>
      <.list />
      <p><button type="button" command="close" commandfor="shortcuts" autofocus>Close</button></p>
    </dialog>
    """
  end
end
