defmodule RescordWeb.ShiftPagesTest do
  @moduledoc """
  Holds the page of the shifts of the roster (ADR 0139): what an
  administrator and a member read, the form of a new shift and of a
  change, a refusal, and the removal of a shift. The page tests find what
  a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Rescord.AccountsFixtures

  alias Rescord.{Accounts, Rosters}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    today = Accounts.today(organisation)

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     member: member,
     options: [actor: administrator, tenant: organisation],
     today: today,
     path: ~p"/o/#{organisation.short_name}/roster/shifts",
     conn: sign_in(context.conn, administrator)}
  end

  defp shifts, do: main() |> region("The shifts")
  defp shift(name), do: shifts() |> row(~r/^#{name}\b/)
  defp new_shift, do: main() |> details("New shift")

  defp visit_as(user, path), do: build_conn() |> sign_in(user) |> visit(path)

  defp start!(context, facts \\ %{}) do
    %{
      name: "Morning feed",
      pattern: :daily,
      starts_on: context.today,
      start_time: ~T[07:00:00],
      end_time: ~T[09:00:00],
      needed: 2
    }
    |> Map.merge(facts)
    |> Rosters.start_shift!(context.options)
  end

  test "the page does not open for a user of another organisation, or with no sign-in", context do
    other = organisation!(context.root, "Other")
    {_, outsider} = member!(other, :administrator, context.root)

    outsider |> visit_as(context.path) |> assert_path("/")
    build_conn() |> visit(context.path) |> assert_path("/")
  end

  test "each shift is on the page with its days, its time and the people it needs", context do
    start!(context, %{location: "The kennels", note: "The key is in the shed"})

    start!(context, %{
      name: "Night check",
      pattern: :weekly,
      weekdays: [5, 6],
      start_time: ~T[22:00:00],
      end_time: ~T[06:00:00],
      needed: 1
    })

    context.conn
    |> visit(context.path)
    |> assert_has(shift("Morning feed"), text: "Morning feed The kennels The key is in the shed")
    |> assert_has(shift("Morning feed"), text: "Each day")
    |> assert_has(shift("Morning feed"), text: "7:00 am to 9:00 am")
    |> assert_has(shift("Morning feed"), text: "Needs 2 people")
    |> assert_has(shift("Morning feed"), state: "ok", text: "Runs")
    |> assert_has(shift("Night check"), text: "10:00 pm to 6:00 am the next day")
    |> assert_has(shift("Night check"), text: "Needs 1 person")
    |> assert_has(shifts() |> link("When the care is done"))
  end

  test "say so when there is none", context do
    context.conn |> visit(context.path) |> assert_has(shifts(), text: "No shift yet.")
  end

  test "a member reads the shifts, and changes none", context do
    start!(context)

    context.member
    |> visit_as(context.path)
    |> assert_has(shift("Morning feed"))
    |> refute_has(new_shift())
    |> refute_has(shifts() |> link("Change the shift Morning feed"))
    |> refute_has(shifts() |> details(~r/./))
  end

  test "a new shift is added with the facts of the form", context do
    context.conn
    |> visit(context.path)
    |> within(new_shift(), fn session ->
      session
      |> fill_in("Name", with: "Evening clean")
      |> fill_in("Location", with: "The cattery")
      |> select("How it repeats", option: "On given days of the week")
      |> check("Saturday")
      |> fill_in("Starts at", with: "17:00")
      |> fill_in("Ends at", with: "18:30")
      |> fill_in("People needed", with: "3")
      |> click(button("Add the shift"))
    end)
    |> assert_has(status(), text: "The shift Evening clean is added.")
    |> assert_has(shift("Evening clean"), text: "Each Saturday")
    |> assert_has(shift("Evening clean"), text: "5:00 pm to 6:30 pm")
    |> assert_has(shift("Evening clean"), text: "Needs 3 people")

    assert {:ok, [shift]} = Rosters.shifts_in_order(context.options)
    assert shift.location == "The cattery"
    assert shift.weekdays == [6]
  end

  test "a shift whose end is its start is refused, and the form keeps what was typed", context do
    context.conn
    |> visit(context.path)
    |> within(new_shift(), fn session ->
      session
      |> fill_in("Name", with: "Evening clean")
      |> fill_in("Starts at", with: "17:00")
      |> fill_in("Ends at", with: "17:00")
      |> click(button("Add the shift"))
    end)
    |> assert_has(new_shift() |> alert(), text: "cannot be the start time")
    |> then(fn session ->
      assert value(session, new_shift() |> field("Name")) == "Evening clean"
    end)

    assert {:ok, []} = Rosters.shifts_in_order(context.options)
  end

  test "a shift is changed on its own page", context do
    shift = start!(context)

    context.conn
    |> visit(context.path)
    |> click(shift("Morning feed") |> link("Change the shift Morning feed"))
    |> assert_path(~p"/o/#{context.organisation.short_name}/roster/shifts/#{shift.id}/edit")
    |> fill_in("Name", with: "Early feed")
    |> fill_in("Ends at", with: "10:00")
    |> click(button("Save the shift"))
    |> assert_path(context.path)
    |> assert_has(status(), text: "The shift Early feed is saved.")
    |> assert_has(shift("Early feed"), text: "7:00 am to 10:00 am")
  end

  test "a shift is removed behind a step", context do
    start!(context)

    context.conn
    |> visit(context.path)
    |> within(shift("Morning feed") |> details("Remove the shift Morning feed"), fn session ->
      click(session, button("Remove the shift Morning feed"))
    end)
    |> assert_has(status(), text: "The shift Morning feed is removed.")
    |> refute_has(shift("Morning feed"))
  end

  test "the page of the tasks and the first page link to it", context do
    org = context.organisation.short_name

    context.conn
    |> visit(~p"/o/#{org}/tasks")
    |> click(main() |> link("Shifts"))
    |> assert_path(context.path)

    context.conn
    |> visit(~p"/o/#{org}")
    |> click(main() |> link("See the shifts of the roster"))
    |> assert_path(context.path)
  end
end
