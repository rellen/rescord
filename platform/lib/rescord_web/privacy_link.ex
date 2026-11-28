defmodule RescordWeb.PrivacyLink do
  @moduledoc """
  Builds the address of the privacy notice of an organisation (issue 52).

  The invitation email comes from the core, which cannot name a route
  (ADR 0009). The configuration `:privacy_notice_url` names `notice/1`, and
  the sender calls it.
  """

  use RescordWeb, :verified_routes

  @doc "The address of the privacy notice with the random id `notice_id`."
  def notice(notice_id) when is_binary(notice_id), do: url(~p"/privacy/#{notice_id}")
end
