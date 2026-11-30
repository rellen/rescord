defmodule RescordWeb.TimelinePagesTest do
  @moduledoc """
  Holds the page of the timeline of a resident: each event in words, with
  its time in the organisation and its person, and the words of each kind
  of event. The page tests find what a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Journal, Locations, Residents}
  alias RescordWeb.TimelineWords

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, member} = member!(organisation, :member, root)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]
    fern = resident!(lists, options, %{name: "Fern", sex: :female})

    {:ok,
     root: root,
     organisation: organisation,
     member: member,
     options: options,
     fern: fern,
     east: Locations.add_location!(%{name: "East 1"}, actor: root, tenant: organisation),
     path: ~p"/o/#{organisation.short_name}/residents/#{fern.id}/timeline",
     conn: sign_in(context.conn, member)}
  end

  defp events, do: main() |> region("What happened")

  test "the page does not open for a user of another organisation, or with no sign-in", context do
    other = organisation!(context.root, "Other")
    {_, outsider} = member!(other, :administrator, context.root)

    build_conn() |> sign_in(outsider) |> visit(context.path) |> assert_path("/")
    build_conn() |> visit(context.path) |> assert_path("/")
  end

  test "the page goes to the residents when the resident of the address is not there", context do
    base = ~p"/o/#{context.organisation.short_name}/residents"

    for id <- [Ash.UUID.generate(), "not-an-id"] do
      context.conn |> visit(base <> "/#{id}/timeline") |> assert_path(base)
    end
  end

  test "the page says each event in words, the newest first, with its person", context do
    fern = {:resident, context.fern.id}
    Process.sleep(5)
    {:ok, _} = Locations.settle(fern, context.east.id, context.options)
    Process.sleep(5)

    Residents.form_group!(
      %{name: "The nursery", resident_ids: [context.fern.id]},
      context.options
    )

    Process.sleep(5)

    {:ok, absence} =
      Residents.start_absence(
        %{resident_id: context.fern.id, reason: "At the clinic"},
        actor: context.root,
        tenant: context.organisation
      )

    # An end has no person and no act: it joins an act of its second, so
    # it is a second apart here.
    Process.sleep(1_100)
    :ok = Residents.finish_absence(absence, context.options)
    Process.sleep(1_100)

    {:ok, _} =
      Journal.write_entry(
        %{resident_id: context.fern.id, kind: :behaviour, note: "Ate well"},
        context.options
      )

    session =
      context.conn
      |> visit(context.path)
      |> assert_has(main() |> heading(level: 1), text: "Timeline of Fern")

    # Each event has its time, its words and its person, the newest first.
    words = [
      "Behaviour. Ate well",
      "Came back",
      "Went away: At the clinic",
      "Joined the group The nursery",
      "Placed in East 1",
      "Arrival recorded: #{RescordWeb.ResidentWords.arrival(:surrender)}, on " <>
        RescordWeb.ResidentWords.date(Date.add(Date.utc_today(), -3)) <> " · got the name Fern"
    ]

    shown = names(session, events() |> item(nil))
    assert length(shown) == length(words)
    for {event, said} <- Enum.zip(shown, words), do: assert(event =~ said)

    # The member reads who made each change. An end has no person, and a
    # root user who is not a member is the operator (ADR 0105).
    member = to_string(context.member.email)
    assert text(session, events() |> item(~r/Placed in East 1/)) =~ ~r/East 1 #{member}$/
    assert text(session, events() |> item(~r/Came back/)) =~ ~r/Came back$/

    assert text(session, events() |> item(~r/Went away/)) =~
             ~r/At the clinic Rescord operator$/

    # The words of an event show no atom.
    refute Enum.any?(shown, &(&1 =~ "_"))

    session
    |> assert_has(main() |> link("The journal"))
    |> assert_has(navigation("Breadcrumb") |> link("Fern"))
  end

  test "the page has a heading for each day, and pages of whole days with a link to the older",
       context do
    today = Rescord.Accounts.today(context.organisation)

    for days <- [10, 5], second <- 1..60 do
      noon =
        Rescord.Accounts.local_instant(context.organisation, Date.add(today, -days), ~T[12:00:00])

      {:ok, _} =
        Journal.write_entry(
          %{
            resident_id: context.fern.id,
            kind: :general,
            note: "#{days} days ago, #{second}",
            happened_at: DateTime.add(noon, second)
          },
          context.options
        )
    end

    five = RescordWeb.ResidentWords.date(Date.add(today, -5))
    ten = RescordWeb.ResidentWords.date(Date.add(today, -10))

    context.conn
    |> visit(context.path)
    |> assert_has(events() |> heading(level: 3), text: "Today")
    |> assert_has(events() |> list("Today") |> item(~r/got the name Fern/))
    |> assert_has(events() |> list(five) |> item(~r/5 days ago, 60/))
    |> refute_has(events() |> heading(level: 3), text: ten)
    |> refute_has(events() |> link("Back to the newest"))
    |> click(events() |> link("Older events"))
    |> assert_path(context.path, query_params: %{to: Date.to_iso8601(Date.add(today, -10))})
    |> assert_has(events() |> list(ten) |> item(~r/10 days ago, 1 /))
    |> refute_has(events() |> link("Older events"))
    |> click(events() |> link("Back to the newest"))
    |> assert_has(events() |> list("Today"))

    # A day of the address that is no date is the newest page.
    context.conn
    |> visit(context.path <> "?to=yesterday")
    |> assert_has(events() |> list("Today"))
  end

  test "the filter is in the address: what, from and to, with an empty state that clears it",
       context do
    {:ok, _} = Locations.settle({:resident, context.fern.id}, context.east.id, context.options)

    {:ok, _} =
      Journal.write_entry(
        %{
          resident_id: context.fern.id,
          kind: :behaviour,
          note: "Ate well",
          happened_at: DateTime.add(DateTime.utc_now(), -20, :day)
        },
        context.options
      )

    today = Rescord.Accounts.today(context.organisation)
    filter = main() |> form("Filter the timeline")

    session =
      context.conn
      |> visit(context.path)
      |> select("What", option: "Housing")
      |> assert_path(context.path, query_params: %{what: "housing"})
      |> assert_has(events() |> item(~r/Placed in East 1/))
      |> refute_has(events() |> item(~r/Ate well/))
      |> select("What", option: "Journal")
      |> assert_has(events() |> item(~r/Ate well/))
      |> refute_has(events() |> item(~r/Placed in East 1/))
      |> fill_in("From", with: Date.to_iso8601(Date.add(today, -10)))
      |> assert_has(main(), text: "Nothing matches the filter.")
      |> refute_has(events())

    assert value(session, filter |> field("What")) == "Journal"

    session
    |> click(main() |> link("Clear the filter"))
    |> assert_path(context.path)
    |> assert_has(events() |> item(~r/Placed in East 1/))
    |> assert_has(events() |> item(~r/Ate well/))

    # A value that is not in the list is ignored.
    context.conn
    |> visit(context.path <> "?what=something&from=never")
    |> assert_has(events() |> item(~r/Ate well/))
  end

  test "the tasks are lines, and due and coming comes first on the newest page", context do
    hour = fn hours -> DateTime.add(DateTime.utc_now(), hours, :hour) end
    admin = [actor: context.root, tenant: context.organisation]

    plan = fn title, hours ->
      Rescord.Tasks.plan_task!(
        %{title: title, due_at: hour.(hours), resident_ids: [context.fern.id]},
        admin
      )
    end

    done = plan.("Weigh Fern", -3)
    {:ok, _} = Rescord.Tasks.complete_task(done, %{}, context.options)
    overdue = plan.("Clean the hutch", -2)
    plan.("Trim the claws", 30)

    coming = main() |> region("Due and coming")

    context.conn
    |> visit(context.path)
    |> assert_has(coming |> item(~r/Overdue Clean the hutch/))
    |> assert_has(coming |> item(~r/Coming Trim the claws/))
    |> assert_has(coming |> link("Clean the hutch"))
    |> assert_has(events() |> item(~r/The task Weigh Fern is done/))
    |> select("What", option: "Its own tasks only")
    |> assert_has(events() |> item(~r/The task Weigh Fern is done/))
    |> refute_has(events() |> item(~r/got the name Fern/))
    |> select("What", option: "Journal")
    |> refute_has(coming)
    |> click(main() |> link("Clear the filter"))
    |> click(coming |> link("Clean the hutch"))
    |> assert_path(~p"/o/#{context.organisation.short_name}/tasks/#{overdue.id}")
  end

  test "the newest page hears a change of another person", context do
    session = context.conn |> visit(context.path) |> refute_has(events() |> item(~r/Ate well/))

    {:ok, _} =
      Journal.write_entry(
        %{resident_id: context.fern.id, kind: :behaviour, note: "Ate well"},
        actor: context.root,
        tenant: context.organisation
      )

    # The page reads again at once in the tests (the wait is 0).
    Process.sleep(200)
    assert_has(session, events() |> item(~r/Ate well/))
  end

  test "the pages of the resident and of its journal link to the timeline", context do
    base = ~p"/o/#{context.organisation.short_name}/residents/#{context.fern.id}"

    assert context.conn |> visit(base) |> href(main() |> link("Open the timeline")) ==
             context.path

    assert context.conn |> visit(base <> "/journal") |> href(main() |> link("Timeline")) ==
             context.path
  end

  describe "the words of an event" do
    @names %{locations: %{"east" => "East 1"}, groups: %{"nursery" => "the group The nursery"}}

    defp words(subject, kind, record),
      do: TimelineWords.event(%{subject: subject, kind: kind, record: record}, @names)

    test "say what happened to a name, an arrival and a departure" do
      assert words(:name, :started, %{name: "Fern"}) == "Got the name Fern"
      assert words(:name, :changed, %{name: "Fernanda"}) == "The name changed to Fernanda"

      arrival = %{kind: :stray, arrived_on: ~D[2026-11-16]}
      assert words(:arrival, :started, arrival) == "Arrival recorded: Stray, on 16 November 2026"

      assert words(:arrival, :changed, arrival) ==
               "The arrival was corrected: Stray, on 16 November 2026"

      departure = %{kind: :transfer_out, departed_on: ~D[2026-11-16]}

      assert words(:departure, :started, departure) =~
               ~r/^Departure recorded: .+, on 16 November 2026$/

      assert words(:departure, :ended, departure) == "The departure was withdrawn"
    end

    test "say when a condition was resolved, and when it was opened again" do
      event = %{
        subject: :episode,
        kind: :resolved,
        condition: "Bumblefoot",
        record: %{ended_on: ~D[2026-11-16]}
      }

      assert TimelineWords.event(event, @names) ==
               "Bumblefoot was resolved. Its last day was 16 November 2026"

      assert TimelineWords.event(%{event | kind: :reopened}, @names) ==
               "Bumblefoot was opened again: it was not over"
    end

    test "say what happened to an absence, a placement and a group" do
      assert words(:absence, :started, %{reason: "At the clinic"}) == "Went away: At the clinic"
      assert words(:absence, :ended, %{reason: "At the clinic"}) == "Came back"

      assert words(:placement, :started, %{location_id: "east"}) == "Placed in East 1"
      assert words(:placement, :changed, %{location_id: "east"}) == "Moved to East 1"
      assert words(:placement, :ended, %{location_id: "east"}) == "Left East 1"

      assert words(:placement, :changed, %{location_id: "closed"}) ==
               "Moved to a location that is not here now"

      assert words(:group_member, :started, %{group_id: "nursery"}) ==
               "Joined the group The nursery"

      assert words(:group_member, :ended, %{group_id: "closed"}) ==
               "Left a group that is not here now"

      member = fn name -> %{resident: %{name: name}} end

      assert TimelineWords.group(%{name: "The nursery", members: []}) == "the group The nursery"

      assert TimelineWords.group(%{name: nil, members: [member.("Sage"), member.("Fern")]}) ==
               "the group of Fern and Sage"

      assert TimelineWords.group(%{name: nil, members: [member.(nil)]}) ==
               "the group of a resident with no name"

      assert TimelineWords.group(%{name: nil, members: []}) == "a group that has no members now"
    end

    test "are there for each subject of the timeline" do
      assert Enum.sort(TimelineWords.subjects()) == Enum.sort(Rescord.Timeline.subjects())
    end
  end
end
