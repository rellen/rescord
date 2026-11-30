defmodule Rescord.MorningListTest do
  @moduledoc """
  Holds the morning list (issue 46, ADR 0143): it is off at first; it comes
  once a day, at the hour that the person chose in the time zone of the
  organisation, when the first page has something for them; it says
  nothing on a day when nothing needs them; it holds no count; and the
  first page marks it as read.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures

  alias Rescord.{Accounts, MorningList, Notifications, Tasks}
  alias Rescord.Notifications.Message

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, sam} = member!(organisation, :member, administrator)
    {_, kim} = member!(organisation, :member, administrator)
    today = Accounts.today(organisation)

    {
      :ok,
      # An instant of a day of the organisation, at a local time.
      organisation: organisation,
      admin: [actor: administrator, tenant: organisation],
      sam: sam,
      kim: kim,
      today: today,
      at: fn day, time -> Accounts.local_instant(organisation, Date.add(today, day), time) end
    }
  end

  defp as(context, user), do: [actor: user, tenant: context.organisation]

  defp lists(context, user) do
    {:ok, notifications} = Notifications.notifications(as(context, user))
    for %{kind: :digest} = notification <- notifications, do: notification
  end

  defp overdue_task!(context) do
    Tasks.plan_task!(
      %{title: "Clean the hutch", due_at: context.at.(0, ~T[06:00:00])},
      context.admin
    )
  end

  test "is off at first", context do
    overdue_task!(context)
    assert Notifications.morning_list(as(context, context.sam)) == nil

    :ok = MorningList.send_due(context.organisation, context.at.(0, ~T[23:30:00]))
    assert lists(context, context.sam) == []
  end

  test "comes once a day, at the hour of the person, when something needs them", context do
    overdue_task!(context)
    {:ok, _} = Notifications.set_morning_list(7, [], as(context, context.sam))
    {:ok, _} = Notifications.set_morning_list(9, [], as(context, context.kim))

    :ok = MorningList.send_due(context.organisation, context.at.(0, ~T[06:30:00]))
    assert lists(context, context.sam) == []

    :ok = MorningList.send_due(context.organisation, context.at.(0, ~T[08:05:00]))
    assert [_one] = lists(context, context.sam)
    assert lists(context, context.kim) == []

    # The next run of the same day sends nothing more.
    :ok = MorningList.send_due(context.organisation, context.at.(0, ~T[09:05:00]))
    assert [_one] = lists(context, context.sam)
    assert [_one] = lists(context, context.kim)

    # And the next day, one more.
    :ok = MorningList.send_due(context.organisation, context.at.(1, ~T[07:05:00]))
    assert [_two, _one] = lists(context, context.sam)

    assert Notifications.morning_list(as(context, context.sam)).last_sent_on ==
             Date.add(context.today, 1)
  end

  test "says nothing on a day when nothing needs the person", context do
    {:ok, _} = Notifications.set_morning_list(7, [], as(context, context.sam))

    :ok = MorningList.send_due(context.organisation, context.at.(0, ~T[08:05:00]))
    assert lists(context, context.sam) == []
    assert Notifications.morning_list(as(context, context.sam)).last_sent_on == context.today

    # Something that needs the person later in the day waits for tomorrow.
    overdue_task!(context)
    :ok = MorningList.send_due(context.organisation, context.at.(0, ~T[10:05:00]))
    assert lists(context, context.sam) == []
  end

  test "holds no count, opens the first page, and the first page marks it as read",
       context do
    overdue_task!(context)
    {:ok, _} = Notifications.set_morning_list(7, [:ntfy], as(context, context.sam))
    :ok = MorningList.send_due(context.organisation, context.at.(0, ~T[08:05:00]))
    [list] = lists(context, context.sam)

    message = Message.for(list, context.organisation)
    assert message.body == "Your morning list is ready."
    assert String.ends_with?(message.url, "/o/#{context.organisation.short_name}")

    assert Notifications.channels_for_job(context.sam.id, :digest, context.organisation) == [
             :ntfy
           ]

    assert Notifications.unread_count(as(context, context.sam)) == 1
    :ok = Notifications.mark_morning_read(as(context, context.sam))
    assert Notifications.unread_count(as(context, context.sam)) == 0
  end

  test "a person changes and stops only their own, and the channels of the others stay",
       context do
    {:ok, morning} = Notifications.set_morning_list(7, [], as(context, context.sam))
    {:ok, changed} = Notifications.set_morning_list(6, [:web_push], as(context, context.sam))
    assert changed.id == morning.id
    assert {changed.hour, changed.channels} == {6, [:web_push]}

    # The morning list is not a kind of "What goes where".
    refute Map.has_key?(Notifications.preferences(as(context, context.sam)), :digest)

    assert {:error, _forbidden} =
             Notifications.stop_morning_list(changed, as(context, context.kim))

    :ok = Notifications.stop_morning_list(changed, as(context, context.sam))
    assert Notifications.morning_list(as(context, context.sam)) == nil
  end
end
