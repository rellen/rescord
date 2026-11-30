defmodule Rescord.Notifications.RemindTest do
  @moduledoc """
  Holds the reminder of a task (issue 46, ADR 0142): a task with a lead
  reminds each of its members once, when its time less the lead has come,
  and not more than 15 minutes late; a task for anybody with nobody on a
  shift, or with no lead, reminds nobody (`Rescord.Notifications.RosterTest`
  holds whoever is on); a change of its time or a reopen makes it remind again;
  a routine and a plan give their lead to their tasks; and the reminder is
  a notification of the person, about the task, which the task page marks
  as read.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Notifications, Tasks}
  alias Rescord.Notifications.Notification

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, sam} = member!(organisation, :member, administrator)
    {_, kim} = member!(organisation, :member, administrator)
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    {:ok,
     root: root,
     organisation: organisation,
     admin: [actor: administrator, tenant: organisation],
     sam: sam,
     kim: kim,
     now: now,
     at: fn minutes -> DateTime.add(now, minutes, :minute) end}
  end

  defp as(context, user), do: [actor: user, tenant: context.organisation]

  defp plan!(context, minutes, attributes) do
    %{title: "Check the wound", due_at: context.at.(minutes)}
    |> Map.merge(attributes)
    |> Tasks.plan_task!(context.admin)
  end

  defp remind!(context, minutes \\ 0),
    do: :ok = Notifications.remind(context.organisation, context.at.(minutes))

  defp reminders(context, user) do
    {:ok, notifications} = Notifications.notifications(as(context, user))
    for %{kind: :due} = notification <- notifications, do: notification.task_id
  end

  test "a task reminds each of its members once, when its time less the lead has come",
       context do
    task =
      plan!(context, 30, %{remind_before: 15, assignee_ids: [context.sam.id, context.kim.id]})

    remind!(context)
    assert reminders(context, context.sam) == []

    remind!(context, 16)
    assert reminders(context, context.sam) == [task.id]
    assert reminders(context, context.kim) == [task.id]

    {:ok, task} = Tasks.task(task.id, context.admin)
    assert task.reminded_at

    # The next run sends nothing more.
    remind!(context, 20)
    assert reminders(context, context.sam) == [task.id]
  end

  test "a task more than 15 minutes late, for anybody, or with no lead reminds nobody",
       context do
    late = plan!(context, -20, %{remind_before: 0, assignee_ids: [context.sam.id]})
    just = plan!(context, -10, %{remind_before: 0, assignee_ids: [context.sam.id]})
    plan!(context, 5, %{remind_before: 15})
    plan!(context, 5, %{assignee_ids: [context.sam.id]})

    remind!(context)
    assert reminders(context, context.sam) == [just.id]

    {:ok, late} = Tasks.task(late.id, context.admin)
    refute late.reminded_at
  end

  test "a lead that is no lead of Rescord is refused", context do
    assert {:error, error} =
             Tasks.plan_task(
               %{title: "Weigh", due_at: context.at.(60), remind_before: 30},
               context.admin
             )

    assert Rescord.Accounts.error_messages(error) |> Enum.join() =~ "Remind before"
  end

  test "a change of the time, or a reopen, makes a task remind again", context do
    task = plan!(context, 5, %{remind_before: 15, assignee_ids: [context.sam.id]})
    remind!(context)
    {:ok, task} = Tasks.task(task.id, context.admin)

    task = Tasks.revise_task!(task, %{title: "Look at the wound"}, context.admin)
    assert task.reminded_at

    task = Tasks.revise_task!(task, %{due_at: context.at.(10)}, context.admin)
    refute task.reminded_at
    remind!(context)
    assert reminders(context, context.sam) == [task.id, task.id]

    task = Tasks.complete_task!(task, %{}, as(context, context.sam))
    task = Tasks.reopen_task!(task, %{}, context.admin)
    refute task.reminded_at
  end

  test "a routine and a plan give their lead to their tasks", context do
    today = Rescord.Accounts.today(context.organisation)
    tomorrow = Date.add(today, 1)

    Tasks.start_routine!(
      %{
        title: "Feed",
        pattern: :daily,
        starts_on: tomorrow,
        times: [~T[08:00:00]],
        days_ahead: 2,
        remind_before: 60
      },
      context.admin
    )

    plan =
      Tasks.add_plan!(
        %{
          name: "Kitten care",
          steps: [%{title: "Weigh", day: 1, time: ~T[09:00:00], remind_before: 1440}]
        },
        context.admin
      )

    biscuit = context.organisation |> lists!(context.root) |> resident!(context.admin)
    {:ok, _runs} = Tasks.apply_plan(plan.id, [biscuit.id], today, [], context.admin)
    {:ok, tasks} = Tasks.day(tomorrow, context.admin)

    assert tasks |> Enum.map(&{&1.title, &1.remind_before}) |> Enum.sort() ==
             [{"Feed", 60}, {"Weigh", 1440}]
  end

  test "the reminder is the notification of the person about the task, read on its page",
       context do
    task = plan!(context, 5, %{remind_before: 15, assignee_ids: [context.sam.id]})
    remind!(context)

    {:ok, [notification]} = Notifications.notifications_with_records(as(context, context.sam))
    assert notification.kind == :due
    assert notification.task.title == "Check the wound"
    assert is_nil(notification.comment_id)

    assert Notifications.unread_count(as(context, context.sam)) == 1
    :ok = Notifications.mark_read_on({:task, task.id}, as(context, context.sam))
    assert Notifications.unread_count(as(context, context.sam)) == 0

    # A cancelled task is no reminder on the page.
    :ok = Tasks.cancel_task(task, context.admin)
    assert {:ok, []} = Notifications.notifications_with_records(as(context, context.sam))
  end

  test "the database holds what a notification is about to its kind", context do
    task = plan!(context, 5, %{})

    assert_raise Ash.Error.Invalid, fn ->
      Ash.create!(Notification, %{user_id: context.sam.id, kind: :due},
        action: :make,
        tenant: context.organisation,
        authorize?: false
      )
    end

    assert %Notification{} =
             Ash.create!(Notification, %{user_id: context.sam.id, kind: :due, task_id: task.id},
               action: :make,
               tenant: context.organisation,
               authorize?: false
             )
  end
end
