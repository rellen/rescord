defmodule Rescord.Faults.Reporters.Store do
  @moduledoc """
  The fault store (ADR 0125): each fault in the database of the server,
  one row for each fingerprint with a few samples, which `/root/faults`
  shows to the root users. On by default. Nothing leaves the server.

  A new fault, or a resolved one that came back, alerts the root users
  who watch the server, when the settings say so: a message that names no
  fault, with a link to `/root/faults` (`Rescord.Health.alert_watchers/1`).
  A muted fault alerts nobody.
  """

  @behaviour Rescord.Faults.Reporter

  alias Rescord.Faults.Settings

  @impl true
  def key, do: :store

  @impl true
  def name, do: "Fault store"

  @impl true
  def description,
    do:
      "Keeps each fault in the database of this server, for this page. Nothing leaves the server."

  @impl true
  def ready?(%Settings{}), do: true

  @impl true
  def report(fault, %Settings{} = settings) do
    case Rescord.Faults.store(fault) do
      {:ok, change} when change in [:new, :again] ->
        if settings.alert?, do: Rescord.Health.alert_watchers(:faults)
        :ok

      {:ok, :known} ->
        :ok

      {:error, error} ->
        {:error, error}
    end
  end
end
