defmodule RescordWeb.SavedViewComponents do
  @moduledoc """
  The saved view of a list on its page (issue 49, ADR 0137): the part
  **My view**, and the line that says the list shows it.
  `RescordWeb.SavedViews` holds the view and takes the events.
  """

  use RescordWeb, :html

  alias RescordWeb.SavedViews

  @doc """
  **My view**: a `<details>` above the list, with what the view does, the
  button that saves the filters of the address as the view, and, with a
  view, what it holds and the step that removes it. Cinder draws the
  filters inside its own markup, so the part sits above the collection.

  `fields` names the filters of the list in words, for
  `RescordWeb.SavedViews.words/2`.
  """
  attr :view, :any, required: true, doc: "the saved view of the member, or nil"
  attr :fields, :list, required: true

  def saved_view(assigns) do
    assigns = assign(assigns, :words, view_words(assigns.view, assigns.fields))

    ~H"""
    <details id="saved-view" data-saved-view>
      <summary><.icon name="funnel" /> My view</summary>
      <p id="saved-view-help" data-hint>
        This list opens with your view when you come from the menu, or from a link with no filter. Each member has their own.
      </p>
      <p :if={@view}>{@words}</p>
      <.button type="button" phx-click="save_view" aria-describedby="saved-view-help">
        Save this view
      </.button>
      <.confirm :if={@view} id="forget-view" summary="Remove my view">
        <p>The list opens with all its rows again. The filters on the page stay.</p>
        <.button type="button" variant="danger" phx-click="forget_view">Remove my view</.button>
      </.confirm>
    </details>
    """
  end

  defp view_words(nil, _fields), do: nil

  defp view_words(view, fields) do
    case SavedViews.words(view.params, fields) do
      [] -> "Your view is the whole list."
      words -> Enum.join(words, " ")
    end
  end

  @doc """
  The line above the list while it shows the member's view, with the link
  to the whole list (`view=all`).
  """
  attr :applied?, :boolean, required: true
  attr :whole_list, :string, default: nil

  def your_view(assigns) do
    ~H"""
    <p :if={@applied? and @whole_list} id="your-view" data-your-view>
      This is your view. <.link patch={@whole_list}>Show the whole list</.link>
    </p>
    """
  end
end
