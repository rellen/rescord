defmodule RescordWeb.SavedViews do
  @moduledoc """
  The saved view of a list (issue 49, ADR 0137): the filters, the search,
  the sort and the size of a page with which the residents or the tasks
  open for a member, kept as a `Rescord.Accounts.SavedView`.

  A hook of a page, declared before `use Cinder.UrlSync`, so its
  `handle_params` runs before Cinder's:

      on_mount {RescordWeb.SavedViews, :residents}
      use Cinder.UrlSync

  It never fights the address (ADR 0084):

    * **Only on arrival.** On the first `handle_params` of a mount, when
      the address holds no name of the collection and no `view`, it
      patches to the member's view (`replace: true`). LiveView runs
      `handle_params` again with the view before the first render, and a
      render without a socket becomes a redirect, so the list is read
      once.
    * **The address wins.** An address with a name of the collection is
      never changed, nor is a change on the page.
    * **Back stays right.** When a change on the page leaves no name of
      the collection (Clear), it adds `view=all`, so Back and a reload
      show the whole list as the member left it. The patch joins Cinder's
      own, so it keeps Cinder's entry of the history.

  `day` and any other parameter of the page stay as they are, and are
  never saved. The hook also takes the events `save_view` and
  `forget_view` of `RescordWeb.SavedViewComponents.saved_view/1`, and
  assigns:

    * `saved_view` - the view of the member, or nil;
    * `view_params` - the parameters of the address that a view keeps;
    * `view_applied?` - whether the list shows the view now;
    * `whole_list` - the address of the whole list, with `view=all`.
  """

  import Phoenix.Component, only: [assign: 2]

  alias Phoenix.LiveView
  alias Rescord.Accounts
  alias Rescord.Accounts.SavedView

  @doc false
  def on_mount(list, _params, _session, socket) when list in [:residents, :tasks] do
    {:cont,
     socket
     |> assign(
       view_list: list,
       saved_view: read(list, socket),
       view_params: %{},
       view_seen?: false,
       view_applied?: false,
       whole_list: nil
     )
     |> LiveView.attach_hook(:saved_view_params, :handle_params, &handle_params/3)
     |> LiveView.attach_hook(:saved_view_events, :handle_event, &handle_event/3)}
  end

  defp read(list, socket) do
    case Accounts.saved_view(list, options(socket)) do
      {:ok, view} -> view
      {:error, _error} -> nil
    end
  end

  defp options(socket),
    do: [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]

  defp handle_params(_params, uri, socket) do
    list = socket.assigns.view_list
    %URI{path: path, query: query} = URI.parse(uri)
    query = URI.decode_query(query || "")
    of_list = of_list(list, query)
    saved = saved(socket.assigns.saved_view)
    arrival? = not socket.assigns.view_seen?

    socket =
      socket
      |> assign(view_seen?: true, view_params: SavedView.keep(list, of_list))
      |> assign(whole_list: address(path, query |> Map.drop(Map.keys(of_list)) |> whole()))
      |> assign_applied()

    cond do
      of_list != %{} or Map.has_key?(query, "view") or saved == %{} ->
        {:cont, socket}

      arrival? ->
        to = address(path, Map.merge(query, saved))
        {:halt, LiveView.push_patch(socket, to: to, replace: true)}

      true ->
        {:halt, LiveView.push_patch(socket, to: address(path, whole(query)))}
    end
  end

  # The parameters of the address that are the collection's: the names that
  # a view keeps, and the page.
  defp of_list(list, query) do
    names = ["page" | SavedView.names(list)]
    for {name, value} <- query, name in names, value != "", into: %{}, do: {name, value}
  end

  defp saved(%SavedView{params: params}) when is_map(params), do: params
  defp saved(_none), do: %{}

  defp whole(query), do: Map.put(query, "view", "all")

  defp address(path, query) when map_size(query) == 0, do: path
  defp address(path, query), do: path <> "?" <> URI.encode_query(query)

  defp assign_applied(socket) do
    saved = saved(socket.assigns.saved_view)
    assign(socket, view_applied?: saved != %{} and saved == socket.assigns.view_params)
  end

  defp handle_event("save_view", _params, socket) do
    %{view_list: list, view_params: params} = socket.assigns

    case Accounts.save_view(list, params, options(socket)) do
      {:ok, view} ->
        {:halt,
         socket
         |> assign(saved_view: view)
         |> assign_applied()
         |> LiveView.put_flash(:info, "The view is saved.")}

      {:error, error} ->
        {:halt, LiveView.put_flash(socket, :error, refusal(error))}
    end
  end

  defp handle_event("forget_view", _params, %{assigns: %{saved_view: %SavedView{}}} = socket) do
    case Accounts.forget_view(socket.assigns.saved_view, options(socket)) do
      :ok ->
        {:halt,
         socket
         |> assign(saved_view: nil, view_applied?: false)
         |> LiveView.put_flash(:info, "Your view is removed.")}

      {:error, error} ->
        {:halt, LiveView.put_flash(socket, :error, refusal(error))}
    end
  end

  defp handle_event("forget_view", _params, socket), do: {:halt, socket}
  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp refusal(error), do: Enum.join(Accounts.error_messages(error), " ")

  @doc """
  What a view holds, in the words of the filters of its list: one sentence
  for each name, such as "Who: Given to me.". `fields` names each name of
  the list, as `{name, label, choices}`: `choices` is a list of
  `{words, value}`, or nil for a text such as the search. A value that is
  no choice now, such as a member who left, says so.
  """
  @spec words(map, [{String.t(), String.t(), [{String.t(), String.t()}] | nil}]) :: [String.t()]
  def words(params, fields) when is_map(params) do
    for {name, label, choices} <- fields,
        value = params[name],
        is_binary(value),
        do: "#{label}: #{value_words(name, value, choices)}."
  end

  defp value_words("sort", value, choices) do
    value
    |> String.split(",", trim: true)
    |> Enum.map_join(", then ", fn
      "-" <> field -> "#{choice(field, choices)}, in reverse order"
      field -> choice(field, choices)
    end)
  end

  defp value_words(_name, value, nil), do: value
  defp value_words(_name, value, choices), do: choice(value, choices)

  defp choice(value, choices) do
    case List.keyfind(choices || [], value, 1) do
      {words, _value} -> words
      nil -> "a choice that is gone"
    end
  end
end
