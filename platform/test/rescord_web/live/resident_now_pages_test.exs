defmodule RescordWeb.ResidentNowPagesTest do
  @moduledoc """
  Holds the block "Now" of the page of a resident (issue 43, ADR 0136):
  what each part shows, Done on a task, what a role with no power sees,
  the words when nothing is due, and the change that another member makes.
  The tests find what a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest, only: [render_async: 1]
  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, ClockFixtures, Journal, Locations, Residents, Tasks}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]
    ClockFixtures.clear_of_midnight(organisation)

    biscuit = resident!(lists, options, %{name: "Biscuit", markings: "White blaze"})

    {:ok,
     organisation: organisation,
     administrator: administrator,
     member: member,
     lists: lists,
     options: options,
     admin: [actor: administrator, tenant: organisation],
     today: Accounts.today(organisation),
     biscuit: biscuit,
     path: ~p"/o/#{organisation.short_name}/residents/#{biscuit.id}",
     conn: sign_in(context.conn, member)}
  end

  defp open(conn, path), do: conn |> visit(path) |> unwrap(&render_async/1)
  defp open_as(user, path), do: build_conn() |> sign_in(user) |> open(path)

  defp now, do: main() |> region("Now")
  defp tasks, do: now() |> list("Tasks")

  # A task a minute ago: it is of today, and overdue (`Rescord.ClockFixtures`).
  defp plan!(context, title, subjects) do
    Tasks.plan_task!(
      Map.merge(%{title: title, due_at: DateTime.add(DateTime.utc_now(), -60)}, subjects),
      context.options
    )
  end

  defp prescribe!(context) do
    entry =
      Journal.write_entry!(
        %{
          resident_id: context.biscuit.id,
          kind: :prescription,
          medication: "Meloxicam",
          dose: "0.2 mL",
          route: :oral,
          course: :long_term
        },
        context.options
      )

    {:ok, %{prescription: prescription}} = Journal.entry_with_facts(entry.id, context.options)
    prescription
  end

  # A member whose role has no power: the person reads, and changes nothing.
  defp reader!(context) do
    {:ok, role} = Accounts.define_role(%{name: "Reader", powers: []}, context.admin)
    {membership, person} = member!(context.organisation, :member, context.administrator)
    {:ok, _member} = Accounts.set_member_role(membership, role.id, context.admin)
    person
  end

  test "shows the allergies, the tasks, the medication, the conditions and the handling",
       context do
    Journal.record_allergy!(
      %{
        resident_id: context.biscuit.id,
        substance: "Penicillin",
        category: :medication,
        severe: true
      },
      context.options
    )

    pepper = resident!(context.lists, context.options, %{name: "Pepper"})

    group =
      Residents.form_group!(
        %{name: "Goat herd", resident_ids: [context.biscuit.id, pepper.id]},
        context.options
      )

    barn = Locations.add_location!(%{name: "Barn"}, context.admin)

    {:ok, _placement} =
      Locations.settle({:resident, context.biscuit.id}, barn.id, context.options)

    plan!(context, "Brush Biscuit", %{resident_ids: [context.biscuit.id]})
    plan!(context, "Move the herd", %{group_ids: [group.id]})
    plan!(context, "Sweep the barn", %{location_ids: [barn.id]})
    plan!(context, "Feed Pepper", %{resident_ids: [pepper.id]})
    prescribe!(context)

    Journal.write_entry!(
      %{
        resident_id: context.biscuit.id,
        kind: :diagnosis,
        condition_id: context.lists.condition.respiratory_infection
      },
      context.options
    )

    context.conn
    |> open(context.path)
    |> assert_has(now() |> list("Allergies and reactions"), text: "Penicillin Severe")
    |> assert_has(tasks() |> item(~r/^Brush Biscuit/), text: "Overdue")
    |> assert_has(tasks() |> item(~r/^Move the herd/), text: "For Goat herd")
    |> assert_has(tasks() |> item(~r/^Sweep the barn/), text: "For Barn")
    |> refute_has(tasks(), text: "Feed Pepper")
    |> assert_has(
      tasks()
      |> item(~r/^Brush Biscuit/)
      |> button("Done with the task Brush Biscuit")
    )
    |> assert_has(now() |> list("Medication today") |> item(~r/^Meloxicam/),
      text: "0.2 mL, by mouth, long-term"
    )
    |> assert_has(now() |> list("Medication today"), text: "Not given today.")
    |> assert_has(now() |> list("Conditions") |> link("Respiratory infection"))
    |> assert_has(now() |> definition("Markings"), text: "White blaze")
  end

  test "Done marks the task done, and the block keeps it among those done today", context do
    plan!(context, "Brush Biscuit", %{resident_ids: [context.biscuit.id]})

    context.conn
    |> open(context.path)
    |> click(tasks() |> button("Done with the task Brush Biscuit"))
    |> assert_has(status(), text: "The task Brush Biscuit is done.")
    |> assert_has(now(), text: "Nothing is left to do today.")
    |> assert_has(now() |> details("Done or skipped today (1)"), text: "Brush Biscuit Done")
  end

  test "a role with no power over the tasks has no Done", context do
    plan!(context, "Brush Biscuit", %{resident_ids: [context.biscuit.id]})

    context
    |> reader!()
    |> open_as(context.path)
    |> assert_has(tasks() |> item(~r/^Brush Biscuit/))
    |> refute_has(button("Done with the task Brush Biscuit"))
  end

  test "says when nothing is due, and a member can plan a task", context do
    plain = resident!(context.lists, context.options, %{name: "Clover"})
    path = ~p"/o/#{context.organisation.short_name}/residents/#{plain.id}"

    context.conn
    |> open(path)
    |> assert_has(now(), text: "Nothing is due for Clover today.")
    |> assert_has(now() |> link("Plan a task on the page of the tasks."))

    context
    |> reader!()
    |> open_as(path)
    |> assert_has(now(), text: "Nothing is due for Clover today.")
    |> refute_has(now() |> link("Plan a task on the page of the tasks."))
  end

  test "a resident that left has no block", context do
    {:ok, _} =
      Residents.record_departure(
        %{resident_id: context.biscuit.id, kind: :release, departed_on: context.today},
        context.options
      )

    context.conn
    |> open(context.path)
    |> refute_has(now())
  end

  test "shows a dose that another member gives, with no reload", context do
    prescription = prescribe!(context)
    session = open(context.conn, context.path)
    assert_has(session, now() |> list("Medication today"), text: "Not given today.")

    Journal.write_entry!(
      %{resident_id: context.biscuit.id, kind: :dose, prescription_id: prescription.id},
      context.admin
    )

    session
    |> assert_has(now() |> list("Medication today"), text: "Given today at")
    |> refute_has(now() |> list("Medication today"), text: "Not given today.")
  end

  describe "the page of a task that gives a dose" do
    setup context do
      prescription = prescribe!(context)

      Journal.write_entry!(
        %{
          resident_id: context.biscuit.id,
          kind: :measurement,
          measure_kind_id: context.lists.measure_kind.weight,
          value: "4.2",
          unit_id: context.lists.unit.kg
        },
        context.options
      )

      Journal.write_entry!(
        %{
          resident_id: context.biscuit.id,
          kind: :diagnosis,
          condition_id: context.lists.condition.respiratory_infection
        },
        context.options
      )

      task =
        plan!(context, "Medicate Biscuit", %{
          resident_ids: [context.biscuit.id],
          prescription_id: prescription.id
        })

      {:ok,
       prescription: prescription,
       task_path: ~p"/o/#{context.organisation.short_name}/tasks/#{task.id}"}
    end

    defp dose, do: main() |> article("The dose")
    defp about, do: main() |> article("About Biscuit")

    test "shows the dose and the facts of the resident", context do
      context.conn
      |> open(context.task_path)
      |> assert_has(dose() |> definition("Medication"), text: "Meloxicam")
      |> assert_has(dose() |> definition("Dose, route and days"),
        text: "0.2 mL, by mouth, long-term"
      )
      |> assert_has(dose() |> definition("Given"), text: "Not given today.")
      |> assert_has(about() |> definition("Weight"), text: "4.2 kg")
      |> assert_has(about() |> definition("Markings"), text: "White blaze")
      |> assert_has(
        about()
        |> list("Open conditions of Biscuit")
        |> link("Respiratory infection")
      )
      |> assert_has(about() |> complementary(~r/^Allergies and reactions/), text: "None known.")
    end

    test "Done gives the dose, and the card says so", context do
      context.conn
      |> open(context.task_path)
      |> click(main() |> button("Done with the task Medicate Biscuit"))
      |> assert_has(status(), text: "The task Medicate Biscuit is done.")
      |> assert_has(dose() |> definition("Given"), text: "Given today at")
      |> refute_has(main() |> button("Done with the task Medicate Biscuit"))

      {:ok, %{given_today: [_given]}} =
        Journal.course_of(context.prescription.id, context.today, context.options)
    end

    test "Take gives the task to the member", context do
      context.conn
      |> open(context.task_path)
      |> click(main() |> button("Take the task Medicate Biscuit"))
      |> assert_has(status(), text: "The task Medicate Biscuit is yours.")
      |> refute_has(main() |> button("Take the task Medicate Biscuit"))
    end

    test "a role with no power has neither Done nor Take", context do
      context
      |> reader!()
      |> open_as(context.task_path)
      |> assert_has(dose() |> definition("Medication"), text: "Meloxicam")
      |> refute_has(main() |> button("Done with the task Medicate Biscuit"))
      |> refute_has(main() |> button("Take the task Medicate Biscuit"))
    end

    test "shows a dose that another member gives, with no reload", context do
      session = open(context.conn, context.task_path)

      Journal.write_entry!(
        %{resident_id: context.biscuit.id, kind: :dose, prescription_id: context.prescription.id},
        context.admin
      )

      assert_has(session, dose() |> definition("Given"), text: "Given today at")
    end
  end

  describe "the row Add a record" do
    defp add, do: main() |> navigation("Add a record")

    test "opens the forms a carer needs most, and Record a dose while a prescription runs",
         context do
      session = open(context.conn, context.path)
      journal = context.path <> "/journal"

      assert href(session, add() |> link("Write a note")) == journal <> "?new=general"
      assert href(session, add() |> link("Record a diagnosis")) == journal <> "?new=diagnosis"
      # No measure kind has a standard unit that is a mass yet.
      assert href(session, add() |> link("Record a measurement")) ==
               context.path <> "/measurements?new="

      refute_has(session, add() |> link("Record a dose"))

      prescribe!(context)

      {:ok, _} =
        Rescord.Lists.set_standard_unit(
          context.lists.measure_kind.weight,
          context.lists.unit.kg,
          context.admin
        )

      session = open(context.conn, context.path)
      assert href(session, add() |> link("Record a dose")) == journal <> "?new=dose"

      assert href(session, add() |> link("Record a weight")) ==
               context.path <> "/measurements?new=#{context.lists.measure_kind.weight}"
    end

    test "the empty journal and conditions hold their action, for a member who writes", context do
      context.conn
      |> open(context.path)
      |> assert_has(main() |> region("Journal") |> link("Record the first one."))
      |> assert_has(main() |> region("Conditions") |> link("A diagnosis starts one."))

      context
      |> reader!()
      |> open_as(context.path)
      |> refute_has(add())
      |> assert_has(main() |> region("Journal"), text: "No measurement yet.")
      |> refute_has(main() |> region("Journal") |> link("Record the first one."))
      |> assert_has(main() |> region("Conditions"), text: "No condition is recorded now.")
      |> refute_has(main() |> region("Conditions") |> link("A diagnosis starts one."))
    end

    test "the page of the measurements opens its form with the kind of ?new=", context do
      context.conn
      |> open(context.path <> "/measurements?new=#{context.lists.measure_kind.weight}")
      |> assert_has(main() |> details("Record a measurement"), text: "Value")
      |> assert_has(~s(details#record[open]))
      |> assert_has(
        ~s(select[name="measurement[measure_kind_id]"] option[selected][value="#{context.lists.measure_kind.weight}"])
      )
    end

    test "the form of a dose names the prescription when one alone runs", context do
      prescription = prescribe!(context)

      context.conn
      |> open(context.path <> "/journal?new=dose")
      |> assert_has(
        ~s(select[name="entry[prescription_id]"] option[selected][value="#{prescription.id}"])
      )
    end
  end

  describe "To finish the intake" do
    defp intake, do: main() |> region("To finish the intake")

    test "lists what is left for a new resident, each a link to its form", context do
      session = open(context.conn, context.path)

      assert href(session, intake() |> link("Record an examination")) ==
               context.path <> "/journal?new=examination"

      assert href(session, intake() |> link("Record its first weight")) ==
               context.path <> "/measurements?new="

      Journal.write_entry!(
        %{resident_id: context.biscuit.id, kind: :examination, note: "Bright and alert"},
        context.options
      )

      session
      |> assert_has(intake())
      |> refute_has(intake() |> link("Record an examination"))
    end

    test "is not there for a resident that came long ago, nor for a role with no power",
         context do
      old =
        resident!(context.lists, context.options, %{
          name: "Old Tom",
          arrived_on: Date.add(context.today, -40)
        })

      context.conn
      |> open(~p"/o/#{context.organisation.short_name}/residents/#{old.id}")
      |> refute_has(intake())

      context
      |> reader!()
      |> open_as(context.path)
      |> refute_has(intake())
    end
  end
end
