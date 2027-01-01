defmodule RescordWeb.RosterPagesTest do
  @moduledoc """
  Holds the page of the roster (ADR 0139): the week in the address, each
  occurrence with how many are on and who, a sign-up for one day and for
  several weeks, "Can't come", and a person who keeps the roster putting a
  member on and taking one off. Each role sees who is on. The page tests
  find what a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Rescord.AccountsFixtures

  alias Rescord.{Accounts, Rosters}
  alias RescordWeb.TaskWords

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    today = Accounts.today(organisation)
    tomorrow = Date.add(today, 1)

    {
      :ok,
      # The week of tomorrow, so that its occurrence has not started.
      root: root,
      organisation: organisation,
      administrator: administrator,
      member: member,
      options: [actor: administrator, tenant: organisation],
      today: today,
      tomorrow: tomorrow,
      week: Date.add(tomorrow, 1 - Date.day_of_week(tomorrow)),
      path: ~p"/o/#{organisation.short_name}/roster",
      conn: sign_in(context.conn, administrator)
    }
  end

  defp visit_as(user, path), do: build_conn() |> sign_in(user) |> visit(path)

  defp week_path(context),
    do: ~p"/o/#{context.organisation.short_name}/roster?#{[week: Date.to_iso8601(context.week)]}"

  defp day(date), do: main() |> region(TaskWords.day(date))
  defp occurrence(date, name), do: day(date) |> article(name)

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

  defp on(context, shift) do
    {:ok, signups} = Rosters.signups(context.options)
    for signup <- signups, signup.shift_id == shift.id, do: {signup.day, signup.user_id}
  end

  test "the page does not open for a user of another organisation, or with no sign-in", context do
    other = organisation!(context.root, "Other")
    {_, outsider} = member!(other, :administrator, context.root)

    outsider |> visit_as(context.path) |> assert_path("/")
    build_conn() |> visit(context.path) |> assert_path("/")
  end

  test "shows each day of the week, each occurrence with its time and how many are on",
       context do
    shift = start!(context, %{location: "The kennels"})
    {:ok, 1} = Rosters.sign_up(shift, context.tomorrow, 1, context.options)

    context.member
    |> visit_as(week_path(context))
    |> assert_has(main() |> heading(level: 1), text: "Roster")
    |> assert_has(occurrence(context.tomorrow, "Morning feed"), text: "7:00 am to 9:00 am")
    |> assert_has(occurrence(context.tomorrow, "Morning feed"), text: "The kennels")
    |> assert_has(occurrence(context.tomorrow, "Morning feed"), state: "alert", text: "1 of 2")
    # Each role sees who is on (the maintainer, 28 November 2026).
    |> assert_has(
      occurrence(context.tomorrow, "Morning feed")
      |> list("On Morning feed on #{TaskWords.day(context.tomorrow)}"),
      text: to_string(context.administrator.email)
    )
    |> assert_has(day(Date.add(context.week, 6)) |> article("Morning feed"))
  end

  test "says so when no shift runs in the week", context do
    context.conn
    |> visit(context.path)
    |> assert_has(main(), text: "No shift runs in this week.")
  end

  test "moves from week to week, and the week is in the address", context do
    start!(context)
    later = Date.add(context.week, 7)

    # "This week" is there on each week, and marked only on this one.
    context.conn
    |> visit(context.path)
    |> assert_has("a[aria-current='date']", text: "This week")
    |> click(main() |> link("The week after"))
    |> assert_has(main() |> link("This week"))
    |> refute_has("a[aria-current='date']")

    context.conn
    |> visit(week_path(context))
    |> click(main() |> link("The week after"))
    |> assert_has(day(later))
    |> click(main() |> link("The week before"))
    |> assert_has(day(context.week))

    # A day that is not a Monday shows its week.
    context.conn
    |> visit(
      ~p"/o/#{context.organisation.short_name}/roster?#{[week: Date.to_iso8601(Date.add(later, 3))]}"
    )
    |> assert_has(day(later))
  end

  test "a member signs up for a day, and then says that they can't come", context do
    shift = start!(context)
    words = "Morning feed on #{TaskWords.day(context.tomorrow)}"

    session =
      context.member
      |> visit_as(week_path(context))
      |> click(occurrence(context.tomorrow, "Morning feed") |> button("Sign up for #{words}"))
      |> assert_has(status(), text: "You are signed up for #{words}.")
      |> assert_has(occurrence(context.tomorrow, "Morning feed"), text: "1 of 2")

    assert on(context, shift) == [{context.tomorrow, context.member.id}]

    session
    |> click(occurrence(context.tomorrow, "Morning feed") |> button("Can't come to #{words}"))
    |> assert_has(status(), text: "You are off #{words}.")
    |> assert_has(occurrence(context.tomorrow, "Morning feed"), text: "Nobody yet")

    assert on(context, shift) == []
  end

  test "a member signs up for the same day of four weeks", context do
    shift = start!(context)
    words = "Morning feed on #{TaskWords.day(context.tomorrow)}"

    context.member
    |> visit_as(week_path(context))
    |> within(occurrence(context.tomorrow, "Morning feed"), fn session ->
      session
      |> select("How often", option: "Each week for 4 weeks")
      |> click(button("Sign up for #{words}"))
    end)
    |> assert_has(status(), text: "You are signed up for Morning feed on 4 days.")

    assert on(context, shift) |> Enum.map(&elem(&1, 0)) |> Enum.sort(Date) ==
             for(n <- 0..3, do: Date.add(context.tomorrow, 7 * n))
  end

  test "a member puts nobody on, and takes nobody off", context do
    shift = start!(context)
    {:ok, 1} = Rosters.sign_up(shift, context.tomorrow, 1, context.options)

    context.member
    |> visit_as(week_path(context))
    |> refute_has(occurrence(context.tomorrow, "Morning feed") |> details("Put someone on"))
    |> refute_has(occurrence(context.tomorrow, "Morning feed") |> details(~r/^Remove/))
  end

  test "a person who keeps the roster puts a member on, and takes them off", context do
    shift = start!(context)
    email = to_string(context.member.email)
    words = "Morning feed on #{TaskWords.day(context.tomorrow)}"

    context.conn
    |> visit(week_path(context))
    |> within(
      occurrence(context.tomorrow, "Morning feed") |> details("Put someone on"),
      fn session ->
        session
        |> select("Member", option: email)
        |> click(button("Put the member on #{words}"))
      end
    )
    |> assert_has(status(), text: "#{email} is on #{words}.")
    |> click(
      occurrence(context.tomorrow, "Morning feed")
      |> details("Remove #{email} from #{words}")
      |> button("Remove #{email} from #{words}")
    )
    |> assert_has(status(), text: "#{email} is no longer on #{words}.")

    assert on(context, shift) == []
  end

  test "an occurrence that started has no button", context do
    start!(context, %{starts_on: Date.add(context.today, -7)})
    yesterday = Date.add(context.today, -1)
    monday = Date.add(yesterday, 1 - Date.day_of_week(yesterday))

    context.conn
    |> visit(~p"/o/#{context.organisation.short_name}/roster?#{[week: Date.to_iso8601(monday)]}")
    |> assert_has(occurrence(yesterday, "Morning feed"))
    |> refute_has(occurrence(yesterday, "Morning feed") |> button(~r/./))
    |> refute_has(occurrence(yesterday, "Morning feed") |> details(~r/./))
  end

  test "the page of the tasks and the first page link to it", context do
    org = context.organisation.short_name

    context.conn
    |> visit(~p"/o/#{org}/tasks")
    |> click(main() |> link("Roster"))
    |> assert_path(context.path)

    context.conn
    |> visit(~p"/o/#{org}")
    |> click(main() |> link("See the roster"))
    |> assert_path(context.path)
  end

  describe "the first page (ADR 0065)" do
    test "says to a person on a shift now which one, and leads to the tasks of it", context do
      # A shift from an hour ago to an hour ahead, so that it covers now.
      now = Accounts.local_time(context.organisation, DateTime.utc_now())
      from = DateTime.add(now, -3600)
      to = DateTime.add(now, 3600)

      shift =
        start!(context, %{
          starts_on: Date.add(context.today, -2),
          start_time: Time.truncate(%{DateTime.to_time(from) | second: 0}, :second),
          end_time: Time.truncate(%{DateTime.to_time(to) | second: 0}, :second)
        })

      # A sign-up of a shift that started, as it stands.
      Ash.Seed.seed!(
        Rescord.Rosters.Signup,
        %{shift_id: shift.id, day: DateTime.to_date(from), user_id: context.member.id},
        tenant: context.organisation
      )

      org = context.organisation.short_name

      context.member
      |> visit_as(~p"/o/#{org}")
      |> click(main() |> link(~r/^You are on Morning feed, /))
      |> assert_path(~p"/o/#{org}/tasks", query_params: %{who: "shift"})

      context.administrator
      |> visit_as(~p"/o/#{org}")
      |> refute_has(main() |> link(~r/^You are on /))
    end

    test "lists each shift of the next 7 days with too few people, with a link to its card",
         context do
      shift = start!(context, %{starts_on: context.tomorrow, ends_on: context.tomorrow})
      org = context.organisation.short_name
      attention = main() |> region("Needs attention")
      part = attention |> region(~r/^Shifts with too few people \d+$/)

      session = visit_as(context.member, ~p"/o/#{org}")
      assert_has(session, part |> item(~r/^Morning feed\b/), text: "Nobody yet")

      assert href(session, part |> link("Morning feed")) ==
               "/o/#{org}/roster?week=#{context.week}#occurrence-#{shift.id}-#{context.tomorrow}"

      {:ok, 1} =
        Rosters.sign_up(shift, context.tomorrow, 1,
          actor: context.member,
          tenant: context.organisation
        )

      {:ok, 1} = Rosters.sign_up(shift, context.tomorrow, 1, context.options)

      visit_as(context.member, ~p"/o/#{org}")
      |> refute_has(part)
    end
  end
end
