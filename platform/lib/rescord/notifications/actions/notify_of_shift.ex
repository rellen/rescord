defmodule Rescord.Notifications.Actions.NotifyOfShift do
  @moduledoc """
  The listener of `:shift_changed` (ADR 0139): a notification `:roster`,
  "A shift that you signed up for changed.", for each person of the
  signal, with the shift as what it is about.

  A person who is no member now gets none. Each role reads the shifts of
  the roster, so there is no other check of a person: a shift that was
  removed is not there for them to read, and the notification still says
  that it changed.

  It runs in a job after the commit of the change, as of its tenant, with
  no person: the change of the shift was the decision.
  """

  use Ash.Resource.Actions.Implementation

  alias Rescord.Accounts
  alias Rescord.Notifications.Notification

  @impl true
  def run(input, _opts, context) do
    signal = input.arguments.signal
    tenant = context.tenant

    signal.user_ids
    |> Enum.uniq()
    |> Enum.filter(&Accounts.member_for_job(&1, tenant))
    |> Enum.each(fn user_id ->
      Ash.create!(
        Notification,
        %{user_id: user_id, kind: :roster, shift_id: signal.shift_id},
        action: :make,
        tenant: tenant,
        authorize?: false
      )
    end)

    :ok
  end
end
