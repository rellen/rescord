defmodule Rescord.BoostersTest do
  @moduledoc """
  Holds the booster of a vaccination (ADR 0134): the day the next one is
  due, the boosters that are due and that no later vaccination answers,
  their rows among the tasks of the first page, and the task that writes
  the vaccination when it is done.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Journal, Residents, Tasks}

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]

    {:ok,
     organisation: organisation,
     member: member,
     lists: lists,
     options: options,
     today: Accounts.today(organisation),
     biscuit: resident!(lists, options)}
  end

  # A vaccination `days` days ago, with its next due day `due` days from
  # today.
  defp vaccinate!(context, vaccine, days, due, resident \\ nil) do
    Journal.write_entry!(
      %{
        resident_id: (resident || context.biscuit).id,
        kind: :vaccination,
        vaccine: vaccine,
        happened_at: DateTime.add(DateTime.utc_now(), -days * 86_400),
        next_due_on: due && Date.add(context.today, due)
      },
      context.options
    )
  end

  defp due(context) do
    {:ok, due} = Journal.boosters_due(context.options)
    Enum.map(due, &{&1.resident.id, &1.vaccination.vaccine, &1.due_on})
  end

  defp booster_rows(context) do
    {:ok, %{rows: rows}} = Tasks.attention(:member, context.options)
    for %{kind: :booster} = row <- rows, do: row.vaccination.vaccine
  end

  describe "the next due day" do
    test "is after the day of the vaccination, and at most five years after it", context do
      assert {:error, error} =
               Journal.write_entry(
                 %{
                   resident_id: context.biscuit.id,
                   kind: :vaccination,
                   vaccine: "FVRCP",
                   next_due_on: context.today
                 },
                 context.options
               )

      assert Accounts.error_messages(error) == [
               "Next due on must be after the day of the vaccination"
             ]

      assert {:error, _error} =
               Journal.write_entry(
                 %{
                   resident_id: context.biscuit.id,
                   kind: :vaccination,
                   vaccine: "FVRCP",
                   next_due_on: Date.add(context.today, 5 * 366)
                 },
                 context.options
               )

      entry = vaccinate!(context, "FVRCP", 0, 365)
      {:ok, %{vaccination: vaccination}} = Journal.entry_with_facts(entry.id, context.options)
      assert vaccination.next_due_on == Date.add(context.today, 365)
    end
  end

  describe "a booster that is due" do
    test "is due on its day, and not before", context do
      vaccinate!(context, "FVRCP", 400, -35)
      vaccinate!(context, "Rabies", 10, 355)
      vaccinate!(context, "Leptospirosis", 30, nil)

      assert due(context) == [{context.biscuit.id, "FVRCP", Date.add(context.today, -35)}]
    end

    test "is answered by a later vaccination with the same vaccine, in any case", context do
      vaccinate!(context, "FVRCP", 400, -35)
      vaccinate!(context, "FeLV", 400, -30)
      vaccinate!(context, " fvrcp ", 2, 363)

      assert [{_id, "FeLV", _day}] = due(context)
      {:ok, vaccines} = Journal.vaccines_of(context.biscuit.id, context.options)
      assert vaccines == ["FeLV", "FVRCP"]
    end

    test "is not due for a resident that left", context do
      vaccinate!(context, "FVRCP", 400, -35)

      Residents.record_departure!(
        %{resident_id: context.biscuit.id, kind: :transfer_out, departed_on: context.today},
        context.options
      )

      assert due(context) == []
    end

    test "is a row among the tasks until a due task names it", context do
      entry = vaccinate!(context, "FVRCP", 400, -35)
      assert booster_rows(context) == ["FVRCP"]

      {:ok, %{vaccination: vaccination}} = Journal.entry_with_facts(entry.id, context.options)

      task =
        Tasks.plan_task!(
          %{
            title: "Vaccinate: FVRCP",
            vaccination_id: vaccination.id,
            resident_ids: [context.biscuit.id],
            due_at: DateTime.add(DateTime.utc_now(), -60)
          },
          context.options
        )

      assert booster_rows(context) == []
      {:ok, %{rows: rows}} = Tasks.attention(:member, context.options)
      assert Enum.any?(rows, &(&1.kind == :task and &1.record.id == task.id))

      # A role that cannot plan a task gets no row of a booster.
      Tasks.cancel_task!(task, context.options)
      assert booster_rows(context) == ["FVRCP"]
      assert {:ok, %{rows: []}} = Tasks.attention(nil, context.options)
    end

    test "its task writes the vaccination when it is done, which answers it", context do
      entry = vaccinate!(context, "FVRCP", 400, -35)
      {:ok, %{vaccination: vaccination}} = Journal.entry_with_facts(entry.id, context.options)

      task =
        Tasks.plan_task!(
          %{
            title: "Vaccinate: FVRCP",
            vaccination_id: vaccination.id,
            resident_ids: [context.biscuit.id],
            due_at: DateTime.add(DateTime.utc_now(), -60)
          },
          context.options
        )

      assert Tasks.role_can_complete?(:member, task)
      Tasks.complete_task!(task, context.options)

      {:ok, entries} = Journal.entries(context.biscuit.id, context.options)

      assert [%{kind: :vaccination, vaccination: %{vaccine: "FVRCP", next_due_on: nil}} | _] =
               entries

      assert due(context) == []
      assert booster_rows(context) == []
    end
  end
end
