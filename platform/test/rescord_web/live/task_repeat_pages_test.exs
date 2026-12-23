defmodule RescordWeb.TaskRepeatPagesTest do
  @moduledoc """
  Holds the field "Repeats" of "New task" (ADR 0150): who sees it, the
  fields of each pattern, the routine that it starts, and what the page
  says of the first task of that routine.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest, only: [render_submit: 3]
  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, ClockFixtures, Tasks}
  alias RescordWeb.TaskWords

  doctest RescordWeb.RoutineFields

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: administrator, tenant: organisation]
    # Each test compares its day with the day that the page reads.
    ClockFixtures.clear_of_midnight(organisation)
    today = Accounts.today(organisation)

    {:ok,
     organisation: organisation,
     administrator: administrator,
     member: member,
     lists: lists,
     options: options,
     today: today,
     tomorrow: Date.add(today, 1),
     biscuit: resident!(lists, options),
     path: ~p"/o/#{organisation.short_name}/tasks",
     conn: sign_in(context.conn, administrator)}
  end

  defp new_task, do: main() |> details("New task")

  # Runs `fun` on the fields of "New task": the filters of the list have
  # some of the same labels.
  defp in_form(session, fun), do: within(session, new_task(), fun)

  defp pick(session, field, option), do: in_form(session, &select(&1, field, option: option))

  defp fill(session, field, value), do: in_form(session, &fill_in(&1, field, with: value))

  defp tick(session, field), do: in_form(session, &check(&1, field))

  defp untick(session, field), do: in_form(session, &uncheck(&1, field))

  defp submit(session, button), do: in_form(session, &click_button(&1, button))

  # A new task with a title, from the first day of `day`, that repeats.
  defp repeating(context, title, option, day) do
    context.conn
    |> visit(context.path)
    |> fill("What to do", title)
    |> fill("Day", Date.to_iso8601(day))
    |> pick("Repeats", option)
  end

  defp routine!(context) do
    {:ok, [routine]} = Tasks.routines(context.options)
    routine
  end

  defp tasks_on(context, day) do
    {:ok, tasks} = Tasks.day(day, context.options)
    tasks
  end

  describe "the field Repeats" do
    test "is not there for a person who cannot start a routine", context do
      session = build_conn() |> sign_in(context.member) |> visit(context.path)

      assert has?(session, new_task() |> field("Day"))
      refute has?(session, new_task() |> field("Repeats"))
      assert has?(session, main() |> region("Tasks of the day"))

      assert_has(session, main(), text: "or make tasks that repeat with a routine")
    end

    test "starts at \"Does not repeat\", and the form plans one task", context do
      session = visit(context.conn, context.path)

      assert value(session, new_task() |> field("Repeats")) == "Does not repeat"
      assert has?(session, new_task() |> button("Plan the task"))
      refute has?(session, new_task() |> field("First day"))
      refute has?(session, new_task() |> field("Last day, if there is one"))
      assert_has(session, main(), text: "choose how under Repeats")

      session
      |> fill("What to do", "Once")
      |> submit("Plan the task")
      |> assert_has(status(), text: "The task is added.")

      assert {:ok, []} = Tasks.routines(context.options)
    end

    test "shows the fields of the pattern that the person picks", context do
      # A Wednesday: its box is ticked for a routine of days of the week.
      session = repeating(context, "Feed", "Each day", ~D[2027-01-06])

      for name <- ["First day", "A second time, if there is one", "Last day, if there is one"] do
        assert has?(session, new_task() |> field(name))
      end

      assert has?(session, new_task() |> button("Start the routine"))
      assert_has(session, new_task(), text: "A task that repeats is a routine.")
      assert_has(session, new_task(), text: "Each task of the routine is urgent")
      refute has?(session, new_task() |> field("Monday"))
      refute has?(session, new_task() |> field("Every how many days"))

      session = pick(session, "Repeats", "On given days of the week")
      assert checked?(session, new_task() |> field("Wednesday"))
      refute checked?(session, new_task() |> field("Monday"))

      session = pick(session, "Repeats", "Every number of days")
      assert has?(session, new_task() |> field("Every how many days"))
      assert has?(session, new_task() |> field("Count the days from"))
      refute has?(session, new_task() |> field("Monday"))

      session = pick(session, "Repeats", "Every number of months")
      assert has?(session, new_task() |> field("Every how many months"))

      session = pick(session, "Repeats", "Does not repeat")
      assert has?(session, new_task() |> button("Plan the task"))
      refute has?(session, new_task() |> field("A second time, if there is one"))
    end

    test "keeps a box of a day of the week that the person unticks", context do
      session =
        context
        |> repeating("Feed", "On given days of the week", ~D[2027-01-06])
        |> untick("Wednesday")
        |> fill("Note", "Two scoops")

      refute checked?(session, new_task() |> field("Wednesday"))

      session
      |> submit("Start the routine")
      |> assert_has(main() |> alert(), text: "Weekdays needs one day of the week or more")

      assert {:ok, []} = Tasks.routines(context.options)
    end
  end

  test "a box of a member that the person unticks stays so after another change", context do
    email = to_string(context.member.email)

    session =
      context.conn
      |> visit(context.path)
      |> tick(email)
      |> fill("Note", "Two scoops")
      |> untick(email)
      |> fill("Note", "Three scoops")

    refute checked?(session, new_task() |> field(email))
  end

  describe "a task that repeats" do
    test "is a routine with the facts of the form, and opens the day of its first task",
         context do
      context
      |> repeating("Clean the water bottles", "Each day", context.tomorrow)
      |> pick("Kind", "Clean")
      |> fill("Time", "07:30")
      |> fill("A second time, if there is one", "17:00")
      |> pick("For a resident", "Biscuit")
      |> tick("Urgent")
      |> pick("Remind", "An hour before")
      |> tick(to_string(context.member.email))
      |> fill("Note", "Hot water")
      |> submit("Start the routine")
      |> assert_has(status(),
        text:
          "The routine Clean the water bottles is started. " <>
            "Its first task is on #{TaskWords.day(context.tomorrow)}."
      )
      |> assert_path(context.path, query_params: %{day: Date.to_iso8601(context.tomorrow)})

      routine = routine!(context)
      assert routine.pattern == :daily
      assert routine.starts_on == context.tomorrow
      assert routine.times == [~T[07:30:00], ~T[17:00:00]]
      assert routine.priority == :urgent
      assert routine.remind_before == 60
      assert routine.kind_id == context.lists.task_kind.clean
      assert routine.assignee_ids == [context.member.id]
      assert routine.resident_ids == [context.biscuit.id]
      assert routine.note == "Hot water"

      tasks = tasks_on(context, context.tomorrow)
      assert Enum.map(tasks, & &1.routine_id) == [routine.id, routine.id]
      assert tasks_on(context, context.today) == []
    end

    test "with a time of today that has passed starts at the next one", context do
      context
      |> repeating("Feed", "Each day", context.today)
      |> fill("Time", "00:00")
      |> submit("Start the routine")
      |> assert_has(status(), text: "Its first task is on #{TaskWords.day(context.tomorrow)}.")

      assert tasks_on(context, context.today) == []
      assert [_task] = tasks_on(context, context.tomorrow)
    end

    test "from a day further ahead than the days ahead says when it shows", context do
      later = Date.add(context.today, 30)

      context
      |> repeating("Feed", "Each day", later)
      |> submit("Start the routine")
      |> assert_has(status(),
        text:
          "Its first task is on #{TaskWords.day(later)}, and shows on this page 14 days before."
      )
      |> assert_path(context.path, query_params: %{day: Date.to_iso8601(context.today)})

      assert tasks_on(context, later) == []
    end

    test "with no day of its pattern before its last day says so", context do
      # A Wednesday, and Monday alone ticked.
      day = ~D[2027-01-06]

      context
      |> repeating("Feed", "On given days of the week", day)
      |> fill("Last day, if there is one", Date.to_iso8601(day))
      |> untick("Wednesday")
      |> tick("Monday")
      |> submit("Start the routine")
      |> assert_has(status(), text: "The routine Feed is started. It has no task to make.")

      assert routine!(context).weekdays == [1]
    end

    test "counts from the last task, or in months, as the form says", context do
      context
      |> repeating("Weigh", "Every number of days", context.tomorrow)
      |> fill("Every how many days", "7")
      |> pick("Count the days from", "The day when a member last finishes a task")
      |> submit("Start the routine")
      |> assert_has(status(), text: "The routine Weigh is started.")

      assert %{pattern: :interval, every: 7, count_from: :last_done} = routine!(context)
      Tasks.remove_routine!(routine!(context), context.options)

      context
      |> repeating("Vet check", "Every number of months", context.tomorrow)
      |> fill("Every how many months", "36")
      |> submit("Start the routine")
      |> assert_has(status(), text: "Its first task is on #{TaskWords.day(context.tomorrow)}.")

      assert %{pattern: :monthly, every: 36} = routine!(context)
    end

    test "that is refused shows each problem at the field of the form", context do
      session =
        context
        |> repeating("Feed", "Each day", context.tomorrow)
        |> fill("Last day, if there is one", Date.to_iso8601(context.today))
        |> submit("Start the routine")
        |> assert_has(main() |> alert(), text: "Last day cannot be before the first day")

      assert description(session, new_task() |> field("Last day, if there is one")) =~
               "Last day cannot be before the first day"

      assert value(session, new_task() |> field("What to do")) == "Feed"
      assert {:ok, []} = Tasks.routines(context.options)
    end

    test "is refused for a forged event of a person who cannot start a routine", context do
      build_conn()
      |> sign_in(context.member)
      |> visit(context.path)
      |> unwrap(
        &render_submit(&1, "plan", %{
          "task" => %{
            "title" => "Feed",
            "date" => Date.to_iso8601(context.tomorrow),
            "time" => "09:00",
            "pattern" => "daily"
          }
        })
      )
      |> assert_has(main() |> alert(), text: "You cannot do that")

      assert {:ok, []} = Tasks.routines(context.options)
      assert tasks_on(context, context.tomorrow) == []
    end
  end
end
