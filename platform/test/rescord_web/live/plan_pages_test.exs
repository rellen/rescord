defmodule RescordWeb.PlanPagesTest do
  @moduledoc """
  Holds the pages of the plans of care (issue 46, ADR 0141): the page of
  the plans, where an administrator adds, changes and removes a plan and a
  member only reads them; and the part of the page of a resident where a
  member applies a plan and stops it. The page tests find what a person
  finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Tasks}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: administrator, tenant: organisation]
    biscuit = resident!(lists, options)

    {:ok,
     organisation: organisation,
     administrator: administrator,
     member: member,
     lists: lists,
     options: options,
     today: Accounts.today(organisation),
     biscuit: biscuit,
     path: ~p"/o/#{organisation.short_name}/plans",
     resident_path: ~p"/o/#{organisation.short_name}/residents/#{biscuit.id}",
     conn: sign_in(context.conn, administrator)}
  end

  defp plans, do: main() |> region("The plans")
  defp plan(name), do: plans() |> article(name)
  defp new_plan, do: main() |> details("New plan")
  defp resident_plans, do: main() |> region("Plans of care")

  defp visit_as(user, path), do: build_conn() |> sign_in(user) |> visit(path)

  defp add!(context) do
    Tasks.add_plan!(
      %{
        name: "After a surgery",
        steps: [
          %{title: "Check the wound", day: 1, time: ~T[09:00:00], days: 3},
          %{title: "Take the stitches out", day: 10, time: ~T[10:00:00], priority: :urgent}
        ]
      },
      context.options
    )
  end

  describe "the page of the plans" do
    test "adds a plan with the steps of the form, and leaves out a row with no task", context do
      context.conn
      |> visit(context.path)
      |> assert_has(plans(), text: "No plan yet.")
      |> assert_has(plans(), text: "Add one with New plan.")
      |> fill_in("Name", with: "Kitten vaccines")
      |> fill_in("Task of step 1", with: "First vaccine")
      |> fill_in("Day of step 1", with: "0")
      |> fill_in("Time of step 1", with: "09:00")
      |> fill_in("Task of step 2", with: "Booster")
      |> fill_in("Day of step 2", with: "28")
      |> fill_in("Time of step 2", with: "09:30")
      |> check("Step 2 is urgent")
      |> select("Remind of step 2", option: "A day before")
      |> click(button("Add the plan"))
      |> assert_has(status(), text: "The plan Kitten vaccines is added.")
      |> assert_has(plan("Kitten vaccines") |> list("The steps of Kitten vaccines"),
        text: "Day 0 at 9:00 am: First vaccine"
      )
      |> assert_has(plan("Kitten vaccines"), text: "Day 28 at 9:30 am: Booster Urgent")

      assert {:ok, [plan]} = Tasks.plans(context.options)

      assert Enum.map(plan.steps, &{&1.title, &1.day, &1.days, &1.priority, &1.remind_before}) ==
               [
                 {"First vaccine", 0, 1, :normal, nil},
                 {"Booster", 28, 1, :urgent, 1440}
               ]
    end

    test "gives the form one more step, and says what was wrong with what was typed",
         context do
      session = visit(context.conn, context.path)
      refute has?(session, new_plan() |> group("Step 4"))

      session =
        session
        |> click(new_plan() |> button("Add a step"))
        |> assert_has(new_plan() |> group("Step 4"))
        |> fill_in("Name", with: "Nothing yet")
        |> click(button("Add the plan"))
        |> assert_has(new_plan() |> alert())

      assert value(session, new_plan() |> field("Name")) == "Nothing yet"

      assert {:ok, []} = Tasks.plans(context.options)
    end

    test "changes a plan, and removes one behind a step", context do
      add!(context)

      context.conn
      |> visit(context.path)
      |> click(plan("After a surgery") |> link("Change the plan After a surgery"))
      |> tap(&assert value(&1, main() |> field("Days in a row of step 1")) == "3")
      |> fill_in("Task of step 1", with: "Look at the wound")
      |> click(button("Save the plan"))
      |> assert_has(status(), text: "The plan After a surgery is saved.")
      |> assert_has(plan("After a surgery"), text: "Days 1 to 3 at 9:00 am: Look at the wound")
      |> click(plan("After a surgery") |> button("Remove the plan After a surgery"))
      |> assert_has(status(), text: "The plan After a surgery is removed.")
      |> assert_has(plans(), text: "No plan yet.")
    end

    test "is read by a member, who changes nothing", context do
      add!(context)

      context.member
      |> visit_as(context.path)
      |> assert_has(plan("After a surgery"))
      |> refute_has(new_plan())
      |> refute_has(plans() |> link(~r/^Change/))
      |> refute_has(plans() |> details(~r/./))
    end

    test "is linked from the tasks page", context do
      context.conn
      |> visit(~p"/o/#{context.organisation.short_name}/tasks")
      |> click(main() |> link("Plans of care"))
      |> assert_has(main() |> heading(level: 1), text: "Plans of care")
    end
  end

  describe "the plans of care of a resident" do
    test "are not on the page while there is no plan", context do
      context.conn |> visit(context.resident_path) |> refute_has(resident_plans())
    end

    test "a member applies a plan from day 0, and stops it", context do
      add!(context)

      context.member
      |> visit_as(context.resident_path)
      |> within(resident_plans() |> details("Apply a plan"), fn form ->
        form
        |> select("Plan", option: "After a surgery")
        |> fill_in("Day 0", with: Date.to_iso8601(context.today))
        |> check(context.member.email |> to_string())
        |> click(button("Apply the plan"))
      end)
      |> assert_has(status(), text: "The plan is applied.")
      |> assert_has(resident_plans() |> item(~r/^After a surgery/), text: "Running")
      |> assert_has(resident_plans() |> item(~r/^After a surgery/),
        text:
          "From #{RescordWeb.ResidentWords.date(context.today)} to #{RescordWeb.ResidentWords.date(Date.add(context.today, 10))}, 2 steps"
      )
      |> click(resident_plans() |> button("Stop the plan After a surgery"))
      |> assert_has(status(), text: "The plan After a surgery is stopped.")
      |> assert_has(resident_plans() |> item(~r/^After a surgery/), text: "Stopped")
      |> refute_has(resident_plans() |> details("Stop"))

      assert {:ok, [run]} = Tasks.runs_of_resident(context.biscuit.id, context.options)
      assert run.stopped_at

      # Each task of the plan was ahead, and the stop cancelled it.
      {:ok, tasks} = Tasks.tasks(context.options)
      assert tasks == []
    end
  end
end
