defmodule Rescord.Faults.Workers.Prune do
  @moduledoc """
  Deletes each fault of the store that did not come for the days of the
  settings, with its samples, each night (`Rescord.Faults.prune/1`,
  ADR 0125).
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  require Rescord.Log

  @impl Oban.Worker
  def perform(_job) do
    case Rescord.Faults.prune() do
      :ok ->
        :ok

      {:error, error} ->
        Rescord.Log.failure(:warning, "The old faults stay, for the next night", error)
        :ok
    end
  end
end
