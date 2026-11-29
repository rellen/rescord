defmodule RescordWeb.Drafts do
  @moduledoc """
  The words that a person typed in a form and has not sent, kept on the
  server (issue 48), so that each render draws them: also one caused by the
  change of another person (ADR 0096), and the render after LiveView
  connects again, when it sends the values of each form with `phx-change`.

  A hook of the live sessions. It keeps the params of each change event
  that `event/1` names, in one of two places:

    * **The form of an assign.** A form drawn from a form struct,
      `<.form for={@form} id="invite" phx-change={Drafts.event(:form)}>`:
      the params go into the params of the struct of the assign `form`, so
      each render draws them. The page sets the assign again after a write,
      as it does now, and the words go.
    * **A draft of an id.** A form with no struct, such as a reason in a
      row of a table: `phx-change={Drafts.event("skip-" <> id)}`, and each
      field draws `value={Drafts.value(@drafts, "skip-" <> id, ["skip",
      "reason"])}`. The assign `drafts` maps the id of a form to its params.
      After a write that the server took, the page calls `forget/2`.

  A text field of `<.input>` tells the server its words when the focus
  leaves it (`phx-debounce="blur"`, in `CoreComponents`).

  The names are text of the client: this module makes no atom, and changes
  only an assign that holds a form struct. It keeps at most `@most` drafts
  of an id, and each id has at most `@longest` characters.
  """

  import Phoenix.Component, only: [assign: 3]

  @assign "draft:@"
  @prefix "draft:"
  @most 50
  @longest 200

  @doc false
  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(:drafts, %{})
     |> Phoenix.LiveView.attach_hook(__MODULE__, :handle_event, &handle_event/3)}
  end

  @doc """
  The change event of a form: of the form struct in the assign `name` (an
  atom), or of the form with the id `id` (a text).
  """
  @spec event(atom() | String.t()) :: String.t()
  def event(name) when is_atom(name), do: @assign <> Atom.to_string(name)
  def event(id) when is_binary(id), do: @prefix <> id

  @doc """
  The value at `path` of the draft of the form `id`, or `default` when the
  person typed nothing there.
  """
  @spec value(map(), String.t(), [String.t()], term()) :: term()
  def value(drafts, id, path, default \\ nil) do
    case get_in(drafts, [id | path]) do
      value when is_binary(value) -> value
      _none -> default
    end
  end

  @doc """
  Keeps `params` as the draft of the form `id`: for a form whose change
  event does more, such as the choice of the files of an upload.
  """
  @spec keep(Phoenix.LiveView.Socket.t(), String.t(), map()) :: Phoenix.LiveView.Socket.t()
  def keep(socket, id, params) when is_map(params),
    do: assign(socket, :drafts, Map.put(socket.assigns.drafts, id, kept(params)))

  @doc "Forgets the draft of the form `id`: the server took its send."
  @spec forget(Phoenix.LiveView.Socket.t(), String.t()) :: Phoenix.LiveView.Socket.t()
  def forget(socket, id), do: assign(socket, :drafts, Map.delete(socket.assigns.drafts, id))

  defp handle_event(@assign <> name, params, socket) when is_map(params) do
    with {key, %Phoenix.HTML.Form{} = form} <- form_assign(socket.assigns, name) do
      {:halt, assign(socket, key, typed(form, params))}
    else
      _none -> {:halt, socket}
    end
  end

  defp handle_event(@prefix <> id, params, socket)
       when byte_size(id) <= @longest and is_map(params) do
    drafts = socket.assigns.drafts

    if map_size(drafts) < @most or Map.has_key?(drafts, id) do
      {:halt, assign(socket, :drafts, Map.put(drafts, id, kept(params)))}
    else
      {:halt, socket}
    end
  end

  defp handle_event(@prefix <> _id, _params, socket), do: {:halt, socket}
  defp handle_event(_event, _params, socket), do: {:cont, socket}

  # The assign with the name, found among the keys that the page has: the
  # name of the client never becomes an atom.
  defp form_assign(assigns, name) do
    Enum.find_value(assigns, fn
      {key, %Phoenix.HTML.Form{} = form} when is_atom(key) ->
        if Atom.to_string(key) == name, do: {key, form}

      _other ->
        nil
    end)
  end

  @doc """
  The form struct `form` with the values that a person typed, `params` of
  its change event. The errors of the last send stay.
  """
  @spec typed(Phoenix.HTML.Form.t(), map()) :: Phoenix.HTML.Form.t()
  def typed(%Phoenix.HTML.Form{} = form, params) do
    values =
      case form.name do
        name when is_binary(name) and name != "" -> Map.get(params, name, %{})
        _none -> params
      end

    if is_map(values), do: %{form | params: Map.merge(form.params, kept(values))}, else: form
  end

  # The values of the form, with none of the keys that LiveView adds.
  defp kept(params) do
    for {key, value} <- params,
        is_binary(key),
        not String.starts_with?(key, "_"),
        into: %{},
        do: {key, if(is_map(value), do: kept(value), else: value)}
  end
end
