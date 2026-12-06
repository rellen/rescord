defmodule RescordWeb.ResidentPagesTest do
  @moduledoc """
  Holds the pages of the residents and of the lists of values: who can open
  each page, what each role sees, and what a form does. The tests find
  what a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest,
    only: [
      element: 2,
      form: 3,
      render_async: 1,
      render_change: 2,
      render_click: 3,
      render_submit: 1,
      render_submit: 3
    ]

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Lists, Residents}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     member: member,
     base: ~p"/o/#{organisation.short_name}",
     options: [actor: member, tenant: organisation],
     conn: sign_in(context.conn, member)}
  end

  # The pages read with Cinder and with async assigns, after the first
  # render.
  defp open(conn, path), do: conn |> visit(path) |> loaded()
  defp as(user, path), do: build_conn() |> sign_in(user) |> open(path)
  defp loaded(session), do: unwrap(session, &render_async/1)

  # Fills and sends a form inside a part of the page, and reads the page
  # that the answer leads to.
  defp send_in(session, part, fun), do: session |> within(part, fun) |> loaded()

  defp list_of(name), do: main() |> region(name)
  defp value_of(list, name), do: list_of(list) |> item(~r/^#{Regex.escape(name)}\b/)

  defp standing(session, words),
    do: within(session, main(), &assert_has(&1, "hgroup [data-state]", text: words))

  describe "the pages" do
    test "do not open for a user of another organisation, or with no sign-in", context do
      other = organisation!(context.root, "Other")
      {_, outsider} = member!(other, :administrator, context.root)
      resident = resident!(lists!(context.organisation, context.root), context.options)

      for path <- [
            "/lists",
            "/residents",
            "/residents/new",
            "/residents/#{resident.id}",
            "/residents/#{resident.id}/edit"
          ] do
        build_conn() |> sign_in(outsider) |> visit(context.base <> path) |> assert_path("/")
        build_conn() |> visit(context.base <> path) |> assert_path("/")
      end
    end

    test "of the shared lists open only for a root user", context do
      context.conn |> visit(~p"/root/lists") |> assert_path("/")
      build_conn() |> sign_in(context.administrator) |> visit(~p"/root/lists") |> assert_path("/")

      context.root
      |> as(~p"/root/lists")
      |> assert_has(main() |> heading(level: 1), text: "Shared lists")
    end

    test "lead to each other from the page of the organisation", context do
      session = open(context.conn, context.base)
      parts = navigation("The parts of Wattle Creek")

      assert href(session, parts |> link("See the residents")) == context.base <> "/residents"
      assert href(session, parts |> link("See the lists of values")) == context.base <> "/lists"
    end
  end

  describe "the shared lists page" do
    test "lets a root user add a shared value, and says when it is there already", context do
      add = fn name ->
        fn part ->
          part
          |> fill_in("A new shared value for species", with: name)
          |> click_button("Add the value to species")
        end
      end

      context.root
      |> as(~p"/root/lists")
      |> assert_has(list_of("Species"),
        text: "The list has no value yet. Add one with Add a value to species."
      )
      |> send_in(list_of("Species"), add.("Guinea pig"))
      |> assert_has(value_of("Species", "Guinea pig"))
      |> send_in(list_of("Species"), add.("guinea pig"))
      |> assert_has(main() |> alert(), text: "is in the list already")
    end
  end

  describe "the lists page of an organisation" do
    setup context do
      {:ok, dog} = Lists.add_shared_value(:species, "Dog", actor: context.root)
      {:ok, dog: dog}
    end

    test "shows the lists to a member, with no form", context do
      Lists.add_local_value(:species, "Degu", actor: context.root, tenant: context.organisation)

      context.conn
      |> open(context.base <> "/lists")
      |> assert_has(value_of("Species", "Degu"), text: "(local)")
      |> refute_has(list_of("Species") |> form(nil))
      |> refute_has(list_of("Species") |> button(~r/^Retire/))
      # An event that the page did not offer is refused.
      |> unwrap(
        &render_submit(&1, "add", %{"dimension" => "species", "value" => %{"name" => "Hen"}})
      )
      |> assert_has(main() |> alert())

      assert {:ok, [_degu]} = Lists.values(:species, context.options)
    end

    test "lets an administrator add a shared value and a local value", context do
      context.administrator
      |> as(context.base <> "/lists")
      |> send_in(list_of("Species"), fn part ->
        part
        |> select("A shared value for species", option: "Dog")
        |> click_button("Add the shared value to species")
      end)
      |> assert_has(value_of("Species", "Dog"), text: "(shared)")
      # The organisation uses each shared value of the species now.
      |> refute_has(list_of("Species") |> field("A shared value for species"))
      |> send_in(list_of("Species"), fn part ->
        part
        |> fill_in("A new local value for species", with: "Degu")
        |> click_button("Add the value to species")
      end)
      |> assert_has(value_of("Species", "Degu"), text: "(local)")

      assert {:ok, values} = Lists.values(:species, context.options)
      assert Enum.map(values, &to_string(&1.label)) == ["Degu", "Dog"]
    end

    test "does nothing for a dimension that is not one", context do
      context.administrator
      |> as(context.base <> "/lists")
      |> unwrap(
        &render_submit(&1, "add", %{"dimension" => "no_such", "value" => %{"name" => "X"}})
      )
      |> refute_has(main() |> alert())
    end
  end

  describe "the units of a kind of measurement and the days before expiry" do
    defp weight, do: value_of("Measure kind", "Weight")

    test "are on the lists page, and an administrator changes them", context do
      lists = lists!(context.organisation, context.root)
      medication = value_of("Item category", "Medication")

      context.administrator
      |> as(context.base <> "/lists")
      |> assert_has(weight(), text: "Units: any unit")
      |> assert_has(medication, text: "Expires soon: 30 days before its date (the default)")
      |> send_in(weight() |> details("Units of Weight"), fn part ->
        part |> check("g") |> check("kg") |> click_button("Save the units of Weight")
      end)
      |> assert_has(weight(), text: "Units: g, kg")
      |> send_in(medication |> details("Days before expiry of Medication"), fn part ->
        part
        |> fill_in("Days of warning before stock of Medication expires", with: "60")
        |> click_button("Save the days of Medication")
      end)
      |> assert_has(medication, text: "Expires soon: 60 days before its date")

      assert Enum.sort(Lists.unit_ids_of_kind(lists.measure_kind.weight, context.options)) ==
               Enum.sort([lists.unit.g, lists.unit.kg])

      # A member reads them, and has no form.
      context.conn
      |> open(context.base <> "/lists")
      |> assert_has(weight(), text: "Units: g, kg")
      |> refute_has(weight() |> details("Units of Weight"))
      |> refute_has(medication |> details("Days before expiry of Medication"))
    end

    test "have the standard unit of a kind of measurement, which an administrator sets",
         context do
      lists = lists!(context.organisation, context.root)
      admin = [actor: context.administrator, tenant: context.organisation]
      kind = lists.measure_kind.weight
      standard = weight() |> details("Standard unit of Weight")
      unit = "The unit in which Rescord shows each measurement of Weight"

      choose = fn option ->
        fn part ->
          part |> select(unit, option: option) |> click_button("Save the standard unit of Weight")
        end
      end

      session =
        context.administrator
        |> as(context.base <> "/lists")
        |> assert_has(weight(),
          text: "No standard unit: Rescord shows each measurement as it was recorded"
        )
        |> refute_has(weight(), text: "Standard unit: ")
        |> send_in(standard, choose.("g"))
        |> assert_has(weight(), text: "Standard unit: g. Rescord shows each measurement in it")

      assert Ash.get!(Lists.MeasureKind, kind, admin).standard_unit_id == lists.unit.g
      assert value(session, standard |> field(unit)) == "g"

      # A unit of the kind that Rescord does not convert to the standard unit.
      session
      |> send_in(weight() |> details("Units of Weight"), fn part ->
        part
        |> check("bag")
        |> check("g")
        |> check("kg")
        |> click_button("Save the units of Weight")
      end)
      |> assert_has(weight(), text: "Units: bag, g, kg")
      |> assert_has(weight(),
        text: "Not for a new measurement, because Rescord does not convert it to g: bag"
      )
      # The units of the kind keep its standard unit. The browser sends
      # only the boxes that are ticked.
      |> unwrap(
        &(&1
          |> form("#units-#{kind}", units: %{ids: [lists.unit.kg]})
          |> render_submit())
      )
      |> assert_has(main() |> alert(),
        text: "Unit ids must keep the standard unit of the kind. Change the standard unit first"
      )
      # With no standard unit again.
      |> send_in(standard, choose.("No standard unit"))
      |> assert_has(weight(),
        text: "No standard unit: Rescord shows each measurement as it was recorded"
      )

      assert Ash.get!(Lists.MeasureKind, kind, admin).standard_unit_id == nil

      # A member reads the standard unit, and has no form.
      {:ok, _} = Lists.set_standard_unit(kind, lists.unit.kg, admin)

      context.conn
      |> open(context.base <> "/lists")
      |> assert_has(weight(), text: "Standard unit: kg. Rescord shows each measurement in it")
      |> refute_has(standard)
    end

    test "have the range of a kind of measurement, which an administrator sets (ADR 0117)",
         context do
      lists = lists!(context.organisation, context.root)
      admin = [actor: context.administrator, tenant: context.organisation]
      kind = lists.measure_kind.weight
      range = weight() |> details("Range of Weight")

      save = fn lowest, highest ->
        fn part ->
          part
          |> fill_in("The lowest Weight, in g", with: lowest)
          |> fill_in("The highest Weight, in g", with: highest)
          |> click_button("Save the range of Weight")
        end
      end

      # No standard unit: no range.
      context.administrator |> as(context.base <> "/lists") |> refute_has(range)

      {:ok, _} = Lists.set_standard_unit(kind, lists.unit.g, admin)

      context.administrator
      |> as(context.base <> "/lists")
      |> assert_has(range, text: "A measurement outside this range is refused")
      |> refute_has(weight(), text: "Range: ")
      |> send_in(range, save.("50", "80000"))
      |> assert_has(weight(), text: "Range: 50 to 80,000 g")
      |> then(fn session ->
        kind = Ash.get!(Lists.MeasureKind, kind, admin)
        assert {Decimal.to_integer(kind.lowest), Decimal.to_integer(kind.highest)} == {50, 80_000}
        session
      end)
      # The lowest is not above the highest.
      |> send_in(range, save.("5", "4"))
      |> assert_has(main() |> alert(), text: "Highest must not be below the lowest")
      # Empty fields take the range away.
      |> send_in(range, save.("", ""))
      |> refute_has(weight(), text: "Range: ")

      assert Ash.get!(Lists.MeasureKind, kind, admin).lowest == nil

      # A member has no form.
      context.conn |> open(context.base <> "/lists") |> refute_has(range)
    end

    test "take no standard unit for a value of another list, or from a member", context do
      lists = lists!(context.organisation, context.root)
      admin = [actor: context.administrator, tenant: context.organisation]

      context.administrator
      |> as(context.base <> "/lists")
      # A species is not a kind of measurement: the page changes nothing.
      |> unwrap(
        &render_submit(&1, "set_standard_unit", %{
          "value_id" => lists.species.guinea_pig,
          "standard" => %{"unit_id" => lists.unit.g}
        })
      )
      |> refute_has(main() |> alert())
      # A value that is no unit is refused, and the page says so.
      |> unwrap(
        &render_submit(&1, "set_standard_unit", %{
          "value_id" => lists.measure_kind.weight,
          "standard" => %{"unit_id" => lists.species.guinea_pig}
        })
      )
      |> assert_has(main() |> alert(), text: "Standard unit is not a unit of the organisation")

      # A member has no form, and the event of a member is refused.
      context.conn
      |> open(context.base <> "/lists")
      |> unwrap(
        &render_submit(&1, "set_standard_unit", %{
          "value_id" => lists.measure_kind.weight,
          "standard" => %{"unit_id" => lists.unit.g}
        })
      )
      |> assert_has(main() |> alert(), text: "You cannot do that")

      assert Ash.get!(Lists.MeasureKind, lists.measure_kind.weight, admin).standard_unit_id == nil
    end

    test "say which units Rescord converts, on each lists page", context do
      lists!(context.organisation, context.root)
      {:ok, _litre} = Lists.add_shared_value(:unit, "Litres", actor: context.root)

      session =
        context.conn
        |> open(context.base <> "/lists")
        |> assert_has(value_of("Unit", "g"), text: "Rescord converts it: gram, a mass")
        |> assert_has(value_of("Unit", "kg"), text: "Rescord converts it: kilogram, a mass")
        # `bag` is a name of the organisation.
        |> assert_has(value_of("Unit", "bag"), text: "Rescord does not know this unit")
        |> assert_has(list_of("Unit") |> item(~r/./),
          text: "Rescord does not know this unit",
          count: 1
        )

      # No other list says it.
      refute text(session, main()) =~ "Rescord converts it: metre"

      context.root
      |> as(~p"/root/lists")
      |> assert_has(value_of("Unit", "Litres"), text: "Rescord converts it: litre, a volume")
    end

    test "take no value of another list, and read a forged field as no value", context do
      lists = lists!(context.organisation, context.root)
      admin = [actor: context.administrator, tenant: context.organisation]
      {:ok, _weight} = Lists.set_units(lists.measure_kind.weight, [lists.unit.g], admin)
      {:ok, _food} = Lists.set_soon_days(lists.item_category.food, 10, admin)
      lists_path = context.base <> "/lists"

      context.administrator
      |> as(lists_path)
      # A species is not a kind of measurement: the page changes nothing.
      |> unwrap(
        &render_submit(&1, "set_units", %{
          "value_id" => lists.species.guinea_pig,
          "units" => %{"ids" => [lists.unit.kg]}
        })
      )
      |> then(fn session ->
        assert Lists.unit_ids_of_kind(lists.measure_kind.weight, admin) == [lists.unit.g]
        session
      end)
      |> unwrap(
        &render_submit(&1, "set_units", %{
          "value_id" => lists.measure_kind.weight,
          "units" => %{"ids" => %{"a" => "map"}}
        })
      )
      |> assert_path(lists_path)

      assert Lists.unit_ids_of_kind(lists.measure_kind.weight, admin) == []

      context.administrator
      |> as(lists_path)
      |> unwrap(
        &render_submit(&1, "set_soon_days", %{
          "value_id" => lists.item_category.food,
          "soon" => %{"days" => %{"a" => "map"}}
        })
      )
      |> assert_path(lists_path)

      assert {:ok, values} = Lists.values(:item_category, admin)
      assert %{soon_days: nil} = Enum.find(values, &(&1.id == lists.item_category.food))
    end
  end

  describe "a value that an administrator retires" do
    test "stays on the lists page, with a button to restore it", context do
      lists!(context.organisation, context.root)
      rex = value_of("Breed", "Rex")

      context.administrator
      |> as(context.base <> "/lists")
      |> click(main() |> button("Retire Rex from breed"))
      |> loaded()
      |> assert_has(rex, text: "(local, retired)")
      |> assert_has(rex |> button("Restore Rex to breed"))
      |> refute_has(rex |> button("Retire Rex from breed"))

      # A member sees that it is retired, and has no button.
      context.conn
      |> open(context.base <> "/lists")
      |> assert_has(rex, text: "(local, retired)")
      |> refute_has(list_of("Breed") |> button(~r/^(Restore|Retire)/))
    end

    test "is not in the form of a new resident, and is in the form of one that has it", context do
      lists = lists!(context.organisation, context.root)
      resident = resident!(lists, context.options, %{breed_ids: [lists.breed.rex]})
      admin = [actor: context.administrator, tenant: context.organisation]
      {:ok, _} = Lists.retire_value(:breed, lists.breed.rex, admin)
      {:ok, _} = Lists.retire_value(:breed, lists.breed.sheltie, admin)
      breed = main() |> group("Breed")

      context.conn
      |> open(context.base <> "/residents/new")
      |> refute_has(breed |> field("Rex"))
      |> assert_has(breed |> field("Abyssinian"))

      session =
        context.conn
        |> open(context.base <> "/residents/#{resident.id}/edit")
        |> refute_has(breed |> field("Sheltie"))

      assert checked?(session, breed |> field("Rex"))

      # A change to another fact keeps the retired breed.
      session
      |> fill_in("Name", with: "Bis")
      |> click_button("Save the changes")
      |> loaded()
      |> assert_has(main() |> heading(level: 1), text: "Bis")
      |> assert_has(main() |> definition("Breed"), text: "Rex")
    end
  end

  describe "the removal of a resident" do
    test "is on the page for an administrator, and not for a member", context do
      lists = lists!(context.organisation, context.root)
      resident = resident!(lists, context.options)
      path = context.base <> "/residents/#{resident.id}"
      remove = main() |> region("Remove")

      context.conn
      |> open(path)
      |> refute_has(remove)
      # An event that the page did not offer is refused.
      |> unwrap(&render_click(&1, "remove_resident", %{}))
      |> assert_has(main() |> alert())

      assert [_resident] = Residents.residents!(context.options)

      context.administrator
      |> as(path)
      |> click(remove |> details("Remove this resident") |> button("Remove the resident"))
      |> loaded()
      |> assert_has(status(), text: "The resident is removed.")
      |> refute_has(main() |> row(~r/^Biscuit\b/))

      assert Residents.residents!(context.options) == []
    end
  end

  describe "the residents page" do
    defp row_of(name), do: main() |> row(~r/^#{name}\b/)

    test "lists the residents with their species and their status", context do
      lists = lists!(context.organisation, context.root)
      resident = resident!(lists, context.options)
      Residents.register_resident!(%{species_id: lists.species.rabbit}, context.options)

      session =
        context.conn
        |> open(context.base <> "/residents")
        |> assert_has(row_of("Biscuit"), text: "Guinea pig")
        |> assert_has(row_of("Biscuit"), text: "In care")
        |> assert_has(row_of("A resident with no name"), text: "Expected")

      assert href(session, row_of("Biscuit") |> link("Biscuit")) ==
               "#{context.base}/residents/#{resident.id}"

      assert href(session, main() |> link("New resident")) == "#{context.base}/residents/new"
    end

    test "reads the search, the filters and the sort from the address (ADR 0084)", context do
      lists = lists!(context.organisation, context.root)
      resident!(lists, context.options)

      resident!(lists, context.options, %{
        name: "Clover",
        species_id: lists.species.rabbit,
        sex: :female
      })

      residents = context.base <> "/residents"

      for {parameters, shown, hidden} <- [
            {"?search=clo", "Clover", "Biscuit"},
            {"?sex=male", "Biscuit", "Clover"},
            {"?species_id=#{lists.species.rabbit}", "Clover", "Biscuit"},
            {"?species_id=#{lists.species.rabbit}&sex=female&tab=kept", "Clover", "Biscuit"}
          ] do
        context.conn
        |> open(residents <> parameters)
        |> assert_has(row_of(shown))
        |> refute_has(row_of(hidden))
      end

      # The sort: the name from Z to A.
      names = context.conn |> open(residents <> "?sort=-name") |> names(main() |> row(~r/./))

      [clover, biscuit] =
        Enum.map(["Clover", "Biscuit"], fn n -> Enum.find_index(names, &(&1 =~ ~r/^#{n}\b/)) end)

      assert clover < biscuit

      # A parameter that names no field, and a value that is no choice, change
      # nothing and make no fault.
      context.conn
      |> open(residents <> "?colour=tan&sex=nothing&page=x&sort=,")
      |> assert_has(row_of("Biscuit"))
    end

    test "writes a filter into the address, and keeps a parameter of another kind", context do
      lists = lists!(context.organisation, context.root)
      resident!(lists, context.options)
      resident!(lists, context.options, %{name: "Clover", sex: :female})

      # The form of the filters is Cinder's own.
      context.conn
      |> open(context.base <> "/residents?tab=kept")
      |> unwrap(fn view ->
        view
        |> element("#residents-filter-form")
        |> render_change(%{"filters" => %{"sex" => "female"}})

        path = Phoenix.LiveViewTest.assert_patch(view)
        assert path =~ "sex=female"
        assert path =~ "tab=kept"
        render_async(view)
      end)
      |> assert_has(row_of("Clover"))
      |> refute_has(row_of("Biscuit"))
    end

    test "says that the register is empty, or that nothing matches", context do
      lists = lists!(context.organisation, context.root)

      context.conn
      |> open(context.base <> "/residents")
      |> assert_has(main(), text: "The register has no resident yet. Add one with New resident.")

      resident!(lists, context.options)

      context.conn
      |> open(context.base <> "/residents?search=nobody")
      |> assert_has(main(), text: "No resident matches the search and the filters.")
      |> refute_has(main(), text: "The register has no resident yet.")
    end

    test "offers each species of the organisation as a filter", context do
      lists = lists!(context.organisation, context.root)
      resident!(lists, context.options)

      context.conn
      |> open(context.base <> "/residents")
      |> assert_has(main() |> field("Rabbit"))
      |> assert_has(main() |> field("Guinea pig"))
    end

    test "finds a resident by its name or by its markings", context do
      lists = lists!(context.organisation, context.root)
      resident!(lists, context.options, %{name: "Biscuit", markings: "Torn left ear"})
      resident!(lists, context.options, %{name: "Pepper"})
      residents = context.base <> "/residents"

      session =
        context.conn
        |> open(residents)
        |> assert_has(row_of("Biscuit"))
        |> assert_has(row_of("Pepper"))

      assert attribute(session, main() |> field("Search"), "placeholder") == "Name or markings"

      for {text, shown, hidden} <- [{"TORN", "Biscuit", "Pepper"}, {"pep", "Pepper", "Biscuit"}] do
        context.conn
        |> open(residents <> "?search=#{text}")
        |> assert_has(row_of(shown))
        |> refute_has(row_of(hidden))
      end
    end
  end

  describe "the form of a resident" do
    defp about(term), do: main() |> region("About") |> definition(term)
    defp stay(term), do: main() |> region("Stay") |> definition(term)

    test "says that a resident needs a species, when the list has none", context do
      context.conn
      |> open(context.base <> "/residents/new")
      |> assert_has(main(), text: "The list of species is empty")
    end

    test "records a new resident with its facts and its arrival", context do
      lists!(context.organisation, context.root)

      context.conn
      |> open(context.base <> "/residents/new")
      |> fill_in("Name", with: "Biscuit")
      |> select("Species", option: "Guinea pig")
      |> select("Sex", option: "Male")
      |> select("Desex status", option: "Desexed")
      |> fill_in("Date of birth", with: "2025-03-01")
      |> check("The date of birth is an estimate")
      |> select("Coat", option: "Rough")
      |> check("Abyssinian")
      |> check("White")
      |> check("Tan")
      |> select("How the resident came", option: "Surrender by an owner")
      |> fill_in("Date of the arrival", with: "2026-09-12")
      |> fill_in("Note about the arrival", with: "With his sister Pepper")
      |> click_button("Record the resident")
      |> loaded()
      |> assert_has(main() |> heading(level: 1), text: "Biscuit")
      |> standing("In care")
      |> assert_has(about("Desex status"), text: "Desexed")
      |> assert_has(about("Born"), text: "About 1 March 2025")
      |> assert_has(about("Breed"), text: "Abyssinian")
      |> assert_has(about("Colour"), text: "Tan, White")
      |> assert_has(about("Coat"), text: "Rough")
      |> assert_has(stay("Arrival"), text: "Surrender by an owner, 12 September 2026")
      |> assert_has(stay("Note about the arrival"), text: "With his sister Pepper")

      assert [resident] = Residents.residents!([load: [:name, :status]] ++ context.options)
      assert {resident.name, resident.status} == {"Biscuit", :in_care}
    end

    test "marks each field that the action refused, with its problem", context do
      # The browser sends each field of the form, an empty one too.
      session =
        context.conn
        |> open(context.base <> "/residents/new")
        |> unwrap(
          &render_submit(&1, "save", %{
            "resident" => %{"name" => "Pip", "species_id" => "", "arrival_kind" => "stray"}
          })
        )
        |> assert_has(main() |> alert(), text: "Species is required")

      species = main() |> field("Species")
      assert attribute(session, species, "aria-invalid") == "true"
      assert description(session, species) =~ "Species is required"
      assert attribute(session, main() |> field("Name"), "aria-invalid") == nil
    end

    test "puts today in the date of the arrival when a person chooses how it came", context do
      today = Date.to_iso8601(Rescord.Accounts.today(context.organisation))
      date = main() |> field("Date of the arrival")
      session = open(context.conn, context.base <> "/residents/new")
      refute value(session, date) == today

      session = select(session, "How the resident came", option: "Stray")
      assert value(session, date) == today

      # A date that the person typed stays.
      session =
        session
        |> fill_in("Date of the arrival", with: "2026-09-12")
        |> select("How the resident came", option: "Stray")

      assert value(session, date) == "2026-09-12"
    end

    test "records a resident that is expected, with only a species", context do
      lists!(context.organisation, context.root)

      context.conn
      |> open(context.base <> "/residents/new")
      |> select("Species", option: "Rabbit")
      |> click_button("Record the resident")
      |> loaded()
      |> assert_has(main() |> heading(level: 1), text: "A resident with no name")
      |> standing("Expected")
      |> assert_has(main() |> region("Stay") |> details("Record the arrival"))
    end

    test "says what is wrong, and keeps what the person typed", context do
      lists!(context.organisation, context.root)

      session =
        context.conn
        |> open(context.base <> "/residents/new")
        |> fill_in("Name", with: "Biscuit")
        |> select("Species", option: "Guinea pig")
        |> select("How the resident came", option: "Stray")
        |> fill_in("Date of the arrival", with: "")
        |> check("Rex")
        |> click_button("Record the resident")
        |> assert_has(main() |> alert(),
          text: "Arrived on is necessary with the kind of the arrival"
        )

      assert value(session, main() |> field("Name")) == "Biscuit"
      assert checked?(session, main() |> group("Breed") |> field("Rex"))
      assert Residents.residents!(context.options) == []
    end

    test "changes the facts of a resident, and the page then shows the names it had", context do
      lists = lists!(context.organisation, context.root)
      resident = resident!(lists, context.options, %{breed_ids: [lists.breed.rex]})
      breed = main() |> group("Breed")

      session =
        context.conn
        |> open(context.base <> "/residents/#{resident.id}/edit")
        # The arrival is not a part of a change.
        |> refute_has(main() |> group("The arrival"))

      assert value(session, main() |> field("Name")) == "Biscuit"
      assert checked?(session, breed |> field("Rex"))

      # PhoenixTest unticks a box only when the form has a hidden field of
      # its name, which a list of boxes has not: the test sends the form as
      # the browser does, with the boxes that are ticked.
      session
      |> unwrap(fn view ->
        view
        |> form("#resident",
          resident: %{name: "Bis", sex: "female", breed_ids: [lists.breed.sheltie]}
        )
        |> render_submit()
      end)
      |> loaded()
      |> assert_has(main() |> heading(level: 1), text: "Bis")
      |> assert_has(about("Sex"), text: "Female")
      |> assert_has(about("Breed"), text: "Sheltie")
      |> refute_has(about("Breed"), text: "Rex")
      |> assert_has(main() |> region("History") |> list("Names") |> item(~r/^Biscuit, from\b/))
    end

    test "takes the markings, and the page has their row only when there are some", context do
      lists = lists!(context.organisation, context.root)
      resident = resident!(lists, context.options)
      path = context.base <> "/residents/#{resident.id}"

      context.conn
      |> open(path)
      |> refute_has(about("Markings"))
      |> refute_has(main(), text: "Markings")

      session = open(context.conn, path <> "/edit")
      assert attribute(session, main() |> field("Markings"), "maxlength") == "300"

      session
      |> fill_in("Markings", with: " Torn left ear ")
      |> click_button("Save the changes")
      |> loaded()
      |> assert_has(about("Markings"), text: "Torn left ear")
      # No other fact changed.
      |> assert_has(main() |> heading(level: 1), text: "Biscuit")

      # The form has the markings, and a form with none takes them away.
      session = open(context.conn, path <> "/edit")
      assert value(session, main() |> field("Markings")) == "Torn left ear"

      session
      |> fill_in("Markings", with: "")
      |> click_button("Save the changes")
      |> loaded()
      |> refute_has(about("Markings"))
    end

    test "of a new resident takes the markings too", context do
      lists!(context.organisation, context.root)

      context.conn
      |> open(context.base <> "/residents/new")
      |> fill_in("Name", with: "Pepper")
      |> select("Species", option: "Guinea pig")
      |> fill_in("Markings", with: "White blaze on the nose")
      |> click_button("Record the resident")
      |> loaded()
      |> assert_has(about("Markings"), text: "White blaze on the nose")
    end

    test "does not open for a resident that is not there", context do
      for path <- ["/residents/#{Ash.UUID.generate()}", "/residents/not-an-id/edit"] do
        context.conn |> visit(context.base <> path) |> assert_path(context.base <> "/residents")
      end
    end
  end

  describe "the page of a resident" do
    setup context do
      lists = lists!(context.organisation, context.root)

      resident =
        Residents.register_resident!(
          %{name: "Caramel", species_id: lists.species.guinea_pig},
          context.options
        )

      {:ok, lists: lists, resident: resident, path: context.base <> "/residents/#{resident.id}"}
    end

    defp status_of(context) do
      {:ok, resident} = Residents.resident_with_facts(context.resident.id, context.options)
      resident.status
    end

    # A time some seconds ago, as a member types it: a local time of the
    # organisation.
    defp ago(context, seconds) do
      DateTime.utc_now()
      |> DateTime.add(-seconds, :second)
      |> DateTime.shift_zone!(context.organisation.time_zone)
      |> DateTime.to_naive()
      |> NaiveDateTime.truncate(:second)
      |> NaiveDateTime.to_iso8601()
    end

    defp status_at(context, instant) do
      {:ok, resident} =
        Residents.resident_with_facts(context.resident.id, [as_of: instant] ++ context.options)

      resident.status
    end

    defp stay_part, do: main() |> region("Stay")

    defp arrive(session, kind) do
      send_in(session, stay_part() |> details("Record the arrival"), fn part ->
        part
        |> select("How the resident came", option: kind)
        |> fill_in("Date", with: Date.to_iso8601(Date.utc_today()))
        |> click_button("Record the arrival")
      end)
    end

    defp go_away(session, fields) do
      send_in(session, stay_part() |> details("Mark as away for a time"), fn part ->
        fields
        |> Enum.reduce(part, fn {label, words}, part -> fill_in(part, label, with: words) end)
        |> click_button("Mark as away")
      end)
    end

    test "takes the time that the resident went away and came back", context do
      session = context.conn |> open(context.path) |> arrive("Stray")

      before = DateTime.utc_now()
      Process.sleep(2100)

      # The member says that the resident went away a second ago.
      session =
        go_away(session, [
          {"Where and why", "At the clinic"},
          {"When it went away, if not now", ago(context, 1)}
        ])

      away = DateTime.utc_now()
      assert status_at(context, before) == :in_care
      assert status_of(context) == :away
      Process.sleep(3100)

      # And that it came back a second ago.
      session =
        session
        |> fill_in("When it came back, if not now", with: ago(context, 1))
        |> click_button("Mark as back")
        |> loaded()

      assert status_at(context, away) == :away
      assert status_of(context) == :in_care

      # A time after now is refused.
      tomorrow =
        context.organisation |> Rescord.Accounts.today() |> Date.add(1) |> Date.to_iso8601()

      session
      |> go_away([
        {"Where and why", "A weekend"},
        {"When it went away, if not now", tomorrow <> "T08:00"}
      ])
      |> assert_has(main() |> alert(), text: "The time cannot be after now")

      assert status_of(context) == :in_care
    end

    test "follows the stay: the arrival, an absence, and the departure", context do
      context.conn
      |> open(context.path)
      |> standing("Expected")
      # A resident that is not here cannot be away, and cannot leave.
      |> refute_has(stay_part() |> details("Mark as away for a time"))
      |> refute_has(stay_part() |> details("Record the departure"))
      |> arrive("Stray")
      |> assert_has(status(), text: "The arrival is recorded.")
      |> assert_has(stay_part() |> definition("Arrival"), text: "Stray")
      |> refute_has(stay_part() |> details("Record the arrival"))
      |> then(fn session ->
        assert status_of(context) == :in_care
        session
      end)
      |> go_away([{"Where and why", "At the clinic"}])
      |> standing("Away for a time")
      |> assert_has(stay_part() |> definition("Away"), text: "At the clinic")
      |> then(fn session ->
        assert status_of(context) == :away
        session
      end)
      |> click_button("Mark as back")
      |> loaded()
      |> then(fn session ->
        assert status_of(context) == :in_care
        session
      end)
      |> send_in(stay_part() |> details("Record the departure"), fn part ->
        part
        |> select("How the resident left", option: "Transfer to another organisation")
        |> fill_in("Date", with: Date.to_iso8601(Date.utc_today()))
        |> fill_in("How and why", with: "To Banksia Road")
        |> click_button("Record the departure")
      end)
      |> standing("Left")
      |> assert_has(stay_part() |> definition("Departure"),
        text: "Transfer to another organisation"
      )
      |> assert_has(stay_part() |> definition("Note about the departure"),
        text: "To Banksia Road"
      )
      |> then(fn session ->
        assert status_of(context) == :left
        session
      end)
      |> click(
        stay_part()
        |> details("Withdraw the departure")
        |> button("Withdraw the departure")
      )
      |> loaded()
      |> standing("In care")

      assert status_of(context) == :in_care
    end

    test "says what is wrong with a date after today", context do
      context.conn
      |> open(context.path)
      |> send_in(stay_part() |> details("Record the arrival"), fn part ->
        part
        |> select("How the resident came", option: "Stray")
        |> fill_in("Date", with: Date.to_iso8601(Date.add(Date.utc_today(), 3)))
        |> click_button("Record the arrival")
      end)
      |> assert_has(main() |> alert(), text: "Arrived on cannot be after today")

      assert status_of(context) == :expected
    end

    test "adds an identifier, and removes it", context do
      identifiers = main() |> region("Identifiers")
      chip = identifiers |> item(~r/^Microchip: 956000012345678\b/)

      # A resident needs no identifier: the page has the form, and no
      # sentence about an identifier that is not there.
      session =
        context.conn
        |> open(context.path)
        |> assert_has(identifiers |> details("Add an identifier"))
        |> refute_has(main(), text: "No identifier")
        |> send_in(identifiers |> details("Add an identifier"), fn part ->
          part
          |> select("Kind", option: "Microchip")
          |> fill_in("Number or mark", with: "956000012345678")
          |> click_button("Add the identifier")
        end)
        |> assert_has(chip)

      session
      |> click(
        chip
        |> details("Remove the Microchip 956000012345678")
        |> button("Remove the Microchip 956000012345678")
      )
      |> loaded()
      |> refute_has(chip)
      |> refute_has(main(), text: "No identifier")
      |> assert_has(identifiers |> details("Add an identifier"))
      # An identifier that is not one of this resident does nothing.
      |> unwrap(&render_click(&1, "remove_identifier", %{"id" => Ash.UUID.generate()}))
      |> refute_has(main() |> alert())
    end

    test "has no section of identifiers when there is none to show or to add", context do
      admin = [actor: context.administrator, tenant: context.organisation]
      kinds = context.lists.identifier_kind
      identifiers = main() |> region("Identifiers")

      tagged = resident!(context.lists, context.options, %{name: "Biscuit"})

      Residents.add_identifier!(
        %{resident_id: tagged.id, kind_id: kinds.ear_tag, value: "WC-041"},
        context.options
      )

      # The refuge uses no identifier: an administrator retires each kind.
      {:ok, _} = Lists.retire_value(:identifier_kind, kinds.microchip, admin)
      {:ok, _} = Lists.retire_value(:identifier_kind, kinds.ear_tag, admin)

      context.conn
      |> open(context.path)
      |> refute_has(identifiers)
      |> refute_has(main(), text: "identifier")

      # A resident that has an identifier keeps it on its page, with no form.
      context.conn
      |> open(context.base <> "/residents/#{tagged.id}")
      |> assert_has(identifiers |> item(~r/^Ear tag: WC-041\b/))
      |> refute_has(identifiers |> details("Add an identifier"))
    end
  end
end
