defmodule Rescord.Journal.RecordMeasurementsTest do
  @moduledoc """
  Holds `Rescord.Journal.record_measurements/3` (issue 39): one kind of
  measurement for several residents in one transaction, all or nothing.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.Journal

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]

    {:ok,
     lists: lists,
     options: options,
     pip: resident!(lists, options, %{name: "Pip"}),
     fern: resident!(lists, options, %{name: "Fern"})}
  end

  defp shared(context) do
    %{
      measure_kind_id: context.lists.measure_kind.weight,
      unit_id: context.lists.unit.g,
      happened_at: DateTime.utc_now()
    }
  end

  defp weights(context, resident) do
    {:ok, entries} = Journal.entries(resident.id, context.options)

    for entry <- entries,
        entry.kind == :measurement,
        do: Decimal.to_string(entry.measurement.value)
  end

  test "writes a measurement for each row, with its note", context do
    rows = [
      %{resident_id: context.pip.id, value: "610", note: "After the feed."},
      %{resident_id: context.fern.id, value: "585", note: nil}
    ]

    assert {:ok, [pip, fern]} =
             Journal.record_measurements(shared(context), rows, context.options)

    assert pip.resident_id == context.pip.id
    assert pip.note == "After the feed."
    assert fern.resident_id == context.fern.id
    assert weights(context, context.pip) == ["610"]
    assert weights(context, context.fern) == ["585"]
  end

  test "writes nothing when one row is refused, and names its resident", context do
    rows = [
      %{resident_id: context.pip.id, value: "610", note: nil},
      %{resident_id: context.fern.id, value: "0", note: nil}
    ]

    fern = context.fern.id

    assert {:error, {^fern, error}} =
             Journal.record_measurements(shared(context), rows, context.options)

    assert Rescord.Accounts.error_messages(error) == ["Value must be more than 0"]
    assert weights(context, context.pip) == []
    assert weights(context, context.fern) == []
  end

  test "writes nothing for no row", context do
    assert {:ok, []} = Journal.record_measurements(shared(context), [], context.options)
  end
end
