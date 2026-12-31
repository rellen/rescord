defmodule RescordWeb.Outdated do
  @moduledoc """
  Tells a page that stayed open across an upgrade (ADR 0152).

  After an upgrade LiveView joins the new server and draws the new markup,
  while the tab keeps the stylesheet and the scripts that it loaded, so the
  page can look broken. The browser names those files at each join. When
  they are not the files of this server, this hook sends the event
  `rescord:outdated`, and `assets/js/outdated.ts` loads the page again.
  Each root LiveView of Rescord takes the hook, in the router.
  """

  import Phoenix.LiveView, only: [push_event: 3, static_changed?: 1]

  def on_mount(:default, _params, _session, socket) do
    if static_changed?(socket),
      do: {:cont, push_event(socket, "rescord:outdated", %{})},
      else: {:cont, socket}
  end
end
