defmodule RescordWeb.Choice do
  @moduledoc """
  The rows that a person chose in a collection of Cinder, and the bar that
  acts on them (ADR 0137).

  Cinder draws a checkbox for each row (`selectable`) and keeps the choice
  in its own LiveComponent. It tells the page of each change with
  `on_selection_change`, and of each read with `on_query_change`. The page
  holds the ids in the assign `chosen`, draws `<.chosen_bar>` from it, and
  runs each action itself. Cinder's own bar of bulk actions is not drawn:
  a collection with a choice has no `:bulk_action` slot.

  The rules of a choice (issue 49, part 5):

    * a choice holds only rows on the screen: a new address, which a
      change of a filter, the search, the sort or the page makes, clears it
      (`changed/4`). The choice is not in the address;
    * a row that leaves the collection when it reads again, or that can
      no longer be chosen, leaves the choice (`read/4`), and the count
      follows;
    * an action that worked clears it (`clear/2`).

  Cinder 0.18.1 has no function that changes its choice from the page.
  `clear/2` and `read/4` give its LiveComponent the assign `selected_ids`
  with `send_update/2`, the name under which Cinder keeps the choice and
  sends it to the page. The page tests of the tasks and the residents fail
  when a new version of Cinder keeps the choice under another name.
  """

  import Phoenix.Component, only: [assign: 3]

  @doc "The page starts with no row chosen."
  @spec start(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def start(socket), do: assign(socket, :chosen, MapSet.new())

  @doc "The choice, as Cinder sent it with `on_selection_change`."
  @spec heard(Phoenix.LiveView.Socket.t(), map) :: Phoenix.LiveView.Socket.t()
  def heard(socket, %{selected_ids: %MapSet{} = ids}), do: assign(socket, :chosen, ids)
  def heard(socket, _payload), do: socket

  @doc "How many rows are chosen."
  @spec count(MapSet.t()) :: non_neg_integer
  def count(%MapSet{} = chosen), do: MapSet.size(chosen)

  @doc "Clears the choice of the collection `id`, in Cinder and in the page."
  @spec clear(Phoenix.LiveView.Socket.t(), String.t()) :: Phoenix.LiveView.Socket.t()
  def clear(socket, id), do: keep(socket, id, MapSet.new())

  @doc """
  Clears the choice when the address changed: `before` and `now` are the
  parameters of the address. The first address of a page has no `before`.
  """
  @spec changed(Phoenix.LiveView.Socket.t(), String.t(), map | nil, map) ::
          Phoenix.LiveView.Socket.t()
  def changed(socket, _id, nil, _now), do: socket
  def changed(socket, _id, same, same), do: socket
  def changed(socket, id, _before, _now), do: clear(socket, id)

  @doc """
  After Cinder read the collection `id` with `query` (`on_query_change`):
  keeps in the choice only the rows that `still` gives back. `still` is a
  function of a domain, `(query, opts) -> {:ok, ids}`, called with the
  query of the collection narrowed to the chosen ids, as a bulk action of
  Cinder is, and as the person of the page.
  """
  @spec read(Phoenix.LiveView.Socket.t(), String.t(), term, function) ::
          Phoenix.LiveView.Socket.t()
  def read(socket, id, query, still) when is_function(still, 2) do
    chosen = socket.assigns.chosen

    if MapSet.size(chosen) == 0 do
      socket
    else
      case run(socket, still, query) do
        {:ok, ids} when is_list(ids) ->
          kept = MapSet.intersection(chosen, MapSet.new(ids, &to_string/1))
          if MapSet.equal?(kept, chosen), do: socket, else: keep(socket, id, kept)

        _refused ->
          socket
      end
    end
  end

  @doc """
  Runs `action`, `(query, opts) -> result`, on the chosen rows of `query`,
  as the person of the page: the query is narrowed to the chosen ids, so an
  id that is not in it does nothing.
  """
  @spec run(Phoenix.LiveView.Socket.t(), function, term) :: {:ok, term} | {:error, term}
  def run(socket, action, query) when is_function(action, 2) do
    Cinder.BulkActionExecutor.execute(action,
      resource: query,
      ids: MapSet.to_list(socket.assigns.chosen),
      actor: socket.assigns.current_user,
      tenant: socket.assigns.organisation
    )
  end

  defp keep(socket, id, %MapSet{} = ids) do
    if not MapSet.equal?(socket.assigns.chosen, ids) do
      Phoenix.LiveView.send_update(Cinder.LiveComponent, id: id, selected_ids: ids)
    end

    assign(socket, :chosen, ids)
  end
end
