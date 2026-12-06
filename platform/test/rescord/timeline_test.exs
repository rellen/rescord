defmodule Rescord.TimelineTest do
  @moduledoc """
  Holds the timeline of a resident (`docs/domain.md`, section 5.6, and
  ADR 0035): its journal entries together with the changes that Rescord
  recorded, the newest first, for a person who can read the resident.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Journal, Locations, Residents}

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    admin = [actor: administrator, tenant: organisation]
    options = [actor: member, tenant: organisation]

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     member: member,
     admin: admin,
     options: options,
     east: Locations.add_location!(%{name: "East 1"}, admin),
     west: Locations.add_location!(%{name: "West 1"}, admin),
     fern: resident!(lists, options, %{name: "Fern", sex: :female})}
  end

  # The events of the timeline, the oldest first, each as its subject and
  # its kind.
  defp events(context, options \\ nil) do
    {:ok, timeline} = Rescord.Timeline.events(context.fern.id, options || context.options)
    timeline |> Enum.reverse() |> Enum.map(&{&1.subject, &1.kind})
  end

  # Each write is at an instant of its own.
  defp pause, do: Process.sleep(5)

  test "a new resident has its name and its arrival, in that order", context do
    assert events(context) == [name: :started, arrival: :started]

    {:ok, [arrival, name]} = Rescord.Timeline.events(context.fern.id, context.options)
    assert name.record.name == "Fern"
    assert name.user_id == context.member.id
    assert arrival.record.kind == :surrender
  end

  test "has each change that Rescord recorded, with who made it", context do
    fern = {:resident, context.fern.id}
    pause()
    {:ok, _} = Locations.settle(fern, context.east.id, context.options)
    pause()
    {:ok, placement} = Locations.settle(fern, context.west.id, context.admin)
    pause()

    {:ok, absence} =
      Residents.start_absence(
        %{resident_id: context.fern.id, reason: "At the clinic"},
        context.options
      )

    pause()
    :ok = Residents.finish_absence(absence, context.options)
    pause()
    group = Residents.form_group!(%{resident_ids: [context.fern.id]}, context.options)
    pause()
    {:ok, %{members: [tie]}} = Residents.group_with_facts(group.id, context.options)
    :ok = Residents.leave_group(tie, context.options)
    pause()
    :ok = Locations.finish_placement(placement, context.options)
    pause()

    {:ok, departure} =
      Residents.record_departure(
        %{resident_id: context.fern.id, kind: :transfer_out, departed_on: Date.utc_today()},
        context.options
      )

    pause()
    :ok = Residents.withdraw_departure(departure, context.options)

    assert events(context) == [
             name: :started,
             arrival: :started,
             placement: :started,
             placement: :changed,
             absence: :started,
             absence: :ended,
             group_member: :started,
             group_member: :ended,
             placement: :ended,
             departure: :started,
             departure: :ended
           ]

    {:ok, timeline} = Rescord.Timeline.events(context.fern.id, context.options)
    by = fn subject, kind -> Enum.find(timeline, &(&1.subject == subject and &1.kind == kind)) end

    # A move names its location and the member who made it.
    assert by.(:placement, :started).record.location_id == context.east.id
    assert by.(:placement, :started).user_id == context.member.id
    assert by.(:placement, :changed).record.location_id == context.west.id
    assert by.(:placement, :changed).user_id == context.administrator.id
    assert by.(:placement, :ended).record.location_id == context.west.id

    assert by.(:absence, :started).record.reason == "At the clinic"
    assert by.(:group_member, :started).record.group_id == group.id
    # The versions do not say who ended a record.
    assert by.(:absence, :ended).user_id == nil
  end

  test "has the journal entries at the time that each thing happened", context do
    pause()
    {:ok, _} = Locations.settle({:resident, context.fern.id}, context.east.id, context.options)
    pause()

    {:ok, _} =
      Journal.write_entry(
        %{resident_id: context.fern.id, kind: :behaviour, note: "Ate well"},
        context.options
      )

    # An entry about a thing that happened an hour ago is before each change
    # that Rescord recorded now.
    {:ok, _} =
      Journal.write_entry(
        %{
          resident_id: context.fern.id,
          kind: :general,
          note: "Arrived in a carrier",
          happened_at: DateTime.add(DateTime.utc_now(), -1, :hour)
        },
        context.options
      )

    assert events(context) == [
             entry: :written,
             name: :started,
             arrival: :started,
             placement: :started,
             entry: :written
           ]

    {:ok, [newest | _] = timeline} = Rescord.Timeline.events(context.fern.id, context.options)
    assert newest.record.note == "Ate well"
    assert newest.user_id == context.member.id
    assert List.last(timeline).record.note == "Arrived in a carrier"
  end

  test "reads a window: the newest events before an instant, after one, of some subjects (issue 45)",
       context do
    fern = {:resident, context.fern.id}

    # Years of entries, and changes that Rescord recorded now.
    for days <- [3, 400, 800, 1200] do
      {:ok, _} =
        Journal.write_entry(
          %{
            resident_id: context.fern.id,
            kind: if(days == 400, do: :dose, else: :general),
            note: "#{days} days ago",
            happened_at: DateTime.add(DateTime.utc_now(), -days, :day)
          },
          context.options
        )
    end

    for location <- [context.east, context.west, context.east] do
      pause()
      {:ok, _} = Locations.settle(fern, location.id, context.options)
    end

    pause()

    {:ok, absence} =
      Residents.start_absence(
        %{resident_id: context.fern.id, reason: "At the clinic"},
        context.options
      )

    pause()
    :ok = Residents.finish_absence(absence, context.options)

    {:ok, all} = Rescord.Timeline.events(context.fern.id, context.options)
    assert length(all) == 11
    key = &Enum.map(&1, fn event -> {event.subject, event.kind, event.at} end)

    # For each instant, the newest 3 before it are those of the whole read.
    for event <- all, limit <- [1, 3] do
      {:ok, window} =
        Rescord.Timeline.events(
          context.fern.id,
          context.options ++ [before: event.at, limit: limit]
        )

      assert key.(window) ==
               all
               |> Enum.filter(&DateTime.before?(&1.at, event.at))
               |> Enum.take(limit)
               |> key.()
    end

    # After an instant, and only some subjects or kinds.
    since = DateTime.add(DateTime.utc_now(), -500, :day)
    {:ok, recent} = Rescord.Timeline.events(context.fern.id, context.options ++ [after: since])
    assert key.(recent) == key.(Enum.filter(all, &DateTime.after?(&1.at, since)))

    {:ok, moves} =
      Rescord.Timeline.events(context.fern.id, context.options ++ [only: [:placement]])

    assert Enum.map(moves, & &1.kind) == [:changed, :changed, :started]

    {:ok, [dose]} =
      Rescord.Timeline.events(
        context.fern.id,
        context.options ++ [only: [:entry], kinds: [:dose]]
      )

    assert dose.record.note == "400 days ago"
    assert is_binary(dose.correlation_id)
  end

  # Entries on a day of the organisation, `days` before today, at noon and a
  # second apart.
  defp entries!(context, days, count) do
    today = Rescord.Accounts.today(context.organisation)

    noon =
      Rescord.Accounts.local_instant(context.organisation, Date.add(today, -days), ~T[12:00:00])

    for second <- 1..count do
      {:ok, _} =
        Journal.write_entry(
          %{
            resident_id: context.fern.id,
            kind: :general,
            note: "Entry #{second}",
            happened_at: DateTime.add(noon, second)
          },
          context.options
        )
    end

    Date.add(today, -days)
  end

  defp page(context, options \\ []),
    do: Rescord.Timeline.page(context.fern.id, options ++ context.options)

  test "a page is whole days of about 100 events, and says where the next starts (issue 45)",
       context do
    ten = entries!(context, 10, 60)
    five = entries!(context, 5, 60)
    today = Rescord.Accounts.today(context.organisation)

    # The newest 100 end inside the 10th day, which the page drops.
    {:ok, %{days: days, next: ^ten}} = page(context)
    assert [{^today, [new_resident]}, {^five, fives}] = days

    assert {new_resident.head.subject, Enum.map(new_resident.parts, & &1.subject)} ==
             {:arrival, [:name]}

    assert length(fives) == 60

    {:ok, %{days: [{^ten, tens}], next: nil}} = page(context, to: ten)
    assert length(tens) == 60

    # A day of the address between two days starts at the older one.
    {:ok, %{days: [{^ten, _tens}], next: nil}} = page(context, to: Date.add(ten, 2))

    # From a day on, nothing older.
    {:ok, %{days: [{^five, _fives}], next: nil}} = page(context, to: five, from: Date.add(ten, 1))
  end

  test "a day of more than 100 events is a page of its own, read whole", context do
    thirty = entries!(context, 30, 1)
    twenty = entries!(context, 20, 101)

    {:ok, %{days: [{^twenty, events}], next: ^thirty}} = page(context, to: twenty)
    assert length(events) == 101
    assert hd(events).head.record.note == "Entry 101"
  end

  describe "tasks" do
    setup context do
      fern = {:resident, context.fern.id}
      {:ok, _} = Locations.settle(fern, context.east.id, context.options)

      group =
        Residents.form_group!(%{name: "Herd", resident_ids: [context.fern.id]}, context.options)

      hour = fn hours -> DateTime.add(DateTime.utc_now(), hours, :hour) end

      plan = fn title, hours, subjects ->
        Rescord.Tasks.plan_task!(
          Map.merge(%{title: title, due_at: hour.(hours)}, subjects),
          context.admin
        )
      end

      {:ok, group: group, hour: hour, plan: plan}
    end

    defp titles(events),
      do: for(event <- events, do: {event.record.title, event.kind, event.via && event.via.id})

    test "a task done or skipped is an event: its own, and those of its groups and its locations while it was there",
         context do
      own = context.plan.("Weigh Fern", 1, %{resident_ids: [context.fern.id]})
      herd = context.plan.("Feed the herd", 1, %{group_ids: [context.group.id]})
      old = context.plan.("Feed the herd long ago", -24 * 400, %{group_ids: [context.group.id]})
      east = context.plan.("Sweep East 1", 1, %{location_ids: [context.east.id]})
      west = context.plan.("Sweep West 1", 1, %{location_ids: [context.west.id]})

      for task <- [own, herd, old, west],
          do: {:ok, _} = Rescord.Tasks.complete_task(task, %{}, context.options)

      {:ok, _} = Rescord.Tasks.skip_task(east, %{skip_reason: "Wet floor"}, context.options)

      {:ok, events} = Rescord.Timeline.events(context.fern.id, context.options ++ [only: [:task]])

      assert Enum.sort(titles(events)) == [
               {"Feed the herd", :done, context.group.id},
               {"Sweep East 1", :skipped, context.east.id},
               {"Weigh Fern", :done, nil}
             ]

      assert Enum.all?(
               events,
               &(&1.user_id == context.member.id and is_binary(&1.correlation_id))
             )

      {:ok, own_only} =
        Rescord.Timeline.events(
          context.fern.id,
          context.options ++ [only: [:task], own_tasks: true]
        )

      assert titles(own_only) == [{"Weigh Fern", :done, nil}]
    end

    test "due and coming: the overdue, then the next 7 days, nearest first, its own first within 30",
         context do
      context.plan.("Overdue", -2, %{resident_ids: [context.fern.id]})
      context.plan.("Tomorrow", 24, %{resident_ids: [context.fern.id]})
      context.plan.("Herd in two days", 48, %{group_ids: [context.group.id]})
      context.plan.("Too far", 24 * 10, %{resident_ids: [context.fern.id]})
      context.plan.("Of another", 24, %{location_ids: [context.west.id]})

      {:ok, coming} = Rescord.Timeline.coming(context.fern.id, context.options)
      assert Enum.map(coming, & &1.task.title) == ["Overdue", "Tomorrow", "Herd in two days"]
      assert List.last(coming).via.id == context.group.id

      {:ok, own} = Rescord.Timeline.coming(context.fern.id, context.options ++ [own_tasks: true])
      assert Enum.map(own, & &1.task.title) == ["Overdue", "Tomorrow"]
    end
  end

  describe "lines" do
    # An event at a second, by a person, of an act.
    defp at(subject, second, user, act \\ nil, kind \\ :started) do
      %{
        subject: subject,
        kind: kind,
        at: DateTime.add(~U[2026-11-30 01:00:00.000000Z], second * 1_000_000 + 7, :microsecond),
        user_id: user,
        correlation_id: act,
        record: %{}
      }
    end

    defp shape(lines),
      do: for(line <- lines, do: {line.head.subject, Enum.map(line.parts, & &1.subject)})

    test "one line for each act, its head first in a fixed order, the newest first" do
      events = [
        at(:placement, 5, "kim", "leave", :ended),
        at(:departure, 5, "kim", "leave"),
        at(:entry, 3, "kim", "dose"),
        at(:name, 1, "sam", "new"),
        at(:arrival, 1, "sam", "new")
      ]

      assert shape(Rescord.Timeline.lines(events)) == [
               departure: [:placement],
               entry: [],
               arrival: [:name]
             ]

      [line | _rest] = Rescord.Timeline.lines(events)
      assert line.user_id == "kim"
    end

    test "an event with no id joins an act of its second by its person, and an end any act of its second" do
      events = [
        at(:placement, 9, nil, nil, :ended),
        at(:departure, 9, "kim"),
        at(:group_member, 9, "sam"),
        at(:name, 1, "sam"),
        at(:arrival, 1, "sam", "new"),
        at(:absence, 1, "kim")
      ]

      assert shape(Rescord.Timeline.lines(events)) == [
               departure: [:placement],
               group_member: [],
               absence: [],
               arrival: [:name]
             ]
    end
  end

  test "has a new name as a change", context do
    pause()
    {:ok, _} = Residents.revise_resident(context.fern, %{name: "Fernanda"}, context.options)

    {:ok, [renamed | _]} = Rescord.Timeline.events(context.fern.id, context.options)
    assert {renamed.subject, renamed.kind, renamed.record.name} == {:name, :changed, "Fernanda"}
  end

  test "does not have the changes of another resident", context do
    other =
      Residents.register_resident!(
        %{
          name: "Sage",
          species_id: context.fern.species_id,
          sex: :female,
          arrival_kind: :stray,
          arrived_on: Date.utc_today()
        },
        context.options
      )

    {:ok, _} = Locations.settle({:resident, other.id}, context.east.id, context.options)

    assert events(context) == [name: :started, arrival: :started]
  end

  test "is empty for a user of another organisation, and for nobody", context do
    other = organisation!(context.root, "Other")
    {_, outsider} = member!(other, :administrator, context.root)

    # The resident has a change of each domain to read.
    {:ok, _} = Locations.settle({:resident, context.fern.id}, context.east.id, context.options)
    assert [%{subject: :placement}] = Locations.changes(context.fern.id, context.options)
    assert [_name, _arrival] = Residents.changes(context.fern.id, context.options)

    for actor <- [outsider, nil] do
      options = [actor: actor, tenant: context.organisation]

      assert {:ok, []} = Rescord.Timeline.events(context.fern.id, options)
      assert Residents.changes(context.fern.id, options) == []
      assert Locations.changes(context.fern.id, options) == []
    end

    # A root user reads it.
    assert events(context, actor: context.root, tenant: context.organisation) ==
             [name: :started, arrival: :started, placement: :started]
  end
end
