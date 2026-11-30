defmodule RescordWeb.NotificationLink do
  @moduledoc """
  Builds the address of the page of notifications of an organisation. A
  notification on a device opens it (issue 29). The core cannot name a
  route (ADR 0009): `config :rescord, :notifications_page_url` names
  `page/1`, and `Rescord.Notifications.Message` calls it. An alert of the
  sanity checks opens `/root/health`: `config :rescord, :health_page_url`
  names `health/0`, and `Rescord.Health.Alerts` calls it. An alert of a new
  fault opens `/root/faults`: `config :rescord, :faults_page_url` names
  `faults/0`.
  """

  use RescordWeb, :verified_routes

  @doc "The address of the page of notifications of the organisation with this short name."
  def page(short_name) when is_binary(short_name), do: url(~p"/o/#{short_name}/notifications")

  @doc "The address of the first page of the organisation, which the morning list opens (ADR 0143)."
  def organisation(short_name) when is_binary(short_name), do: url(~p"/o/#{short_name}")

  @doc "The address of the page of the sanity checks, which an alert opens (ADR 0114)."
  def health, do: url(~p"/root/health")

  @doc "The address of the page of the faults, which an alert of a new fault opens (ADR 0125)."
  def faults, do: url(~p"/root/faults")
end
