defmodule Rescord.Notifications.RosterTest do
  @moduledoc """
  Holds what the roster tells people (issue 47, step 5, ADR 0139): the
  reminder of a task for anybody goes to each member on a shift at its
  time, and to nobody when nobody is on; and a change of a shift tells
  each person whom it takes off a day, or whose times it moves, with the
  notification `:roster`, which the roster page marks as read.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures

  alias Rescord.{Accounts, Notifications, Rosters, Tasks}
  alias Rescord.Notifications.Notification

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {sam_record, sam} = member!(organisation, :member, administrator)
    {_, kim} = member!(organisation, :member, administrator)

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     admin: [actor: administrator, tenant: organisation],
     sam: sam,
     sam_record: sam_record,
     kim: kim,
     today: Accounts.today(organisation)}
  end

  defp as(context, user), do: [actor: user, tenant: context.organisation]

  # The jobs of the listeners run in the process of the test.
  defp work!, do: Oban.drain_queue(queue: :default, with_recursion: true, with_safety: false)

  defp shift!(context, facts \\ %{}) do
    %{
      name: "Morning feed",
      pattern: :daily,
      starts_on: context.today,
      start_time: ~T[07:00:00],
      end_time: ~T[09:00:00],
      needed: 2
    }
    |> Map.merge(facts)
    |> Rosters.start_shift!(context.admin)
  end

  # A sign-up as it stands, with no rule: of a shift that started too.
  defp seed!(context, shift, day, user) do
    Ash.Seed.seed!(
      Rescord.Rosters.Signup,
      %{shift_id: shift.id, day: day, user_id: user.id},
      tenant: context.organisation
    )
  end

  defp kinds(context, user, kind) do
    {:ok, notifications} = Notifications.notifications(as(context, user))
    for %{kind: ^kind} = notification <- notifications, do: notification
  end

  describe "the reminder of a task for anybody" do
    test "goes to each member on a shift at its time", context do
      day = Date.add(context.today, 3)
      shift = shift!(context)
      seed!(context, shift, day, context.sam)
      seed!(context, shift, Date.add(day, 1), context.kim)

      due_at = Accounts.local_instant(context.organisation, day, ~T[08:00:00])

      task =
        Tasks.plan_task!(
          %{title: "Fresh water", due_at: due_at, remind_before: 15},
          context.admin
        )

      :ok = Notifications.remind(context.organisation, DateTime.add(due_at, -10, :minute))

      assert [%{task_id: task_id}] = kinds(context, context.sam, :due)
      assert task_id == task.id
      assert kinds(context, context.kim, :due) == []
      assert kinds(context, context.administrator, :due) == []
    end

    test "goes to nobody when nobody is on, and is sent all the same", context do
      day = Date.add(context.today, 3)
      seed!(context, shift!(context), day, context.sam)
      due_at = Accounts.local_instant(context.organisation, day, ~T[10:00:00])

      task =
        Tasks.plan_task!(%{title: "Fresh water", due_at: due_at, remind_before: 0}, context.admin)

      :ok = Notifications.remind(context.organisation, due_at)

      assert kinds(context, context.sam, :due) == []
      {:ok, task} = Tasks.task(task.id, context.admin)
      assert task.reminded_at
    end

    test "goes only to the members that the task names, when it names some", context do
      day = Date.add(context.today, 3)
      seed!(context, shift!(context), day, context.sam)
      due_at = Accounts.local_instant(context.organisation, day, ~T[08:00:00])

      Tasks.plan_task!(
        %{title: "Weigh", due_at: due_at, remind_before: 0, assignee_ids: [context.kim.id]},
        context.admin
      )

      :ok = Notifications.remind(context.organisation, due_at)

      assert kinds(context, context.sam, :due) == []
      assert [_reminder] = kinds(context, context.kim, :due)
    end

    test "goes to nobody who is no member now", context do
      day = Date.add(context.today, 3)
      seed!(context, shift!(context), day, context.sam)
      :ok = Accounts.remove_member(context.sam_record, context.admin)
      due_at = Accounts.local_instant(context.organisation, day, ~T[08:00:00])
      Tasks.plan_task!(%{title: "Weigh", due_at: due_at, remind_before: 0}, context.admin)

      :ok = Notifications.remind(context.organisation, due_at)

      assert Ash.read!(Notification, tenant: context.organisation, authorize?: false) == []
    end
  end

  describe "a change of a shift" do
    test "tells each person whom it takes off a day, and nobody else", context do
      shift = shift!(context)
      tomorrow = Date.add(context.today, 1)
      {:ok, 1} = Rosters.sign_up(shift, tomorrow, 1, as(context, context.sam))
      {:ok, 1} = Rosters.sign_up(shift, Date.add(tomorrow, 1), 1, as(context, context.kim))

      Rosters.revise_shift!(shift, %{ends_on: tomorrow}, context.admin)
      work!()

      assert [%{shift_id: shift_id}] = kinds(context, context.kim, :roster)
      assert shift_id == shift.id
      assert kinds(context, context.sam, :roster) == []

      # A change of the note takes nobody off, and tells nobody.
      {:ok, shift} = Rosters.shift(shift.id, context.admin)
      Rosters.revise_shift!(shift, %{note: "Bring gloves"}, context.admin)
      work!()
      assert kinds(context, context.sam, :roster) == []
    end

    test "of its times tells each person on a day after now", context do
      shift = shift!(context)
      tomorrow = Date.add(context.today, 1)
      {:ok, 1} = Rosters.sign_up(shift, tomorrow, 1, as(context, context.sam))

      Rosters.revise_shift!(shift, %{start_time: ~T[06:30:00]}, context.admin)
      work!()

      assert [_told] = kinds(context, context.sam, :roster)
      assert kinds(context, context.kim, :roster) == []
    end

    test "that removes it tells each person, and the page says so", context do
      shift = shift!(context)
      tomorrow = Date.add(context.today, 1)
      {:ok, 2} = Rosters.sign_up(shift, tomorrow, 2, as(context, context.sam))

      :ok = Rosters.remove_shift(shift, context.admin)
      work!()

      # One notification for the person, not one for each day.
      assert [_told] = kinds(context, context.sam, :roster)

      {:ok, [notification]} = Notifications.notifications_with_records(as(context, context.sam))
      assert notification.kind == :roster
      assert is_nil(notification.shift)
    end

    test "is read when the person opens the roster", context do
      shift = shift!(context)
      {:ok, 1} = Rosters.sign_up(shift, Date.add(context.today, 1), 1, as(context, context.sam))
      Rosters.revise_shift!(shift, %{ends_on: context.today}, context.admin)
      work!()

      {:ok, [notification]} = Notifications.notifications_with_records(as(context, context.sam))
      assert notification.shift.name == "Morning feed"
      assert Notifications.unread_count(as(context, context.sam)) == 1
      :ok = Notifications.mark_roster_read(as(context, context.sam))
      assert Notifications.unread_count(as(context, context.sam)) == 0
    end
  end

  test "the database holds a shift to the notification :roster", context do
    shift = shift!(context)

    assert_raise Ash.Error.Invalid, fn ->
      Ash.create!(Notification, %{user_id: context.sam.id, kind: :roster},
        action: :make,
        tenant: context.organisation,
        authorize?: false
      )
    end

    assert %Notification{} =
             Ash.create!(
               Notification,
               %{user_id: context.sam.id, kind: :roster, shift_id: shift.id},
               action: :make,
               tenant: context.organisation,
               authorize?: false
             )
  end
end
