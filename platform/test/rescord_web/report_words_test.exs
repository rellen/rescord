defmodule RescordWeb.ReportWordsTest do
  @moduledoc """
  Holds the words of the reports (ADR 0076): `RescordWeb.ReportWords` turns
  the facts of each report of the refuge Wattle Creek into the text that
  its template shows.

  The test creates an organisation, so it does not run beside others (see
  `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.StorageFixtures

  alias Rescord.Reports.Facts
  alias RescordWeb.{ReportWords, ResidentWords}

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    disk_store!(tmp_dir)
    {:ok, Rescord.ReportsFixtures.refuge!()}
  end

  # The data of a report as its template gets it.
  defp data(context, report, arguments \\ %{}) do
    now = DateTime.utc_now()
    {:ok, facts} = Facts.read(report, arguments, context.options, now)

    ReportWords.data(
      report,
      facts
      |> Map.delete(:files)
      |> Map.merge(%{
        organisation: context.organisation,
        made_at: now,
        paper: arguments[:paper] || context.organisation.paper_size
      })
    )
  end

  defp value(rows, label), do: Enum.find_value(rows, &(&1.label == label && &1.value))
  defp date(context, days_ago), do: ResidentWords.date(Date.add(context.today, -days_ago))

  test "the module of the configuration words each report", context do
    assert Rescord.Reports.Wording.module() == ReportWords
    assert Enum.sort(ReportWords.reports()) == Enum.sort(Rescord.Reports.reports())

    frame = data(context, :housing).frame
    assert frame.organisation == "Wattle Creek"
    assert frame.title == "Housing"
    assert frame.made =~ ~r/^Made on \d{1,2} \w+ \d{4}, \d{1,2}:\d\d (am|pm)$/
    assert %NaiveDateTime{} = frame.date
  end

  test "the frame names the paper as Typst does, and each paper has a name", context do
    assert data(context, :housing).frame.paper == "a4"
    assert data(context, :housing, %{paper: :us_letter}).frame.paper == "us-letter"

    assert ReportWords.paper_options() == [{"A4", "a4"}, {"US Letter", "us_letter"}]

    assert Enum.map(Rescord.Accounts.paper_sizes(), &ReportWords.paper_name/1) ==
             ["A4", "US Letter"]

    for {_name, value} <- ReportWords.paper_options() do
      assert Rescord.Accounts.paper_size(value)
    end
  end

  test "a report has the dates of the locale of its organisation", context do
    assert RescordWeb.Locale.current() == "en-AU"
    assert data(context, :housing).frame.subtitle =~ ~r/^Who lives where on \d{1,2} \w+ \d{4}$/

    american = %{context | organisation: %{context.organisation | locale: "en-US"}}
    assert data(american, :housing).frame.subtitle =~ ~r/^Who lives where on \w+ \d{1,2}, \d{4}$/
    assert data(american, :housing).frame.made =~ ~r/ (AM|PM)$/

    # The words leave the locale of the process as it was.
    assert RescordWeb.Locale.current() == "en-AU"
  end

  test "the record of a resident", context do
    arguments = %{resident_id: context.residents.biscuit.id, journal: :all, photos: true}
    record = data(context, :resident_record, arguments)

    assert record.frame.title == "Record of Biscuit"
    assert record.frame.subtitle == "With its journal and its photos"
    assert record.name == "Biscuit"
    assert record.status == "In care"
    assert record.photo == "photos/profile.webp"
    assert value(record.about, "Species") == "Guinea pig"
    assert value(record.about, "Desex status") == "Desexed"
    assert value(record.about, "Colour") == "Tan, White"
    assert value(record.about, "Markings") == "Torn left ear"
    assert value(record.stay, "Lives in") == "Main shed › Pen 3"
    assert value(record.stay, "Arrival") == "Surrender by an owner, #{date(context, 64)}"
    assert value(record.relations, "Group") == "Biscuit and Pepper"
    assert %{kind: "Ear tag", value: "WC-041"} in record.identifiers
    assert [%{words: "Weight: 950 g"}] = record.measurements
    assert record.journal.title == "Journal"
    assert "Behaviour" in Enum.map(record.journal.entries, & &1.kind)
    assert length(record.photos) == 3
    assert "After the desexing" in Enum.map(record.photos, & &1.caption)
    assert record.more_photos == nil

    medical = data(context, :resident_record, %{arguments | journal: :medical, photos: false})
    assert medical.frame.subtitle == "With its medical history"
    assert medical.journal.title == "Medical history"
    refute "Behaviour" in Enum.map(medical.journal.entries, & &1.kind)
    assert length(medical.journal.entries) < length(record.journal.entries)
    assert medical.photos == []

    plain = data(context, :resident_record, %{arguments | journal: :none, photos: false})
    assert plain.frame.subtitle == nil
    assert plain.journal == nil
  end

  test "the cage card", context do
    card = data(context, :cage_card, %{resident_id: context.residents.biscuit.id})

    assert card.frame.title == "Cage card of Biscuit"
    assert card.species == "Guinea pig"
    assert card.away == nil
    assert value(card.about, "Lives in") == "Main shed › Pen 3"
    assert value(card.about, "Markings") == "Torn left ear"
    assert card.measurements == ["Weight: 950 g"]

    assert [%{title: "Feed hay and pellets", when: "Each day at 8:00 am and 5:30 pm"}] =
             card.routines

    away = data(context, :cage_card, %{resident_id: context.residents.juniper.id})
    assert away.status == "Away for a time"
    assert is_binary(away.away)
    assert away.photo == nil
    assert away.routines == []
    # A resident with no markings has no row for them, on the card and in
    # the record.
    refute "Markings" in Enum.map(away.about, & &1.label)

    arguments = %{resident_id: context.residents.juniper.id, journal: :none, photos: false}
    plain = data(context, :resident_record, arguments)
    refute "Markings" in Enum.map(plain.about, & &1.label)
  end

  test "the health summary of the record and the cage card (issue 44)", context do
    id = context.residents.biscuit.id

    Rescord.Journal.record_allergy!(
      %{resident_id: id, substance: "Chicken", category: :food, reaction: "Hives", severe: true},
      context.options
    )

    Rescord.Journal.write_entry!(
      %{
        resident_id: id,
        kind: :prescription,
        medication: "Meloxicam",
        dose: "0.1 ml once a day",
        course: :long_term
      },
      context.options
    )

    record = data(context, :resident_record, %{resident_id: id, journal: :none, photos: false})
    lists = Map.new(record.summary.lists, &{&1.title, &1})

    assert record.summary.on ==
             "As of #{ResidentWords.date(Rescord.Accounts.today(context.organisation))}"

    assert lists["Conditions"].lines == ["Respiratory infection"]
    assert lists["Medication today"].lines == ["Meloxicam, 0.1 ml once a day, long-term"]
    assert lists["Allergies and reactions"].lines == ["Chicken (severe): food · Hives"]
    assert lists["Vaccinations"].lines == ["Calicivirus RHDV2, #{date(context, 30)}"]

    card = data(context, :cage_card, %{resident_id: id})
    assert card.allergies == "Allergies: Chicken (severe)"
    assert card.severe
    # The card shows the allergies as an alert, and not again in the list.
    assert Enum.map(card.summary.lists, & &1.title) ==
             ["Conditions", "Medication today", "Vaccinations"]

    assert %{lines: ["Meloxicam, long-term"]} =
             Enum.find(card.summary.lists, &(&1.title == "Medication today"))

    none = data(context, :cage_card, %{resident_id: context.residents.juniper.id})
    assert none.allergies == "Allergies: none known"
    refute none.severe
    assert Enum.all?(none.summary.lists, &(&1.lines == [] and is_nil(&1.more)))
  end

  test "the register", context do
    register = data(context, :register)

    assert register.frame.subtitle == "The residents in care today, #{date(context, 0)}"

    assert register.counts == [
             %{label: "Residents", value: "7"},
             %{label: "Guinea pig", value: "5"},
             %{label: "Rabbit", value: "2"},
             %{label: "Away for a time", value: "1"}
           ]

    assert Enum.map(register.rows, & &1.name) ==
             ~w(Biscuit Clover Hazel Juniper Pepper Pip Squeak)

    biscuit = hd(register.rows)
    assert biscuit.identifiers == ["Ear tag: WC-041", "Microchip: 956000012345678"]
    assert register.with_identifiers
    assert biscuit.sex == "Male, desexed"
    assert biscuit.arrived == "#{date(context, 64)}, surrender by an owner"
    assert biscuit.place == "Main shed › Pen 3"

    juniper = Enum.find(register.rows, &(&1.name == "Juniper"))
    assert juniper.status == "Away for a time"
    assert juniper.born == nil

    past = data(context, :register, %{on: Date.add(context.today, -15)})
    assert past.frame.subtitle == "The residents in care at the end of #{date(context, 15)}"

    # A resident needs no identifier. When no resident of the register has
    # one, the register has no column for them.
    for identifier <- Ash.read!(Rescord.Residents.ResidentIdentifier, context.options) do
      Rescord.Residents.remove_identifier!(identifier, context.options)
    end

    plain = data(context, :register)
    refute plain.with_identifiers
    assert Enum.all?(plain.rows, &(&1.identifiers == []))
    assert Enum.map(plain.rows, & &1.name) == Enum.map(register.rows, & &1.name)
  end

  test "the arrivals and the departures", context do
    movements =
      data(context, :movements, %{from: Date.add(context.today, -90), to: context.today})

    assert movements.frame.subtitle == "From #{date(context, 90)} to #{date(context, 0)}"

    assert movements.summary == [
             %{label: "In care at the start", value: "0"},
             %{label: "Arrivals", value: "8"},
             %{label: "Departures", value: "1"},
             %{label: "In care at the end", value: "7"}
           ]

    assert hd(movements.arrivals_by_kind) == %{label: "Surrender by an owner", value: "3"}

    assert movements.arrivals_by_species == [
             %{label: "Guinea pig", value: "6"},
             %{label: "Rabbit", value: "2"}
           ]

    assert Enum.map(movements.arrivals, & &1.name) ==
             ~w(Maple Biscuit Pepper Hazel Clover Pip Squeak Juniper)

    assert [maple] = movements.departures
    assert maple.kind == "Transfer to another organisation"
    assert maple.stay == "74 days"
    assert maple.date == date(context, 6)
  end

  test "the tasks of the day", context do
    sheet = data(context, :task_sheet)

    assert sheet.frame.title == "Tasks of the day"
    assert [%{title: "Trim the nails of Biscuit", done: false}] = sheet.late

    # The routine makes its tasks from now on, so the sheet of today has
    # two, one or none of them: the time of the test decides. The tasks that
    # the refuge planned are there at each time of the day.
    {fed, planned} = Enum.split_with(sheet.tasks, &(&1.title == "Feed hay and pellets"))

    assert Enum.map(planned, & &1.title) == [
             "Check the water bottles",
             "Give Doxycycline",
             "Collect Juniper from the vet",
             "Lock the shed"
           ]

    assert length(fed) <= 2
    assert Enum.all?(fed, &(&1[:for] == "Biscuit and Pepper" and &1.kind == "Feed"))

    assert %{done: true, state: "Done", kind: "Clean"} = hd(planned)
    # No task of the refuge is urgent (ADR 0140).
    assert Enum.all?(sheet.tasks, &is_nil(&1.urgent))
    dose = Enum.find(sheet.tasks, &(&1.title == "Give Doxycycline"))
    assert dose.who == "mel@example.org"
    assert dose[:for] == "Biscuit"
    assert Enum.find(sheet.tasks, &(&1.title == "Lock the shed")).who == "Anybody"

    tomorrow = data(context, :task_sheet, %{on: Date.add(context.today, 1)})
    assert tomorrow.late == []

    assert Enum.map(tomorrow.tasks, & &1.title) == [
             "Feed hay and pellets",
             "Feed hay and pellets"
           ]
  end

  test "the stock", context do
    stock = data(context, :stock)

    assert Enum.map(stock.attention, &{&1.item, &1.words}) == [
             {"Doxycycline 50 mg/ml", "Has stock past its expiry date"},
             {"Guinea pig pellets", "Has stock that expires soon"},
             {"Meadow hay", "Order more"}
           ]

    assert Enum.map(stock.categories, & &1.name) == ["Bedding", "Food", "Medication"]

    [%{items: [liners]}, %{items: [pellets, hay]}, _medication] = stock.categories
    assert %{name: "Fleece liners", level: "0", states: "None in stock", lots: []} = liners
    assert %{level: "14 kg", reorder: "5 kg"} = pellets

    assert [%{name: "Lot P-61", state: "Expires soon"}, %{name: "Lot P-77", state: nil}] =
             pellets.lots

    assert [%{expires: "No expiry date", places: [%{place: "Main shed"}]}] = hay.lots
  end

  test "the housing", context do
    housing = data(context, :housing)

    assert housing.total == "6 residents in 6 locations"

    assert Enum.map(housing.rows, &{&1.depth, &1.name, &1.count}) == [
             {0, "Main shed", "5 of 12"},
             {1, "Pen 1", "3 of 2"},
             {1, "Pen 2", "0 of 2"},
             {1, "Pen 3", "2 of 4"},
             {0, "Quarantine cottage", "1"},
             {1, "Isolation room", "1 of 1"}
           ]

    pen_1 = Enum.find(housing.rows, &(&1.name == "Pen 1"))
    assert pen_1.over
    assert pen_1.residents == ~w(Hazel Pip Squeak)

    pen_3 = Enum.find(housing.rows, &(&1.name == "Pen 3"))
    assert pen_3.groups == [%{name: "Biscuit and Pepper", members: ~w(Biscuit Pepper)}]
    assert housing.unplaced == ["Clover"]
  end

  test "the expenses of a period, for a person who manages them", context do
    period = %{from: Date.add(context.today, -30), to: context.today}
    expenses = data(%{context | options: context.admin}, :expenses, period)

    assert expenses.frame.title == "Expenses"
    assert expenses.frame.subtitle == "From #{date(context, 30)} to #{date(context, 0)}"
    assert expenses.scope == "Each expense of the organisation with a payment in these days."

    assert value(expenses.summary, "Expenses in these days") == "5"
    assert value(expenses.summary, "Approved or paid back") == "$312.20"
    assert value(expenses.summary, "GST in approved or paid back") == "$25.55"
    assert value(expenses.summary, "Wait for a decision") == "$42.50"
    assert value(expenses.summary, "To pay back now") == "$186.00"

    assert expenses.by_state == [
             %{label: "Waits for a decision", count: "1", amount: "$42.50", tax: "$0.00"},
             %{label: "To pay back", count: "1", amount: "$186.00", tax: "$16.91"},
             %{label: "Approved", count: "1", amount: "$95.00", tax: "$8.64"},
             %{label: "Paid back", count: "1", amount: "$31.20", tax: "$0.00"},
             %{label: "Declined", count: "1", amount: "$60.00", tax: "$0.00"}
           ]

    assert expenses.by_category == [
             %{label: "Feed", count: "2", amount: "$126.20", tax: "$8.64"},
             %{label: "Veterinary", count: "1", amount: "$186.00", tax: "$16.91"}
           ]

    assert expenses.owed == [
             %{label: "mel@example.org", count: "1", amount: "$186.00", tax: "$16.91"}
           ]

    # The newest payment is first.
    assert Enum.map(expenses.expenses, & &1.description) == [
             "Guinea pig pellets",
             "Fuel for the vet run",
             "Vet consult for Biscuit",
             "A new carrier",
             "Meadow hay, 10 bags"
           ]

    vet = Enum.find(expenses.expenses, &(&1.description == "Vet consult for Biscuit"))

    assert %{
             date: date(context, 5),
             payee: "Northside Vet Clinic",
             category: "Veterinary",
             resident: "Biscuit",
             paid_by: "mel@example.org",
             state: "To pay back",
             receipts: "1",
             amount: "$186.00",
             tax: "$16.91"
           } == Map.delete(vet, :description) |> Map.delete(:number)

    assert vet.number =~ ~r/^\d+$/

    hay = Enum.find(expenses.expenses, &(&1.description == "Meadow hay, 10 bags"))
    assert %{paid_by: "Wattle Creek", state: "Approved", resident: nil, receipts: "0"} = hay
    assert hay.tax == "$8.64"

    # The name of the tax is the head of its column. An expense with no tax
    # has no text there.
    assert expenses.tax == "GST"
    assert Enum.find(expenses.expenses, &(&1.description == "Guinea pig pellets")).tax == nil
  end

  test "the expenses of a period hold only what the person reads", context do
    period = %{from: Date.add(context.today, -30), to: context.today}
    expenses = data(context, :expenses, period)

    assert expenses.scope =~ "Only the expenses that mel@example.org recorded or paid."
    assert value(expenses.summary, "Expenses in these days") == "3"

    assert Enum.sort(Enum.map(expenses.expenses, & &1.description)) == [
             "A new carrier",
             "Fuel for the vet run",
             "Vet consult for Biscuit"
           ]

    assert expenses.owed == [
             %{label: "mel@example.org", count: "1", amount: "$186.00", tax: "$16.91"}
           ]

    # A period with no expense, and what the organisation owes now is still there.
    old = %{from: Date.add(context.today, -60), to: Date.add(context.today, -40)}
    none = data(context, :expenses, old)
    assert none.expenses == []
    assert none.by_state == []
    assert value(none.summary, "Approved or paid back") == "$0.00"

    assert none.owed == [
             %{label: "mel@example.org", count: "1", amount: "$186.00", tax: "$16.91"}
           ]
  end

  test "the expenses of a period have the tax while an expense holds one", context do
    period = %{from: Date.add(context.today, -30), to: context.today}

    organisation =
      Rescord.Accounts.set_organisation_tax_name!(context.organisation, nil,
        actor: context.administrator
      )

    admin = [actor: context.administrator, tenant: organisation]
    context = %{context | organisation: organisation, options: admin}

    # The organisation names no tax now. An old expense keeps its tax, and
    # the report names it with a general word.
    kept = data(context, :expenses, period)
    assert kept.tax == "Tax"
    assert value(kept.summary, "Tax in approved or paid back") == "$25.55"

    for expense <- Rescord.Expenses.expenses!(admin), expense.tax do
      Rescord.Expenses.set_expense_tax!(expense, nil, admin)
    end

    # With no name and no tax on an expense, the report has no tax.
    none = data(context, :expenses, period)
    assert none.tax == nil
    refute Enum.any?(none.summary, &(&1.label =~ "Tax"))
    assert Enum.all?(none.expenses, &is_nil(&1.tax))
    assert value(none.summary, "Approved or paid back") == "$312.20"
  end
end
