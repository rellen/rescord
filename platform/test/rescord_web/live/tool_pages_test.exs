defmodule RescordWeb.ToolPagesTest do
  @moduledoc """
  Holds the pages of the tools (ADR 0072): the part Tools of the site menu,
  the list of the tools, and the dose calculator with its note, its
  result, its working and its guards. The tests find what a person finds
  (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest,
    only: [render: 1, render_change: 3, render_click: 3, render_hook: 3, render_submit: 3]

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Inventory, Journal, Lists, Locations, Residents}
  alias RescordWeb.{ResidentWords, ToolWords}

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    home = ~p"/o/#{organisation.short_name}"

    {:ok,
     root: root,
     organisation: organisation,
     member: member,
     home: home,
     tools: "#{home}/tools",
     dose: "#{home}/tools/dose"}
  end

  defp open(context, path), do: build_conn() |> sign_in(context.member) |> visit(path)

  defp vet_note, do: main() |> complementary("Check with your vet")
  defp body_weight, do: main() |> group("Body weight")
  defp strength, do: main() |> group("Strength of the product")
  defp result, do: main() |> region("Result")
  defp answer, do: result() |> status()
  defp went_in(term), do: result() |> definition(term)
  defp working, do: result() |> list("The working")

  @resident "From the journal of a resident (optional)"
  @item "From an item of the inventory (optional)"

  # The labels of the form, for each field that a test fills.
  @labels [
    weight: "Weight",
    weight_unit: "Unit of the body weight",
    rate: "Dose",
    rate_unit: "Unit of the dose rate",
    strength: "Amount",
    strength_unit: "Unit of the strength",
    strength_per: "The strength is in each",
    resident: @resident,
    item: @item
  ]

  # Fills the form as a person does: a number is typed, and a unit, a
  # resident or an item is chosen from its list.
  defp fill(session, fields) do
    Enum.reduce(fields, session, fn {key, value}, session ->
      label = Keyword.fetch!(@labels, key)

      if key in [:weight, :rate, :strength],
        do: fill_in(session, label, with: value),
        else: select(session, label, option: value)
    end)
  end

  defp calculate(session, fields), do: session |> fill(fields) |> click_button("Calculate")

  # The fields of the form as a browser sends them, for a request that the
  # form cannot make.
  defp sent(changes) do
    Map.merge(
      %{
        "weight" => "4",
        "weight_unit" => "kg",
        "rate" => "2",
        "rate_unit" => "mg",
        "strength" => "5",
        "strength_unit" => "mg",
        "strength_per" => "mL"
      },
      changes
    )
  end

  describe "the tools of an organisation" do
    test "are a part of the site menu, which the page marks", context do
      session =
        context
        |> open(context.tools)
        |> assert_has(main() |> heading(level: 1), text: "Tools")

      assert attribute(session, navigation("Site") |> link("Tools"), "aria-current") == "true"
      assert href(session, navigation("Site") |> link("Tools")) == context.tools
    end

    test "list the dose calculator, with a line that says what it does", context do
      session =
        context
        |> open(context.tools)
        |> assert_has(main() |> item(~r/^Dose calculator\b/),
          text: "A body weight times a dose rate"
        )

      assert href(session, main() |> link("Dose calculator")) == context.dose
    end

    test "have a link on the first page of the organisation", context do
      session = open(context, context.home)

      assert href(session, navigation("The parts of Wattle Creek") |> link("Use the tools")) ==
               context.tools
    end

    test "are for a member of the organisation only", context do
      build_conn() |> sign_in(user!()) |> visit(context.tools) |> assert_path("/")
      build_conn() |> sign_in(user!()) |> visit(context.dose) |> assert_path("/")
      build_conn() |> visit(context.dose) |> refute_path(context.dose)
    end
  end

  describe "the dose calculator" do
    test "is in the part Tools, below a breadcrumb", context do
      session =
        context
        |> open(context.dose)
        |> assert_has(main() |> heading(level: 1), text: "Dose calculator")

      assert href(session, navigation("Breadcrumb") |> link("Tools")) == context.tools
      assert attribute(session, navigation("Site") |> link("Tools"), "aria-current") == "true"
    end

    test "says at all times to check with a vet, and nothing closes that", context do
      context
      |> open(context.dose)
      |> assert_has(vet_note(), text: "It does not know the medication")
      |> assert_has(vet_note(), text: "Check the result with your vet")
      |> refute_has(vet_note() |> button(~r/./))
      |> calculate(weight: "4", rate: "2")
      |> assert_has(answer(), text: "8 mg")
      |> assert_has(vet_note())
    end

    test "has a text field with a decimal keyboard for each number, and no number field",
         context do
      session = open(context, context.dose)

      for label <- ["Weight", "Dose", "Amount"] do
        assert attribute(session, main() |> field(label), "type") == "text"
        assert attribute(session, main() |> field(label), "inputmode") == "decimal"
      end

      types = session |> all(main() |> field(nil)) |> Enum.map(&LazyHTML.attribute(&1, "type"))
      refute ["number"] in types
    end

    test "offers each unit in a list, the kilogram and the milligram first", context do
      session = open(context, context.dose)

      for {label, units} <- [
            {"Unit of the body weight", ~w(kg g lb oz)},
            {"Unit of the dose rate", ~w(mg mcg g mL)},
            {"Unit of the strength", ~w(mg mcg g)},
            {"The strength is in each", ~w(mL tablet)}
          ] do
        offered = session |> one(main() |> field(label)) |> LazyHTML.query("option")
        assert Enum.map(offered, &visible_text/1) == units
        assert value(session, main() |> field(label)) == hd(units)
      end

      refute text(session, main()) =~ "µg"
    end

    test "gives the volume, what went in, and each step of the working", context do
      context
      |> open(context.dose)
      |> assert_has(answer(), text: "No result yet. Press Calculate.")
      |> refute_has(working())
      |> calculate(weight: "1095", weight_unit: "g", rate: "0.2", strength: "1.5")
      |> within(answer(), &assert_has(&1, "strong", text: "0.146 mL", exact: true))
      |> assert_has(answer(), text: "of the product, which holds a dose of 0.219 mg")
      |> assert_has(went_in("Body weight"), text: "1,095 g")
      |> assert_has(went_in("Dose rate"), text: "0.2 mg for each kg of body weight")
      |> assert_has(went_in("Strength"), text: "1.5 mg in each mL")
      |> assert_has(working() |> item("1,095 g = 1.095 kg"))
      |> assert_has(working() |> item("1.095 kg × 0.2 mg/kg = 0.219 mg"))
      |> assert_has(working() |> item("0.219 mg ÷ 1.5 mg/mL = 0.146 mL"))
      |> assert_has(result(), text: "Check this result with your vet")
      |> refute_has(result(), text: "Too small to measure")
      |> then(&assert(names(&1, working() |> item(~r/./)) |> length() == 3))
    end

    test "gives a number of tablets, and does not round it to a tablet", context do
      context
      |> open(context.dose)
      |> calculate(weight: "12.4", rate: "5", strength: "50", strength_per: "tablet")
      |> within(answer(), &assert_has(&1, "strong", text: "1.24 tablets", exact: true))
      |> assert_has(result(), text: "your vet decides how to round it")
    end

    test "gives the dose alone with no strength", context do
      context
      |> open(context.dose)
      |> calculate(weight: "12.4", rate: "5")
      |> within(answer(), &assert_has(&1, "strong", text: "62 mg", exact: true))
      |> assert_has(answer(), text: "is the dose")
      |> refute_has(went_in("Strength"))
    end

    test "says about before a number that it rounded", context do
      context
      |> open(context.dose)
      |> calculate(weight: "7", rate: "1", strength: "3")
      |> within(answer(), &assert_has(&1, "strong", text: "about 2.33 mL", exact: true))
      |> assert_has(working() |> item("7 mg ÷ 3 mg/mL = about 2.33333 mL"))
    end

    test "says when the result is too small to measure", context do
      context
      |> open(context.dose)
      |> calculate(weight: "0.1", rate: "0.01", strength: "1")
      |> assert_has(result(), state: "alert", text: "Too small to measure")
      |> assert_has(result(), text: "less than 0.01 mL")
      |> assert_has(result(), text: "Ask your vet")
    end

    test "has no strength for a dose rate in mL, and keeps what was typed there", context do
      context
      |> open(context.dose)
      |> fill(weight: "3.2", rate: "0.5", strength: "9")
      |> assert_has(strength())
      |> calculate(rate_unit: "mL")
      |> refute_has(strength())
      |> assert_has(main(), text: "A dose rate in mL gives a volume")
      |> within(answer(), &assert_has(&1, "strong", text: "1.6 mL", exact: true))
      |> assert_has(answer(), text: "is the dose")
      |> refute_has(went_in("Strength"))
      |> fill(rate_unit: "mg")
      |> then(&assert(value(&1, strength() |> field("Amount")) == "9"))
    end

    test "takes the result away when a field changes", context do
      context
      |> open(context.dose)
      |> calculate(weight: "12.4", rate: "5")
      |> within(answer(), &assert_has(&1, "strong", text: "62 mg", exact: true))
      # The same words again change nothing.
      |> fill(weight: "12.4")
      |> within(answer(), &assert_has(&1, "strong", text: "62 mg", exact: true))
      |> fill(weight: "12.5")
      |> assert_has(answer(), text: "No result yet")
      |> calculate([])
      |> within(answer(), &assert_has(&1, "strong", text: "62.5 mg", exact: true))
      |> fill(weight_unit: "g")
      |> assert_has(answer(), text: "No result yet")
    end

    test "refuses a number with a comma, and says how to write it", context do
      session =
        context
        |> open(context.dose)
        |> calculate(weight: "1,095", weight_unit: "g", rate: "0.2")
        |> assert_has(answer(), text: "No result yet")
        |> assert_has(main() |> form(nil) |> alert(), text: "There is no result yet")

      weight = body_weight() |> field("Weight")
      assert value(session, weight) == "1,095"
      assert attribute(session, weight, "aria-invalid") == "true"
      assert description(session, weight) =~ "no comma"
      assert attribute(session, main() |> field("Dose"), "aria-invalid") == nil
    end

    test "says each field that it refuses", context do
      session =
        context
        |> open(context.dose)
        |> calculate(weight: "", rate: "-2", strength: "1e3")
        |> assert_has(answer(), text: "No result yet")

      assert description(session, main() |> field("Weight")) == "Type the body weight."
      assert description(session, main() |> field("Dose")) =~ "no comma"
      assert description(session, main() |> field("Amount")) =~ "no comma"

      session = calculate(session, weight: "0", rate: "0.0", strength: "")

      assert description(session, main() |> field("Weight")) =~ "must be above zero"
      assert description(session, main() |> field("Dose")) =~ "must be above zero"
    end

    test "takes the words about a field away when a field changes", context do
      session = context |> open(context.dose) |> calculate(weight: "four", rate: "2")
      assert description(session, main() |> field("Weight")) =~ "no comma"

      session =
        session
        |> fill(weight: "4")
        |> refute_has(main() |> form(nil) |> alert())

      assert description(session, main() |> field("Weight")) == ""
    end

    test "gives no result for a unit that the lists do not offer", context do
      session = open(context, context.dose)

      for {change, label} <- [
            {%{"weight_unit" => "st"}, "Weight"},
            {%{"weight_unit" => "mL"}, "Weight"},
            {%{"rate_unit" => "kg"}, "Dose"},
            {%{"rate_unit" => "IU"}, "Dose"},
            {%{"strength_unit" => "mL"}, "Amount"},
            {%{"strength_per" => "kg"}, "Amount"}
          ] do
        session =
          session
          |> unwrap(&render_submit(&1, "calculate", %{"dose" => sent(change)}))
          |> assert_has(answer(), text: "No result yet")

        assert description(session, main() |> field(label)) =~ "from the list", inspect(change)
      end
    end

    test "stays up for a request that a person forged", context do
      session = open(context, context.dose)

      for sent <- [
            %{"dose" => "no map"},
            %{"dose" => %{"weight" => %{"a" => "1"}, "rate" => ["2"]}},
            %{"dose" => %{"weight" => ["4"], "weight_unit" => %{}, "no_such_field" => "1"}},
            %{"no" => "dose"},
            %{}
          ] do
        session
        |> unwrap(fn view ->
          render_submit(view, "calculate", sent)
          render_change(view, "change", sent)
          render(view)
        end)
        |> assert_has(answer(), text: "No result yet")
      end

      session
      |> unwrap(fn view ->
        render_hook(view, "no-such-event", %{})
        render(view)
      end)
      |> assert_has(main() |> heading(level: 1), text: "Dose calculator")
    end

    test "stores nothing: a result is gone when the page opens again", context do
      context
      |> open(context.dose)
      |> calculate(weight: "12.4", rate: "5")
      |> within(answer(), &assert_has(&1, "strong", text: "62 mg", exact: true))

      session =
        context
        |> open(context.dose)
        |> assert_has(answer(), text: "No result yet")

      assert value(session, main() |> field("Weight")) == ""
    end
  end

  describe "the weight of a resident in the dose calculator" do
    setup context do
      lists = lists!(context.organisation, context.root)
      options = [actor: context.root, tenant: context.organisation]
      biscuit = resident!(lists, options)

      {:ok, lists: lists, options: options, biscuit: biscuit}
    end

    # Writes a measurement in the journal of a resident, some days ago.
    defp measure!(context, resident, kind, value, unit, days_ago) do
      Journal.write_entry!(
        %{
          resident_id: resident.id,
          kind: :measurement,
          measure_kind_id: kind,
          value: value,
          unit_id: unit,
          happened_at: DateTime.add(DateTime.utc_now(), -days_ago, :day)
        },
        context.options
      )
    end

    defp weigh!(context, resident \\ nil, value, unit, days_ago) do
      measure!(
        context,
        resident || context.biscuit,
        context.lists.measure_kind.weight,
        value,
        Map.fetch!(context.lists.unit, unit),
        days_ago
      )
    end

    # The words for a measurement of some days ago, in the zone of the
    # organisation.
    defp measured(context, days_ago) do
      organisation = context.organisation
      at = DateTime.add(DateTime.utc_now(), -days_ago, :day)
      on = Accounts.local_date(organisation, at)

      Enum.join(
        [ResidentWords.date(on) | ToolWords.ago(Date.diff(Accounts.today(organisation), on))],
        ", "
      )
    end

    defp weight_of(session), do: value(session, body_weight() |> field("Weight"))
    defp weight_hint(session), do: description(session, body_weight() |> field("Weight"))

    test "is in the form when the address names the resident, with where it came from",
         context do
      weigh!(context, "1101", :g, 40)
      weigh!(context, "1095", :g, 12)

      session = open(context, "#{context.dose}?resident=#{context.biscuit.id}")

      assert weight_of(session) == "1095"
      assert value(session, field("Unit of the body weight")) == "g"
      assert value(session, field(@resident)) == "Biscuit"

      assert weight_hint(session) ==
               "From the journal of Biscuit: Weight, #{measured(context, 12)}."

      # One measurement that fits needs no choice.
      session
      |> refute_has(body_weight() |> button("Use this weight"))
      |> calculate(rate: "0.2")
      |> assert_has(answer(), text: "0.219 mg")
      |> assert_has(went_in("Body weight"), text: "From the journal of Biscuit: Weight")
    end

    test "comes with the choice of a resident in the form, which the address follows", context do
      weigh!(context, "1.2", :kg, 0)

      session = open(context, context.dose)
      assert weight_of(session) == ""

      session = select(session, @resident, option: "Biscuit")
      assert_path(session, context.dose, query_params: %{resident: context.biscuit.id})
      assert weight_of(session) == "1.2"
      assert value(session, field("Unit of the body weight")) == "kg"
      assert weight_hint(session) =~ "today"

      # No resident again: the weight of the journal goes with it.
      session = select(session, @resident, option: "No resident")
      assert_path(session, context.dose, query_params: %{})
      assert weight_of(session) == ""
      assert weight_hint(session) == ""
    end

    test "is a typed weight after the person changes it, and the result says so", context do
      weigh!(context, "1095", :g, 3)

      session = open(context, "#{context.dose}?resident=#{context.biscuit.id}")
      assert weight_hint(session) =~ "From the journal of Biscuit"

      session = fill(session, weight: "1100")
      assert weight_hint(session) == ""

      session
      |> calculate(rate: "0.2")
      |> assert_has(answer(), text: "0.22 mg")
      |> assert_has(went_in("Body weight"), text: "Typed, and not from the journal of Biscuit.")
    end

    test "is the choice of the person when more than one measurement fits", context do
      {:ok, eaten} =
        Lists.add_local_value(:measure_kind, "Food eaten",
          actor: context.root,
          tenant: context.organisation
        )

      weigh!(context, "1095", :g, 2)
      measure!(context, context.biscuit, eaten.id, "40", context.lists.unit.g, 1)

      weight = body_weight() |> item(~r/^Weight:/)
      # Each button is named by the measurement that it uses too.
      use = body_weight() |> button(~r/^Use this weight Weight: 1,095 g/)

      # The page does not guess which one is the body weight.
      session =
        context
        |> open("#{context.dose}?resident=#{context.biscuit.id}")
        |> assert_has(weight, text: "Weight: 1,095 g, #{measured(context, 2)}")
        |> assert_has(body_weight() |> item(~r/^Food eaten:/),
          text: "Food eaten: 40 g, #{measured(context, 1)}"
        )

      assert weight_of(session) == ""

      session = click(session, use)

      assert weight_of(session) == "1095"
      assert weight_hint(session) =~ "From the journal of Biscuit: Weight"
      assert attribute(session, use, "aria-pressed") == "true"

      # A kind that the page did not read gives nothing.
      session =
        unwrap(session, fn view ->
          render_click(view, "use_weight", %{"kind" => Ecto.UUID.generate()})
          render_click(view, "use_weight", %{"kind" => %{"a" => "b"}})
          render_click(view, "use_weight", %{})
          render(view)
        end)

      assert weight_of(session) == "1095"
    end

    test "is no measurement with another unit, and the page says that there is none", context do
      # A temperature has no unit that is a mass, and a bag is no unit that
      # Rescord knows.
      measure!(context, context.biscuit, context.lists.measure_kind.temperature, "38.5", nil, 1)
      weigh!(context, "2", :bag, 1)

      session =
        context
        |> open("#{context.dose}?resident=#{context.biscuit.id}")
        |> assert_has(body_weight(), text: "The journal of Biscuit has no weight")

      assert weight_of(session) == ""
      assert weight_hint(session) == ""
    end

    test "of one resident is not the weight of the next", context do
      rex = resident!(context.lists, context.options, %{name: "Rex"})
      weigh!(context, "1095", :g, 1)

      session = open(context, "#{context.dose}?resident=#{context.biscuit.id}")
      assert weight_of(session) == "1095"

      session =
        session
        |> select(@resident, option: "Rex")
        |> assert_has(body_weight(), text: "The journal of Rex has no weight")

      assert_path(session, context.dose, query_params: %{resident: rex.id})
      assert weight_of(session) == ""
    end

    test "has no resident for an address that names none of the list", context do
      gone = resident!(context.lists, context.options, %{name: "Gone"})

      {:ok, _departure} =
        Residents.record_departure(
          %{
            resident_id: gone.id,
            kind: :release,
            departed_on: Accounts.today(context.organisation)
          },
          context.options
        )

      for id <- [gone.id, Ecto.UUID.generate(), "no-id", ""] do
        session =
          context
          |> open("#{context.dose}?resident=#{id}")
          |> assert_has(main() |> heading(level: 1), text: "Dose calculator")
          |> refute_has(body_weight(), text: "has no weight")

        assert weight_of(session) == ""
        assert value(session, field(@resident)) == "No resident"
      end

      choice = context |> open(context.dose) |> one(field(@resident)) |> LazyHTML.query("option")
      assert Enum.map(choice, &visible_text/1) == ["No resident", "Biscuit"]
    end

    test "has a link from the page of the resident", context do
      session = open(context, "#{context.home}/residents/#{context.biscuit.id}")

      assert href(session, main() |> link("Calculate a dose")) ==
               "#{context.dose}?resident=#{context.biscuit.id}"
    end
  end

  describe "the strength of an item in the dose calculator" do
    setup context do
      options = [actor: context.root, tenant: context.organisation]
      place = Locations.add_location!(%{name: "Clinic room"}, options)

      meloxicam =
        Inventory.add_item!(%{name: "Meloxicam suspension", strength: "1.5 mg/mL"}, options)

      tablets =
        Inventory.add_item!(%{name: "Carprofen tablets", strength: "50 mg/tablet"}, options)

      Inventory.add_item!(%{name: "Meadow hay"}, options)

      {:ok, options: options, place: place, meloxicam: meloxicam, tablets: tablets}
    end

    defp lot!(context, item, facts) do
      %{item_id: item.id, quantity: 2, location_id: context.place.id, code: "B-1"}
      |> Map.merge(facts)
      |> Inventory.receive_lot!(context.options)
    end

    defp amount_of(session), do: value(session, strength() |> field("Amount"))

    test "is in the form when the address names the item, with where it came from", context do
      lot!(context, context.meloxicam, %{
        expires_on: Date.add(Accounts.today(context.organisation), 30)
      })

      session = open(context, "#{context.dose}?item=#{context.meloxicam.id}")

      assert amount_of(session) == "1.5"
      assert value(session, field("Unit of the strength")) == "mg"
      assert value(session, field("The strength is in each")) == "mL"

      assert description(session, strength() |> field("Amount")) ==
               "From the item Meloxicam suspension of the inventory. Check it against the label."

      # The choice has the items with a strength, and no other.
      choice = session |> one(field(@item)) |> LazyHTML.query("option")
      names = Enum.map(choice, &visible_text/1)
      assert "Carprofen tablets" in names
      refute "Meadow hay" in names

      session
      # The item has stock that is in date.
      |> refute_has(strength(), text: "no stock")
      |> calculate(weight: "1095", weight_unit: "g", rate: "0.2")
      |> assert_has(answer(), text: "0.146 mL")
      |> assert_has(went_in("Strength"), text: "From the item Meloxicam suspension")
    end

    test "comes with the choice of an item in the form, which the address follows", context do
      session = context |> open(context.dose) |> select(@item, option: "Carprofen tablets")

      assert_path(session, context.dose, query_params: %{item: context.tablets.id})
      assert amount_of(session) == "50"
      assert value(session, field("The strength is in each")) == "tablet"

      # The records have no lot of the tablets, and the page says so.
      session =
        session
        |> assert_has(strength(), text: "no stock of Carprofen tablets that is in date")
        # Another item: its strength, and never the one of the item before.
        |> select(@item, option: "Meloxicam suspension")

      assert_path(session, context.dose, query_params: %{item: context.meloxicam.id})
      assert amount_of(session) == "1.5"
      assert value(session, field("The strength is in each")) == "mL"

      # No item again: the strength of the item goes with it.
      session = select(session, @item, option: "No item")
      assert_path(session, context.dose, query_params: %{})
      assert amount_of(session) == ""
    end

    test "says when each lot of the item is past its date, or empty", context do
      today = Accounts.today(context.organisation)
      lot!(context, context.meloxicam, %{expires_on: Date.add(today, -1)})
      path = "#{context.dose}?item=#{context.meloxicam.id}"

      session =
        context
        |> open(path)
        |> assert_has(strength(), text: "no stock of Meloxicam suspension that is in date")

      # The page still calculates: it says what the records hold, and no more.
      assert amount_of(session) == "1.5"

      lot!(context, context.meloxicam, %{code: "B-2", expires_on: Date.add(today, 90)})
      context |> open(path) |> refute_has(strength(), text: "no stock")
    end

    test "is a typed strength after the person changes it, and the result says so", context do
      session =
        context
        |> open("#{context.dose}?item=#{context.meloxicam.id}")
        |> fill(weight: "3", rate: "0.2", strength: "0.5")

      assert description(session, strength() |> field("Amount")) =~ "From the label."

      session
      |> calculate([])
      |> assert_has(answer(), text: "1.2 mL")
      |> assert_has(went_in("Strength"),
        text: "Typed, and not from the item Meloxicam suspension."
      )
    end

    test "comes with the weight of a resident in one address", context do
      lists = lists!(context.organisation, context.root)
      biscuit = resident!(lists, context.options)

      Journal.write_entry!(
        %{
          resident_id: biscuit.id,
          kind: :measurement,
          measure_kind_id: lists.measure_kind.weight,
          value: "1095",
          unit_id: lists.unit.g
        },
        context.options
      )

      session =
        open(context, "#{context.dose}?resident=#{biscuit.id}&item=#{context.meloxicam.id}")

      assert value(session, field("Weight")) == "1095"
      assert amount_of(session) == "1.5"

      # A change of the item keeps the resident in the address.
      session = select(session, @item, option: "Carprofen tablets")

      assert_path(session, context.dose,
        query_params: %{item: context.tablets.id, resident: biscuit.id}
      )

      assert value(session, field("Weight")) == "1095"
      assert description(session, field("Weight")) =~ "From the journal of Biscuit"
      assert amount_of(session) == "50"
    end

    test "has no item for an address that names none of the list", context do
      hay = Enum.find(Inventory.items!(context.options), &(&1.name == "Meadow hay"))

      for id <- [hay.id, Ecto.UUID.generate(), "no-id", ""] do
        session =
          context
          |> open("#{context.dose}?item=#{id}")
          |> assert_has(main() |> heading(level: 1), text: "Dose calculator")
          |> refute_has(strength(), text: "no stock")

        assert amount_of(session) == ""
      end
    end
  end
end
