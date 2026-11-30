defmodule Rescord.MorningList do
  @moduledoc """
  The morning list of a person (issue 46, ADR 0143): one notification, at
  the hour that they chose in the time zone of the organisation, when
  something needs them on the first page (`Rescord.Attention`). It is off
  at first, says nothing on a day when nothing needs the person, and holds
  no count: the push says only "Your morning list is ready." and opens the
  first page, which marks it as read.

  A top-level boundary, as `Rescord.Attention` is: it asks the attention of
  each domain, and `Rescord.Notifications` cannot depend on it, because
  some of those domains depend on the notifications.
  """

  use Boundary,
    top_level?: true,
    deps: [Rescord, Rescord.Accounts, Rescord.Attention, Rescord.Notifications]

  alias Rescord.{Accounts, Attention, Notifications}

  @doc """
  Makes the morning lists of an organisation that are due at `now`: for
  each person whose hour has come today and whose list the job did not make
  today, it reads the first page as that person, with their role, and makes
  the notification when the total is above 0. Each list counts as made
  today either way, so a person gets one at most each day. A person who is
  no member now gets none. The job each hour runs it, with no person.
  """
  @spec send_due(Ash.Resource.record(), DateTime.t()) :: :ok
  def send_due(organisation, %DateTime{} = now) do
    local = Accounts.local_time(organisation, now)
    today = DateTime.to_date(local)

    for preference <- Notifications.morning_lists_for_job(organisation, today, local.hour) do
      notify? = needs?(preference.user_id, organisation, now)
      Notifications.morning_list_made_for_job(preference, today, notify?, organisation)
    end

    :ok
  end

  defp needs?(user_id, organisation, now) do
    with %Accounts.User{} = user <- Accounts.user_for_job(user_id),
         role when not is_nil(role) <- Accounts.role_for_job(user, organisation) do
      organisation
      |> Attention.parts(actor: user, role: role, now: now)
      |> Attention.total()
      |> Kernel.>(0)
    else
      _no_member -> false
    end
  end
end
