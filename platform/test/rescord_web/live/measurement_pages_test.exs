defmodule RescordWeb.MeasurementPagesTest do
  @moduledoc """
  Holds the pages of the measurements over time (ADR 0080): the page of a
  resident with a card, a chart and a table for each kind, the page of a
  group, and the newest values on the page of a resident. The tests find
  what a person finds (ADR 0107); what a chart draws is read inside its
  figure.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest,
    only: [form: 3, render_async: 1, render_click: 3, render_submit: 2, render_submit: 3]

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Journal, Residents}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]
    biscuit = resident!(lists, options)

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     member: member,
     lists: lists,
     options: options,
     biscuit: biscuit,
     base: ~p"/o/#{organisation.short_name}",
     path: ~p"/o/#{organisation.short_name}/residents/#{biscuit.id}/measurements",
     conn: sign_in(context.conn, member)}
  end

  # The page after a measurement of a kind: the form is open again with
  # that kind (ADR 0111).
  defp again(context, kind),
    do: context.path <> "?again=#{Map.fetch!(context.lists.measure_kind, kind)}"

  # Records a measurement of a resident some days ago, at 08:30 of the
  # organisation on that day.
  defp measure!(context, resident, kind, value, unit, days_ago, extra \\ %{}) do
    day = Date.add(Accounts.today(context.organisation), -days_ago)
    at = Accounts.local_instant(context.organisation, day, ~T[08:30:00])

    %{
      resident_id: resident.id,
      kind: :measurement,
      measure_kind_id: Map.fetch!(context.lists.measure_kind, kind),
      value: value,
      unit_id: unit && Map.fetch!(context.lists.unit, unit),
      happened_at: at
    }
    |> Map.merge(extra)
    |> Journal.write_entry!(context.options)
  end

  defp date(context, days_ago) do
    RescordWeb.ResidentWords.date(Date.add(Accounts.today(context.organisation), -days_ago))
  end

  defp weights!(context) do
    for {value, days_ago} <- [{"690", 23}, {"672", 19}, {"760", 14}, {"870", 7}, {"915", 0}] do
      # The newest one is of this instant, and not of 08:30, which can be after now.
      extra = if days_ago == 0, do: %{happened_at: nil}, else: %{}
      measure!(context, context.biscuit, :weight, value, :g, days_ago, extra)
    end
  end

  # The pages read with async assigns, after the first render.
  defp open(conn, path), do: conn |> visit(path) |> loaded()
  defp loaded(session), do: unwrap(session, &render_async/1)

  defp card(kind), do: main() |> article(kind)
  defp chart(kind), do: card(kind) |> image(~r/^#{kind} of /)
  defp row_of(kind, words), do: card(kind) |> row(~r/^#{Regex.escape(words)}\b/)
  defp ranges, do: main() |> navigation("Time range")
  defp record, do: main() |> details("Record a measurement")
  defp picked(kind), do: card(kind) |> status()

  # What a part of the page holds that no role names: the value in bold of
  # a card or a tile, the mark of a change, the sparkline beside a value.
  defp inside(session, part, css),
    do: session |> one(part) |> LazyHTML.query(css) |> Enum.map(&LazyHTML.text/1)

  defp assert_inside(session, part, css, words \\ "") do
    found = inside(session, part, css)

    assert Enum.any?(found, &(&1 =~ words)),
           "no #{css} with #{inspect(words)} in #{inspect(found)}"

    session
  end

  defp refute_inside(session, part, css) do
    assert inside(session, part, css) == []
    session
  end

  # The newest value of a card, which is its figure, and the change of it.
  defp assert_newest(session, kind, words),
    do: assert_inside(session, card(kind), "[data-figure] strong", words)

  defp assert_change(session, part, direction, words),
    do: assert_inside(session, part, "[data-change=#{direction}]", words)

  defp refute_change(session, part), do: refute_inside(session, part, "[data-change]")

  # The words of each option of a select.
  defp options_of(session, locator),
    do: session |> one(locator) |> LazyHTML.query("option") |> Enum.map(&visible_text/1)

  defp current(session, locator), do: attribute(session, locator, "aria-current") == "true"

  test "the pages do not open for a user of another organisation, or with no sign-in", context do
    other = organisation!(context.root, "Other")
    {_, outsider} = member!(other, :administrator, context.root)
    group = Residents.form_group!(%{resident_ids: [context.biscuit.id]}, context.options)
    group_path = "#{context.base}/groups/#{group.id}/measurements"

    for path <- [context.path, group_path] do
      build_conn() |> sign_in(outsider) |> visit(path) |> assert_path("/")
      build_conn() |> visit(path) |> refute_path(path)
    end

    context.conn
    |> visit("#{context.base}/residents/#{Ash.UUID.generate()}/measurements")
    |> assert_path("#{context.base}/residents")

    context.conn
    |> visit("#{context.base}/groups/#{Ash.UUID.generate()}/measurements")
    |> assert_path("#{context.base}/groups")
  end

  describe "the measurements of a resident" do
    test "with none, the page says so and offers the form", context do
      context.conn
      |> open(context.path)
      |> assert_has(main() |> heading(level: 1), text: "Measurements of Biscuit")
      |> assert_has(main(), text: "No measurement yet. Record the first one with the form above.")
      |> assert_has(record() |> field("What was measured"))
      |> refute_has(ranges())
      |> refute_has(main() |> article(~r/./))
    end

    test "has a card for each kind, with the newest value and its change", context do
      weights!(context)
      measure!(context, context.biscuit, :temperature, "38.5", nil, 2)

      session =
        context.conn
        |> open(context.path)
        |> assert_newest("Weight", "915 g")
        |> assert_change(card("Weight"), "up", "45 g more than on #{date(context, 7)}")
        # One measurement is no chart, and has no change.
        |> assert_newest("Temperature", "38.5")
        |> refute_change(card("Temperature"))
        |> refute_has(card("Temperature") |> figure(nil))
        |> assert_has(card("Temperature"), text: "A chart starts with the second one")

      # The cards are in the order of the names of the kinds.
      assert names(session, main() |> article(~r/./) |> heading(level: 2)) == [
               "Temperature",
               "Weight"
             ]
    end

    test "has a chart that is an image with a name and words that say what it shows", context do
      weights!(context)

      session =
        context.conn
        |> open(context.path)
        |> assert_has(card("Weight") |> image("Weight of Biscuit, in g"))

      assert description(session, chart("Weight")) ==
               "5 measurements from #{date(context, 23)} to #{date(context, 0)}. " <>
                 "The lowest is 672 g, on #{date(context, 19)}. " <>
                 "The highest is 915 g, on #{date(context, 0)}. The newest is 915 g."

      figure = one(session, card("Weight") |> figure(nil))
      assert figure |> LazyHTML.query("div > svg > g > circle") |> Enum.count() == 5
      assert figure |> LazyHTML.query("div > p") |> LazyHTML.text() =~ date(context, 23)
    end

    test "has each value of a chart in a table, with its change and a link to its entry",
         context do
      [first | _rest] = weights!(context)
      measure!(context, context.biscuit, :weight, "740", :g, 16, %{note: "After a meal"})
      oldest = row_of("Weight", date(context, 23))

      session =
        context.conn
        |> open(context.path)
        |> assert_has(card("Weight") |> details("The 6 measurements as a table"))
        |> assert_has(oldest, text: "690 g")
        # The first measurement has no change: the cell is empty, so the card
        # of a phone leaves it out.
        |> refute_change(oldest)
        |> within(oldest, &assert_has(&1, "td[data-label=Change]:empty"))
        |> assert_change(row_of("Weight", date(context, 19)), "down", "18 g less")
        |> assert_change(row_of("Weight", date(context, 14)), "up", "20 g more")
        |> assert_change(row_of("Weight", date(context, 16)), "up", "68 g more")
        |> assert_has(row_of("Weight", date(context, 16)), text: "After a meal")

      assert href(session, oldest |> link(date(context, 23))) ==
               "#{context.base}/residents/#{context.biscuit.id}/journal?entry=#{first.id}"

      # The newest row is the first, below the row of the names of the columns.
      assert [heads, newest | _rest] = names(session, card("Weight") |> row(~r/./))
      assert heads == "When Value Change Note"
      assert newest =~ "915 g"
    end

    test "shows a measurement in another unit in the unit of the newest one", context do
      measure!(context, context.biscuit, :weight, "0.61", :kg, 5)
      measure!(context, context.biscuit, :weight, "690", :g, 1)

      context.conn
      |> open(context.path)
      |> assert_change(card("Weight"), "up", "80 g more than on")
      |> assert_has(row_of("Weight", date(context, 5)), text: "610 g recorded as 0.61 kg")
    end

    test "says which measurements are not in the chart, and has them in the table", context do
      measure!(context, context.biscuit, :weight, "2", :bag, 6)
      measure!(context, context.biscuit, :weight, "85", :g, 5)
      measure!(context, context.biscuit, :weight, "110", :g, 1)

      session =
        context.conn
        |> open(context.path)
        |> assert_has(card("Weight"), text: "One measurement is not in the chart")
        |> assert_has(card("Weight") |> details("The 3 measurements as a table"))
        |> assert_has(row_of("Weight", date(context, 6)), text: "2 bag Not in the chart")

      # The chart has the two points in grams.
      assert description(session, chart("Weight")) =~ "2 measurements from"
    end

    test "writes two measurements of one day with their times", context do
      day = Date.add(Accounts.today(context.organisation), -1)

      for {time, value} <- [{~T[08:05:00], "39.4"}, {~T[17:40:00], "39.7"}] do
        measure!(context, context.biscuit, :temperature, value, nil, 1, %{
          happened_at: Accounts.local_instant(context.organisation, day, time)
        })
      end

      context.conn
      |> open(context.path)
      |> assert_inside(
        card("Temperature"),
        "[data-figure]",
        "#{date(context, 1)}, #{RescordWeb.Locale.time(~T[17:40:00])}"
      )
      |> assert_change(
        card("Temperature"),
        "up",
        "0.3 more than on #{date(context, 1)}, #{RescordWeb.Locale.time(~T[08:05:00])}"
      )
    end
  end

  describe "the time range" do
    setup context do
      weights!(context)
      measure!(context, context.biscuit, :weight, "400", :g, 200)
      measure!(context, context.biscuit, :temperature, "38.5", nil, 120)
      :ok
    end

    test "is each measurement at first, and the address holds another choice", context do
      session = open(context.conn, context.path)

      assert current(session, ranges() |> link("All"))
      assert description(session, chart("Weight")) =~ "6 measurements from #{date(context, 200)}"

      session = click(session, ranges() |> link("30 days"))
      assert_path(session, context.path, query_params: %{range: "30"})
      assert description(session, chart("Weight")) =~ "5 measurements from #{date(context, 23)}"
      assert current(session, ranges() |> link("30 days"))
      refute current(session, ranges() |> link("All"))
    end

    test "keeps the newest value of a kind with no measurement in the range", context do
      context.conn
      |> open(context.path <> "?range=90")
      |> assert_newest("Temperature", "38.5")
      |> assert_has(card("Temperature"), text: "No measurement in this time.")
      |> refute_has(card("Temperature") |> figure(nil))
      |> refute_has(card("Temperature") |> details(~r/./))
    end

    test "keeps the change of the first point of the range from the point before it", context do
      # 690 g is the first of the range, and 400 g came before it.
      context.conn
      |> open(context.path <> "?range=30")
      |> assert_change(row_of("Weight", date(context, 23)), "up", "290 g more")
    end

    test "is each measurement for a range that the page does not know", context do
      session = open(context.conn, context.path <> "?range=7000")

      assert current(session, ranges() |> link("All"))
      assert description(session, chart("Weight")) =~ "6 measurements"
    end
  end

  describe "a point of a chart" do
    # A point of the chart is a button of the pointer, which the table
    # stands in for on a keyboard (ADR 0080).
    defp press(session, point),
      do: unwrap(session, &render_click(&1, "pick", %{"point" => point.id}))

    test "that a person presses is written in words, and a second press lets it go", context do
      [_first, second | _rest] = weights!(context)
      kind = context.lists.measure_kind.weight

      session =
        context.conn
        |> open(context.path)
        |> refute_has(picked("Weight"))
        |> unwrap(fn view ->
          view
          |> Phoenix.LiveViewTest.element("#chart-#{kind} g[phx-value-point='#{second.id}']")
          |> Phoenix.LiveViewTest.render_click()
        end)
        |> assert_inside(picked("Weight"), "strong", "672 g")
        |> assert_has(picked("Weight"), text: "on #{date(context, 19)}")
        |> assert_has(picked("Weight"), text: "18 g less than on #{date(context, 23)}")

      assert href(session, picked("Weight") |> link("Open the entry")) ==
               "#{context.base}/residents/#{context.biscuit.id}/journal?entry=#{second.id}"

      # The chart and the table mark the point.
      figure = one(session, card("Weight") |> figure(nil))

      assert figure
             |> LazyHTML.query("g[data-selected][phx-value-point='#{second.id}']")
             |> Enum.count() == 1

      assert current(session, row_of("Weight", date(context, 19)))

      session
      |> press(second)
      |> refute_has(picked("Weight"))
      |> refute_inside(main(), "[data-selected]")
    end

    test "that is not on the page changes nothing", context do
      weights!(context)
      session = open(context.conn, context.path)

      for params <- [
            %{"point" => Ash.UUID.generate()},
            %{"point" => %{"a" => "map"}},
            %{"other" => "field"},
            %{}
          ] do
        session
        |> unwrap(&render_click(&1, "pick", params))
        |> refute_has(picked("Weight"))
      end
    end

    test "is let go when the time range changes", context do
      [first | _rest] = weights!(context)

      context.conn
      |> open(context.path)
      |> press(first)
      |> assert_has(picked("Weight"))
      |> click(ranges() |> link("90 days"))
      |> refute_has(picked("Weight"))
    end
  end

  describe "the form that records a measurement" do
    test "is open again after a measurement, with its kind, and the value takes the focus",
         context do
      session = open(context.conn, context.path)
      refute open?(session, record())
      assert attribute(session, record() |> field("Value"), "autofocus") == nil

      session = open(context.conn, again(context, :weight))
      assert open?(session, record())
      assert value(session, record() |> field("What was measured")) == "Weight"
      assert attribute(session, record() |> field("Value"), "autofocus") != nil
    end

    test "is closed for a kind that is not of the page", context do
      session = open(context.conn, context.path <> "?again=no-such-kind")
      refute open?(session, record())
    end

    test "writes a journal entry, and the page shows the new value", context do
      context.conn
      |> open(context.path)
      |> select("What was measured", option: "Weight")
      |> fill_in("Value", with: "1095")
      |> select("Unit", option: "g")
      |> fill_in("Note", with: "Before breakfast")
      |> click_button("Record the measurement")
      |> loaded()
      |> assert_path(context.path, query_params: %{again: context.lists.measure_kind.weight})
      |> assert_has(status(), text: "The measurement is recorded.")
      |> assert_newest("Weight", "1,095 g")

      {:ok, [entry]} = Journal.entries(context.biscuit.id, context.options)
      assert entry.kind == :measurement
      assert entry.note == "Before breakfast"
      assert entry.author_id == context.member.id
      assert Decimal.equal?(entry.measurement.value, 1095)
      assert entry.measurement.unit_id == context.lists.unit.g
    end

    test "records at the time that the member gives, in the zone of the organisation", context do
      day = Date.add(Accounts.today(context.organisation), -3)
      temperature = context.lists.measure_kind.temperature

      context.conn
      |> open(context.path <> "?range=30")
      |> select("What was measured", option: "Temperature")
      |> fill_in("Value", with: "38.5")
      |> fill_in("When it was measured, if not now", with: "#{Date.to_iso8601(day)}T07:15")
      |> click_button("Record the measurement")
      |> loaded()
      # The page keeps its time range.
      |> assert_path(context.path, query_params: %{again: temperature, range: "30"})
      |> assert_inside(card("Temperature"), "[data-figure]", date(context, 3))

      {:ok, [entry]} = Journal.entries(context.biscuit.id, context.options)

      assert DateTime.compare(
               entry.happened_at,
               Accounts.local_instant(context.organisation, day, ~T[07:15:00])
             ) == :eq
    end

    test "offers the units of the kind, with the unit of the newest measurement chosen",
         context do
      lists = context.lists

      Rescord.Lists.set_units(lists.measure_kind.weight, [lists.unit.g, lists.unit.kg],
        actor: context.administrator,
        tenant: context.organisation
      )

      measure!(context, context.biscuit, :weight, "0.61", :kg, 2)
      unit = record() |> field("Unit")

      # No kind yet: each unit of the organisation.
      session = open(context.conn, context.path)
      assert "bag" in options_of(session, unit)

      session = select(session, "What was measured", option: "Weight")
      refute "bag" in options_of(session, unit)
      assert value(session, unit) == "kg"

      # The person chooses another unit, and the form keeps it while they type.
      session = session |> select("Unit", option: "g") |> fill_in("Value", with: "7")
      assert value(session, unit) == "g"
    end

    test "says what the journal refused, and keeps what the person typed", context do
      lists = context.lists

      Rescord.Lists.set_units(lists.measure_kind.weight, [lists.unit.g],
        actor: context.administrator,
        tenant: context.organisation
      )

      # A unit that the kind does not accept: the browser offers only grams,
      # so this is a request that a person wrote by hand.
      session =
        context.conn
        |> open(context.path)
        |> unwrap(
          &render_submit(&1, "record", %{
            "measurement" => %{
              "measure_kind_id" => lists.measure_kind.weight,
              "value" => "12",
              "unit_id" => lists.unit.bag
            }
          })
        )
        |> assert_has(main() |> alert())

      assert value(session, record() |> field("Value")) == "12"
      assert {:ok, []} = Journal.entries(context.biscuit.id, context.options)

      # A time after now.
      session
      |> select("What was measured", option: "Weight")
      |> fill_in("Value", with: "12")
      |> fill_in("When it was measured, if not now", with: "2999-01-01T08:00")
      |> click_button("Record the measurement")
      |> assert_has(main() |> alert(), text: "The time cannot be after now")
      # A request with a shape that the page does not know changes nothing.
      |> unwrap(fn view ->
        for params <- [
              %{"measurement" => "text"},
              %{"measurement" => %{"value" => %{"a" => 1}}},
              %{}
            ] do
          render_submit(view, "record", params)
        end

        Phoenix.LiveViewTest.render(view)
      end)

      assert {:ok, []} = Journal.entries(context.biscuit.id, context.options)
    end

    test "is not there for a role that cannot write to the journal", context do
      weights!(context)

      {:ok, reader_role} =
        Accounts.define_role(%{name: "Reader", powers: []},
          actor: context.administrator,
          tenant: context.organisation
        )

      {reader_member, reader} = member!(context.organisation, :member, context.administrator)

      {:ok, _member} =
        Accounts.set_member_role(reader_member, reader_role.id,
          actor: context.administrator,
          tenant: context.organisation
        )

      build_conn()
      |> sign_in(reader)
      |> open(context.path)
      |> assert_newest("Weight", "915 g")
      |> refute_has(record())
      # The action refuses a request that the reader writes by hand.
      |> unwrap(
        &render_submit(&1, "record", %{
          "measurement" => %{
            "measure_kind_id" => context.lists.measure_kind.weight,
            "value" => "1"
          }
        })
      )

      {:ok, entries} = Journal.entries(context.biscuit.id, context.options)
      assert length(entries) == 5
    end
  end

  describe "a kind with a standard unit (ADR 0094)" do
    defp standard!(context, unit) do
      {:ok, _} =
        Rescord.Lists.set_standard_unit(
          context.lists.measure_kind.weight,
          unit && Map.fetch!(context.lists.unit, unit),
          actor: context.administrator,
          tenant: context.organisation
        )
    end

    test "has its card, its chart and its table in that unit, whatever was recorded last",
         context do
      measure!(context, context.biscuit, :weight, "690", :g, 5)
      measure!(context, context.biscuit, :weight, "0.76", :kg, 1)
      standard!(context, :g)

      context.conn
      |> open(context.path)
      |> assert_newest("Weight", "760 g")
      |> assert_change(card("Weight"), "up", "70 g more than on")
      |> assert_has(card("Weight") |> image("Weight of Biscuit, in g"))
      |> assert_has(row_of("Weight", date(context, 1)), text: "760 g recorded as 0.76 kg")

      # Another standard unit changes the page, and no record.
      standard!(context, :kg)

      context.conn
      |> open(context.path)
      |> assert_newest("Weight", "0.76 kg")
      |> assert_has(card("Weight") |> image("Weight of Biscuit, in kg"))
      |> assert_has(row_of("Weight", date(context, 5)), text: "recorded as 690 g")
    end

    test "has the standard unit chosen in the form, and no choice of no unit", context do
      unit = record() |> field("Unit")

      # The newest measurement is in kg: the form chooses the standard unit.
      measure!(context, context.biscuit, :weight, "0.61", :kg, 2)
      standard!(context, :g)

      session = open(context.conn, context.path)
      assert "No unit" in options_of(session, unit)

      session = select(session, "What was measured", option: "Weight")
      assert value(session, unit) == "g"
      assert attribute(session, unit, "required") != nil
      assert "kg" in options_of(session, unit)
      refute "bag" in options_of(session, unit)
      refute "No unit" in options_of(session, unit)

      # A kind with no standard unit has each unit, and no unit.
      session = select(session, "What was measured", option: "Temperature")
      assert "bag" in options_of(session, unit)
      assert "No unit" in options_of(session, unit)
      assert attribute(session, unit, "required") == nil
    end

    test "with a retired standard unit still needs a unit, and offers the others", context do
      admin = [actor: context.administrator, tenant: context.organisation]
      unit = record() |> field("Unit")
      standard!(context, :g)
      {:ok, _} = Rescord.Lists.retire_value(:unit, context.lists.unit.g, admin)

      session =
        context.conn
        |> open(context.path)
        |> select("What was measured", option: "Weight")

      assert attribute(session, unit, "required") != nil
      assert options_of(session, unit) == ["kg"]
    end

    test "gives the last value of the kind under Value, and the typed value in the standard unit",
         context do
      typed = record() |> field("Value")
      measure!(context, context.biscuit, :weight, "610", :g, 3)
      standard!(context, :g)

      session = open(context.conn, context.path)
      assert description(session, typed) == ""

      session = select(session, "What was measured", option: "Weight")
      assert description(session, typed) == "Last: 610 g, 3 days ago."

      session =
        session
        |> fill_in("Value", with: "4.2")
        |> select("Unit", option: "kg")

      assert description(session, typed) == "Last: 610 g, 3 days ago. 4.2 kg is 4,200 g."

      # Nothing is filled in, and the standard unit needs no second line.
      assert value(session, typed) == "4.2"
      session = select(session, "Unit", option: "g")
      assert description(session, typed) == "Last: 610 g, 3 days ago."

      # A kind that the resident has no measurement of has no hint.
      session = select(session, "What was measured", option: "Temperature")
      assert description(session, typed) == ""
    end

    test "records another unit of the same sort as the person typed it", context do
      standard!(context, :g)

      context.conn
      |> open(context.path)
      |> select("What was measured", option: "Weight")
      |> fill_in("Value", with: "1.095")
      |> select("Unit", option: "kg")
      |> click_button("Record the measurement")
      |> loaded()
      |> assert_newest("Weight", "1,095 g")

      {:ok, [entry]} = Journal.entries(context.biscuit.id, context.options)
      assert Decimal.equal?(entry.measurement.value, Decimal.new("1.095"))
      assert entry.measurement.unit_id == context.lists.unit.kg
    end

    test "says why the journal refused a unit that the form did not offer", context do
      lists = context.lists
      standard!(context, :g)
      unit = record() |> field("Unit")

      session =
        context.conn
        |> open(context.path)
        |> unwrap(
          &render_submit(&1, "record", %{
            "measurement" => %{
              "measure_kind_id" => lists.measure_kind.weight,
              "value" => "2",
              "unit_id" => lists.unit.bag
            }
          })
        )
        |> assert_has(main() |> alert(),
          text: "Unit is not a unit that Rescord converts to g, the unit of this kind"
        )

      # The field says it too, and a screen reader hears it there (ADR 0111).
      assert attribute(session, unit, "aria-invalid") == "true"
      assert description(session, unit) =~ "Unit is not a unit that Rescord converts"
      assert {:ok, []} = Journal.entries(context.biscuit.id, context.options)
    end

    test "puts each member of a group in that unit", context do
      crumpet = resident!(context.lists, context.options, %{name: "Crumpet"})

      group =
        Residents.form_group!(
          %{name: "The spring litter", resident_ids: [context.biscuit.id, crumpet.id]},
          context.options
        )

      measure!(context, context.biscuit, :weight, "0.915", :kg, 1)
      measure!(context, crumpet, :weight, "1095", :g, 2)
      standard!(context, :g)
      tiles = main() |> list("Each resident")

      context.conn
      |> open("#{context.base}/groups/#{group.id}/measurements")
      |> assert_has(tiles |> item(~r/^Biscuit\b/), text: "915 g")
      |> assert_has(tiles |> item(~r/^Crumpet\b/), text: "1,095 g")
      |> assert_has(main(), text: "Weight in g.")
    end
  end

  describe "the page of a resident" do
    defp newest(kind), do: main() |> region("Journal") |> definition(kind)

    test "has the newest value of each kind with a sparkline, and a link to the measurements",
         context do
      weights!(context)
      measure!(context, context.biscuit, :temperature, "38.5", nil, 2)

      session =
        context.conn
        |> open("#{context.base}/residents/#{context.biscuit.id}")
        |> assert_has(newest("Weight"), text: "915 g, #{date(context, 0)}")
        |> assert_change(newest("Weight"), "up", "45 g more")
        |> assert_inside(newest("Weight"), "svg[data-chart=spark][aria-hidden=true]")
        # One measurement has no line and no change.
        |> assert_has(newest("Temperature"), text: "38.5, #{date(context, 2)}")
        |> refute_inside(newest("Temperature"), "svg[data-chart=spark]")
        |> refute_change(newest("Temperature"))

      assert href(session, main() |> region("Journal") |> link("Measurements")) == context.path
    end

    test "with no measurement says so, and links to the page to record one", context do
      session =
        context.conn
        |> open("#{context.base}/residents/#{context.biscuit.id}")
        |> assert_has(main() |> region("Journal"), text: "No measurement yet.")

      assert href(session, main() |> region("Journal") |> link("Measurements")) == context.path
    end
  end

  describe "the measurements of a group" do
    setup context do
      pig = fn name -> resident!(context.lists, context.options, %{name: name}) end
      crumpet = pig.("Crumpet")
      scone = pig.("Scone")
      anzac = pig.("Anzac")

      group =
        Residents.form_group!(
          %{
            name: "The spring litter",
            resident_ids: [context.biscuit.id, crumpet.id, scone.id, anzac.id]
          },
          context.options
        )

      {:ok,
       crumpet: crumpet,
       scone: scone,
       anzac: anzac,
       group: group,
       group_path: "#{context.base}/groups/#{group.id}/measurements"}
    end

    defp litter_weights!(context) do
      for {resident, values, unit} <- [
            {context.biscuit, ~w(690 760 915), :g},
            {context.crumpet, ~w(0.765 0.89 1.095), :kg},
            {context.scone, ~w(700 850 930), :g}
          ],
          {value, days_ago} <- Enum.zip(values, [14, 7, 1]) do
        measure!(context, resident, :weight, value, unit, days_ago)
      end
    end

    defp tiles, do: main() |> list("Each resident")
    defp tile(name), do: tiles() |> item(~r/^#{name}\b/)
    defp group_record, do: main() |> details("Record for the group")
    defp row_for(name), do: group_record() |> group(name)

    defp assert_scale(session, words),
      do: within(session, main(), &assert_has(&1, "p", text: words))

    test "has a link on the page of the group", context do
      session = open(context.conn, "#{context.base}/groups/#{context.group.id}")
      assert href(session, main() |> link("Measurements")) == context.group_path
    end

    test "with no measurement says so", context do
      context.conn
      |> open(context.group_path)
      |> assert_has(main() |> heading(level: 1), text: "Measurements of The spring litter")
      |> assert_has(main(), text: "No resident in the group has a measurement yet.")
      |> refute_has(tiles())
      |> refute_has(ranges())
    end

    test "has a tile for each member, with its newest value and its change", context do
      litter_weights!(context)
      session = open(context.conn, context.group_path)

      # The members are in the order of their names.
      assert session |> names(tiles() |> item(~r/./)) |> Enum.map(&hd(String.split(&1))) ==
               ["Anzac", "Biscuit", "Crumpet", "Scone"]

      session
      |> assert_inside(tile("Biscuit"), "strong", "915 g")
      |> assert_change(tile("Biscuit"), "up", "155 g more")
      |> assert_inside(tile("Biscuit"), "svg[data-chart=spark][aria-hidden=true]")
      # A member with no measurement of the kind has a tile that says so.
      |> assert_has(tile("Anzac"), text: "No measurement")
      |> refute_inside(tile("Anzac"), "svg")

      assert href(session, tile("Biscuit") |> link("Biscuit")) ==
               "#{context.base}/residents/#{context.biscuit.id}/measurements?range=all"
    end

    test "puts each member in one unit and on one scale, and says the scale", context do
      litter_weights!(context)

      # Crumpet was weighed in kg, and the newest measurement of the group is in g.
      session =
        context.conn
        |> open(context.group_path)
        |> assert_inside(tile("Crumpet"), "strong", "1,095 g")
        |> assert_change(tile("Crumpet"), "up", "205 g more")
        |> assert_scale(
          "Weight in g. Each chart is from 600 g to 1,100 g, and from #{date(context, 14)} to #{date(context, 1)}."
        )

      # The line of a member is in front of the lines of the two others.
      drawn = one(session, tile("Crumpet"))
      assert drawn |> LazyHTML.query("[data-kind=context]") |> Enum.count() == 2
      assert drawn |> LazyHTML.query("[data-kind=line]") |> Enum.count() == 1
    end

    test "has a member in a unit that does not convert with its value and no chart", context do
      litter_weights!(context)
      measure!(context, context.anzac, :weight, "3", :bag, 2)

      session =
        context.conn
        |> open(context.group_path)
        |> assert_inside(tile("Anzac"), "strong", "3 bag")
        |> assert_has(tile("Anzac"), text: "In another unit, so not in a chart")
        |> refute_inside(tile("Anzac"), "svg[data-chart=spark]")

      # The others do not draw it.
      assert one(session, tile("Biscuit"))
             |> LazyHTML.query("[data-kind=context]")
             |> Enum.count() ==
               2
    end

    test "shows the kind with the most measurements, and another one that the person chooses",
         context do
      litter_weights!(context)
      measure!(context, context.scone, :temperature, "38.5", nil, 3)
      measure!(context, context.scone, :temperature, "39.1", nil, 2)
      kinds = context.lists.measure_kind

      session =
        context.conn
        |> open(context.group_path)
        |> assert_scale("Weight in g.")

      assert value(session, main() |> field("Kind of measurement")) == "Weight"

      session
      |> select("Kind of measurement", option: "Temperature")
      |> assert_path(context.group_path, query_params: %{kind: kinds.temperature})
      |> assert_scale("Temperature. Each chart is from 38.4 to 39.2")
      |> assert_inside(tile("Scone"), "strong", "39.1")
      |> assert_has(tile("Biscuit"), text: "No measurement")

      # A kind that the page does not know is the one with the most measurements.
      context.conn
      |> open(context.group_path <> "?kind=#{Ash.UUID.generate()}")
      |> assert_scale("Weight in g.")
    end

    test "has no choice of the kind when the members have one kind", context do
      litter_weights!(context)
      session = open(context.conn, context.group_path)

      refute has?(session, main() |> field("Kind of measurement"))
      assert current(session, ranges() |> link("All"))
    end

    test "shows the points of the time range, and keeps the newest value", context do
      litter_weights!(context)
      measure!(context, context.anzac, :weight, "500", :g, 100)
      kind = context.lists.measure_kind.weight

      session =
        context.conn
        |> open(context.group_path)
        |> click(ranges() |> link("30 days"))
        |> assert_path(context.group_path, query_params: %{kind: kind, range: "30"})
        # Anzac has no point in the range: the tile has the value and no line.
        |> assert_inside(tile("Anzac"), "strong", "500 g")
        |> refute_inside(tile("Anzac"), "svg[data-chart=spark]")
        |> assert_scale("from #{date(context, 14)} to")

      # The link of a tile keeps the range.
      assert href(session, tile("Anzac") |> link("Anzac")) ==
               "#{context.base}/residents/#{context.anzac.id}/measurements?range=30"
    end

    # The form of the group (issue 39): a row for each resident, a group of
    # fields named by the resident, each with the same labels. The test
    # sends the values of the rows as the browser does, by the resident.
    defp record_group(session, values, extra \\ %{}) do
      unwrap(session, fn view ->
        view
        |> form("#group-measurement", %{})
        |> render_submit(%{"group_measurement" => Map.merge(%{"values" => values}, extra)})
      end)
    end

    defp weights_of(context, resident) do
      {:ok, entries} = Journal.entries(resident.id, context.options)

      for entry <- entries,
          entry.kind == :measurement,
          do: Decimal.to_string(entry.measurement.value)
    end

    test "records a value for each member, and a row with no value records nothing", context do
      kind = context.lists.measure_kind.weight
      g = context.lists.unit.g

      # Weight is the kind of a group with no measurement yet; a row for each member.
      session = open(context.conn, context.group_path)
      assert value(session, group_record() |> field("What was measured")) == "Weight"

      assert session |> names(group_record() |> group(~r/./)) |> Enum.sort() ==
               ["Anzac", "Biscuit", "Crumpet", "Scone"]

      session
      |> record_group(
        %{context.biscuit.id => "610", context.scone.id => "585", context.anzac.id => ""},
        %{"unit_id" => g, "notes" => %{context.scone.id => "Before the feed."}}
      )
      |> loaded()
      |> assert_path(context.group_path, query_params: %{again: "1", kind: kind, unit: g})
      |> assert_has(status(), text: "Recorded 2 measurements.")

      assert weights_of(context, context.biscuit) == ["610"]
      assert weights_of(context, context.scone) == ["585"]
      assert weights_of(context, context.anzac) == []

      {:ok, [entry]} = Journal.entries(context.scone.id, context.options)
      assert entry.note == "Before the feed."
    end

    test "after a save is open with the kind and the unit, and the first value has the focus",
         context do
      litter_weights!(context)
      kind = context.lists.measure_kind.weight
      kg = context.lists.unit.kg

      session = open(context.conn, context.group_path <> "?kind=#{kind}&again=1&unit=#{kg}")
      assert open?(session, group_record())
      assert value(session, group_record() |> field("Unit, for each resident")) == "kg"

      # The first member in care, in the order of the group, with the newest value beside it.
      assert attribute(session, row_for("Anzac") |> field("Weight, in kg"), "autofocus") != nil
      assert attribute(session, row_for("Biscuit") |> field("Weight, in kg"), "autofocus") == nil
      assert text(session, row_for("Biscuit")) =~ "Last: 915 g"

      # With no save, the form is closed.
      refute open?(open(context.conn, context.group_path), group_record())
    end

    test "writes nothing when one row is refused, and shows the problem at its field", context do
      value_of = fn name -> row_for(name) |> field("Weight, in g") end

      session =
        context.conn
        |> open(context.group_path)
        |> record_group(
          %{context.biscuit.id => "610", context.scone.id => "0"},
          %{"unit_id" => context.lists.unit.g}
        )
        |> assert_has(main() |> alert(), text: "Value must be more than 0")

      assert weights_of(context, context.biscuit) == []
      assert attribute(session, value_of.("Scone"), "aria-invalid") == "true"
      assert description(session, value_of.("Scone")) =~ "Value must be more than 0"
      assert attribute(session, value_of.("Biscuit"), "aria-invalid") == nil
      # The typed values stay.
      assert value(session, value_of.("Biscuit")) == "610"
      assert open?(session, group_record())
    end

    test "asks for a value when no row has one", context do
      context.conn
      |> open(context.group_path)
      |> record_group(%{context.biscuit.id => " "})
      |> assert_has(main() |> alert(), text: "Type a value for at least one resident.")
    end

    test "has no row for a member that is away, and ignores a value for it", context do
      Residents.start_absence!(
        %{
          resident_id: context.scone.id,
          reason: "At the vet",
          expected_back_on: Date.add(Date.utc_today(), 2)
        },
        context.options
      )

      kind = context.lists.measure_kind.weight
      g = context.lists.unit.g

      context.conn
      |> open(context.group_path)
      |> refute_has(row_for("Scone"))
      |> record_group(%{context.biscuit.id => "610", context.scone.id => "585"}, %{"unit_id" => g})
      |> loaded()
      |> assert_path(context.group_path, query_params: %{again: "1", kind: kind, unit: g})
      |> assert_has(status(), text: "Recorded 1 measurement.")

      assert weights_of(context, context.scone) == []
    end

    test "a group with no member says so", context do
      for member <-
            Residents.group_with_facts(context.group.id, context.options)
            |> elem(1)
            |> Map.fetch!(:members) do
        Residents.leave_group!(member, context.options)
      end

      context.conn
      |> open(context.group_path)
      |> assert_has(main(), text: "The group has no resident yet.")
    end
  end
end
