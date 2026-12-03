defmodule Rescord.Tasks.PlanTest do
  @moduledoc """
  Holds the plans of care (issue 46, ADR 0141): a plan applied to a
  resident from day 0 makes each of its tasks at once, in the time zone of
  the organisation; the run keeps the steps of the plan as they were; a
  stop cancels the tasks that are still ahead; several residents make one
  run each, in one transaction; and only the power `:routines` keeps the
  plans, while the power `:tasks` applies one.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Tasks}

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, root)
    lists = lists!(organisation, root)
    options = [actor: administrator, tenant: organisation]

    {:ok,
     organisation: organisation,
     options: options,
     member_options: [actor: member, tenant: organisation],
     lists: lists,
     biscuit: resident!(lists, options),
     today: Accounts.today(organisation)}
  end

  defp kitten_plan!(context, attributes \\ %{}) do
    Map.merge(
      %{
        name: "Kitten vaccines",
        steps: [
          %{title: "First vaccine", day: 0, time: ~T[09:00:00]},
          %{title: "Second vaccine", day: 28, time: ~T[09:00:00], priority: :urgent},
          %{title: "Wound check", day: 1, time: ~T[18:30:00], days: 3}
        ]
      },
      attributes
    )
    |> Tasks.add_plan!(context.options)
  end

  defp tasks_of(run, context) do
    require Ash.Query

    Tasks.Task
    |> Ash.Query.filter(plan_run_id == ^run.id)
    |> Ash.Query.sort(due_at: :asc, title: :asc)
    |> Ash.Query.load(subjects: [])
    |> Ash.read!(context.options)
  end

  defp local(task, context), do: Accounts.local_date(context.organisation, task.due_at)

  test "a plan applied from day 0 makes each task at once", context do
    plan = kitten_plan!(context)
    starts_on = Date.add(context.today, 1)

    {:ok, [run]} = Tasks.apply_plan(plan.id, [context.biscuit.id], starts_on, [], context.options)

    assert run.plan_id == plan.id
    assert run.plan_name == "Kitten vaccines"
    assert run.starts_on == starts_on
    assert length(run.steps) == 3

    tasks = tasks_of(run, context)

    assert Enum.map(tasks, &{&1.title, Date.diff(local(&1, context), starts_on), &1.priority}) ==
             [
               {"First vaccine", 0, :normal},
               {"Wound check", 1, :normal},
               {"Wound check", 2, :normal},
               {"Wound check", 3, :normal},
               {"Second vaccine", 28, :urgent}
             ]

    [first | _rest] = tasks

    assert first.due_at ==
             Accounts.local_instant(context.organisation, starts_on, ~T[09:00:00])

    assert Enum.all?(tasks, &match?([%{resident_id: _}], &1.subjects))
    assert Enum.all?(tasks, &(hd(&1.subjects).resident_id == context.biscuit.id))
    assert Enum.all?(tasks, &(&1.assignee_ids == []))

    assert {:ok, [%{id: id}]} = Tasks.runs_of_resident(context.biscuit.id, context.options)
    assert id == run.id
  end

  test "a change of the plan changes no run, and a removed plan is applied no more", context do
    plan = kitten_plan!(context)

    {:ok, [run]} =
      Tasks.apply_plan(plan.id, [context.biscuit.id], context.today, [], context.options)

    Tasks.revise_plan!(
      plan,
      %{name: "Kitten care", steps: [%{title: "Weigh", day: 0, time: ~T[08:00:00]}]},
      context.options
    )

    {:ok, run} = Tasks.run(run.id, context.options)
    assert run.plan_name == "Kitten vaccines"
    assert Enum.map(run.steps, & &1.title) == ["First vaccine", "Second vaccine", "Wound check"]
    assert length(tasks_of(run, context)) == 5

    :ok = Tasks.remove_plan(plan, context.options)
    assert {:ok, []} = Tasks.plans(context.options)
    assert {:ok, %{}} = Tasks.run(run.id, context.options)

    assert {:error, error} =
             Tasks.apply_plan(plan.id, [context.biscuit.id], context.today, [], context.options)

    assert Exception.message(error) =~ "is no plan"
  end

  test "a stop cancels the tasks that are ahead, and keeps the rest", context do
    plan = kitten_plan!(context)
    starts_on = Date.add(context.today, -2)

    {:ok, [run]} = Tasks.apply_plan(plan.id, [context.biscuit.id], starts_on, [], context.options)

    # Day 0 and day 1 have passed. The first is done, the second still due.
    [first, check | _rest] = tasks = tasks_of(run, context)
    Tasks.complete_task!(first, %{}, context.options)

    {:ok, stopped} = Tasks.stop_run(run, context.options)
    assert stopped.stopped_at

    # The wound check of day 2 is today at 18:30 in the organisation, so it
    # is behind the stop or ahead of it by the hour of the run. The one of
    # day 3 and the second vaccine are always ahead.
    behind = Enum.reject(tasks, &(DateTime.compare(&1.due_at, stopped.stopped_at) == :gt))
    assert length(behind) in 2..3
    kept = tasks_of(run, context)

    assert Enum.map(kept, & &1.id) == Enum.map(behind, & &1.id)

    assert Enum.map(kept, &{&1.title, &1.state}) ==
             [{"First vaccine", :done} | List.duplicate({"Wound check", :due}, length(kept) - 1)]

    assert hd(tl(kept)).id == check.id

    # A run stops once.
    assert {:error, _stale} = Tasks.stop_run(stopped, context.options)
  end

  test "several residents make one run each, and a refusal for one makes none", context do
    plan = kitten_plan!(context)
    pepper = resident!(context.lists, context.options)
    ids = [context.biscuit.id, pepper.id]

    {:ok, runs} = Tasks.apply_plan(plan.id, ids, context.today, [], context.options)
    assert Enum.map(runs, & &1.resident_id) == ids
    assert Enum.all?(runs, &(length(tasks_of(&1, context)) == 5))

    assert {:error, _error} =
             Tasks.apply_plan(
               plan.id,
               [pepper.id, Ecto.UUID.generate()],
               context.today,
               [],
               context.options
             )

    assert {:ok, [_one]} = Tasks.runs_of_resident(pepper.id, context.options)
  end

  test "a plan makes 200 tasks at most", context do
    steps = for day <- 0..6, do: %{title: "Feed", day: day * 30, time: ~T[08:00:00], days: 30}

    assert {:error, error} =
             Tasks.add_plan(%{name: "Too long", steps: steps}, context.options)

    assert Accounts.error_messages(error) == [
             "Steps make 210 tasks, and a plan makes 200 at most"
           ]

    assert {:ok, _plan} =
             Tasks.add_plan(%{name: "Long", steps: Enum.take(steps, 6)}, context.options)
  end

  test "the power routines keeps the plans, and the power tasks applies one", context do
    plan = kitten_plan!(context)

    assert Tasks.role_can_plan?(:administrator, :add)
    refute Tasks.role_can_plan?(:member, :add)
    assert Tasks.role_can_run?(:member, :apply)
    assert Tasks.role_can_run?(:member, :stop)

    assert {:error, %Ash.Error.Forbidden{}} =
             Tasks.add_plan(
               %{name: "Mine", steps: [%{title: "Weigh", day: 0, time: ~T[08:00:00]}]},
               context.member_options
             )

    assert {:ok, [plan_read]} = Tasks.plans(context.member_options)
    assert plan_read.id == plan.id

    assert {:ok, [run]} =
             Tasks.apply_plan(
               plan.id,
               [context.biscuit.id],
               context.today,
               [],
               context.member_options
             )

    assert {:ok, _stopped} = Tasks.stop_run(run, context.member_options)
  end
end
