defmodule Rescord.Tasks.PriorityTest do
  @moduledoc """
  Holds the priority of a task (issue 46, ADR 0140): a task and a routine
  are normal at first, an urgent task comes before the others of its day
  in each read that a page or the first page shows, and a routine gives
  its priority to its tasks.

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
    lists = lists!(organisation, root)
    options = [actor: administrator, tenant: organisation]
    today = Accounts.today(organisation)
    {from, _next} = Accounts.day_range(organisation, today)

    {:ok,
     organisation: organisation,
     options: options,
     biscuit: resident!(lists, options),
     today: today,
     at: fn hours -> DateTime.add(from, hours, :hour) end}
  end

  defp plan!(context, title, hours, attributes \\ %{}) do
    Map.merge(%{title: title, due_at: context.at.(hours)}, attributes)
    |> Tasks.plan_task!(context.options)
  end

  defp titles(tasks), do: Enum.map(tasks, & &1.title)

  test "a task is normal at first", context do
    assert plan!(context, "Shelves", 6).priority == :normal
    assert Tasks.Priority.values() == [:urgent, :normal]
    assert Enum.map(Tasks.Priority.values(), &Tasks.Priority.rank/1) == [0, 1]
  end

  test "an urgent task comes first, then the order of the times", context do
    plan!(context, "Clean the shelves", 6)
    plan!(context, "Feed the hens", 7)

    plan!(context, "Check the wound of Biscuit", 9, %{
      priority: :urgent,
      resident_ids: [context.biscuit.id]
    })

    expected = ["Check the wound of Biscuit", "Clean the shelves", "Feed the hens"]

    {:ok, day} = Tasks.day(context.today, context.options)
    assert titles(day) == expected

    {:ok, read} =
      context.today |> Tasks.query_to_day(context.options) |> Ash.read(context.options)

    assert titles(read) == expected

    {:ok, %{rows: rows}} =
      Tasks.attention(:administrator, [now: context.at.(23)] ++ context.options)

    assert titles(Enum.map(rows, & &1.record)) == expected

    {:ok, rows} = Tasks.of_resident(context.biscuit.id, context.today, context.options)
    assert titles(Enum.map(rows, & &1.task)) == ["Check the wound of Biscuit"]

    # A revision makes a task normal again, and it takes its place in time.
    [urgent | _rest] = day
    Tasks.revise_task!(urgent, %{priority: :normal}, context.options)
    {:ok, day} = Tasks.day(context.today, context.options)
    assert titles(day) == ["Clean the shelves", "Feed the hens", "Check the wound of Biscuit"]
  end

  test "a routine gives its priority to its tasks, and a revision to the later ones", context do
    tomorrow = Date.add(context.today, 1)

    routine =
      Tasks.start_routine!(
        %{
          title: "Check the wound",
          priority: :urgent,
          pattern: :daily,
          starts_on: tomorrow,
          times: [~T[08:00:00]],
          days_ahead: 3,
          resident_ids: [context.biscuit.id]
        },
        context.options
      )

    assert routine.priority == :urgent
    {:ok, tasks} = Tasks.day(tomorrow, context.options)
    assert [%{priority: :urgent}] = tasks

    Tasks.revise_routine!(routine, %{priority: :normal}, context.options)
    {:ok, tasks} = Tasks.day(tomorrow, context.options)
    assert [%{priority: :normal}] = tasks
  end
end
