defmodule RescordWeb.LogRoute do
  @moduledoc """
  Puts the route template of a request or a page in the fields of the
  log, as `route` (ADR 0125): `/o/:organisation/residents/:id`, never the
  path that was asked for, and never its query string. A link can carry a
  token, such as the link of a calendar feed, and a fault can leave the
  server (`Rescord.Faults.Reporters.Sentry`).

  - `[:phoenix, :endpoint, :start]` clears it, as a process of Bandit
    serves each request of a connection in turn.
  - `[:phoenix, :router_dispatch, :start]` sets the template of the route
    that the router chose.
  - `[:phoenix, :live_view, :mount, :start]` and `:handle_params` set it in
    the process of a page: the router finds the template of the address of
    the page, and gives only the template.
  """

  @handler "rescord-log-route"

  @doc "Starts to listen. A second call changes nothing."
  @spec attach() :: :ok
  def attach do
    events = [
      [:phoenix, :endpoint, :start],
      [:phoenix, :router_dispatch, :start],
      [:phoenix, :live_view, :mount, :start],
      [:phoenix, :live_view, :handle_params, :start]
    ]

    case :telemetry.attach_many(@handler, events, &__MODULE__.handle/4, nil) do
      :ok -> :ok
      {:error, :already_exists} -> :ok
    end
  end

  @doc false
  def handle([:phoenix, :endpoint, :start], _measurements, _metadata, _config),
    do: Rescord.Log.forget([:route])

  def handle([:phoenix, :router_dispatch, :start], _measurements, %{route: route}, _config)
      when is_binary(route),
      do: Rescord.Log.context(route: route)

  def handle(
        [:phoenix, :live_view, _event, :start],
        _measurements,
        %{socket: socket} = meta,
        _config
      ) do
    with %{router: router} when is_atom(router) and not is_nil(router) <- socket,
         uri when is_binary(uri) <- meta[:uri],
         %URI{path: path, host: host} when is_binary(path) <- URI.parse(uri),
         %{route: route} when is_binary(route) <-
           Phoenix.Router.route_info(router, "GET", path, host) do
      Rescord.Log.context(route: route)
    end

    :ok
  end

  def handle(_event, _measurements, _metadata, _config), do: :ok
end
