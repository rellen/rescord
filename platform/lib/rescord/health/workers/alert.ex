defmodule Rescord.Health.Workers.Alert do
  @moduledoc """
  Sends an alert to one root user on one channel (`Rescord.Health.Alerts`):
  of the sanity checks, or of a new fault of the server (`about: faults`,
  ADR 0125). A fault that can pass, such as a push service that did not
  answer, tries again, 5 times at most. Unique for an hour for each person,
  channel and subject, so a second run in that hour sends nothing more.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [
      period: 3_600,
      keys: [:user_id, :channel, :about],
      states: [:available, :scheduled, :executing, :retryable]
    ]

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => user_id, "channel" => channel} = args}) do
    key = Enum.find(Rescord.Notifications.Channel.keys(), &(Atom.to_string(&1) == channel))
    about = if args["about"] == "faults", do: :faults, else: :health

    case key && Rescord.Health.Alerts.deliver(user_id, key, about) do
      {:retry, reason} -> {:error, reason}
      _sent_or_nothing -> :ok
    end
  end
end
