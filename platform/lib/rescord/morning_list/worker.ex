defmodule Rescord.MorningList.Worker do
  @moduledoc """
  Makes the morning lists that are due, at minute 5 of each hour, in each
  organisation (`Rescord.MorningList.send_due/2`, ADR 0143). A day starts
  at a different hour in each time zone. A fault in one organisation leaves
  the others to go on, and its lists come at the next run of that day.
  """

  use Oban.Worker, queue: :default, max_attempts: 1

  require Rescord.Log

  @impl Oban.Worker
  def perform(_job) do
    now = DateTime.utc_now()

    for organisation <- Rescord.Accounts.all_organisations() do
      try do
        Rescord.MorningList.send_due(organisation, now)
      rescue
        error ->
          Rescord.Log.failure(
            :error,
            "The morning lists of the organisation #{organisation.id} wait for the next run",
            error,
            stacktrace: __STACKTRACE__
          )
      end
    end

    :ok
  end
end
