defmodule Rescord.Notifications.Workers.Remind do
  @moduledoc """
  Sends the reminders of the tasks that are due, each 5 minutes, in each
  organisation (`Rescord.Notifications.remind/2`, ADR 0142). A fault in one
  organisation leaves the others to go on: its tasks remind at the next
  run while they are at most 15 minutes late.
  """

  use Oban.Worker, queue: :default, max_attempts: 1

  require Rescord.Log

  @impl Oban.Worker
  def perform(_job) do
    now = DateTime.utc_now()

    for organisation <- Rescord.Accounts.all_organisations() do
      try do
        Rescord.Notifications.remind(organisation, now)
      rescue
        error ->
          Rescord.Log.failure(
            :error,
            "The reminders of the organisation #{organisation.id} wait for the next run",
            error,
            stacktrace: __STACKTRACE__
          )
      end
    end

    :ok
  end
end
