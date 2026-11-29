defmodule Rescord.ResidentNowTest do
  @moduledoc """
  Holds what the Now block of a resident reads (issue 43): the tasks of
  one resident, with those of its groups and of where it lives, and the
  medication that runs today with the doses given.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, ClockFixtures, Journal, Locations, Residents, Tasks}

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]
    ClockFixtures.clear_of_midnight(organisation)

    {:ok,
     organisation: organisation,
     member: member,
     lists: lists,
     options: options,
     admin: [actor: administrator, tenant: organisation],
     today: Accounts.today(organisation),
     biscuit: resident!(lists, options),
     pepper: resident!(lists, options)}
  end

  defp at(context, date, time) do
    {:ok, instant} =
      Accounts.local_instant(context.organisation, "#{Date.to_iso8601(date)}T#{time}")

    instant
  end

  defp plan!(context, title, due_at, subjects) do
    Tasks.plan_task!(Map.merge(%{title: title, due_at: due_at}, subjects), context.options)
  end

  defp titles(context, more \\ []) do
    {:ok, rows} = Tasks.of_resident(context.biscuit.id, context.today, more ++ context.options)
    Enum.map(rows, &{&1.task.title, &1.via && (Map.get(&1.via, :name) || &1.via.id)})
  end

  test "the tasks of a resident: today's, and the ones still due of earlier days", context do
    yesterday = Date.add(context.today, -1)
    biscuit = %{resident_ids: [context.biscuit.id]}

    plan!(context, "Weigh", at(context, yesterday, "09:00"), biscuit)
    done = plan!(context, "Old and done", at(context, yesterday, "08:00"), biscuit)
    Tasks.complete_task!(done, context.options)
    plan!(context, "Feed", at(context, context.today, "17:00"), biscuit)
    plan!(context, "Brush", at(context, context.today, "08:00"), biscuit)
    plan!(context, "Tomorrow", at(context, Date.add(context.today, 1), "08:00"), biscuit)

    plan!(context, "Pepper's", at(context, context.today, "08:00"), %{
      resident_ids: [context.pepper.id]
    })

    assert titles(context) == [{"Weigh", nil}, {"Brush", nil}, {"Feed", nil}]
  end

  test "the tasks of its groups and of where it lives come too, with where from", context do
    group =
      Residents.form_group!(
        %{name: "Goat herd", resident_ids: [context.biscuit.id, context.pepper.id]},
        context.options
      )

    barn = Locations.add_location!(%{name: "Barn"}, context.admin)
    noon = at(context, context.today, "12:00")

    plan!(context, "Herd", noon, %{group_ids: [group.id]})
    plan!(context, "Sweep", noon, %{location_ids: [barn.id]})
    plan!(context, "Both", noon, %{resident_ids: [context.biscuit.id], group_ids: [group.id]})

    assert titles(context) == [{"Both", nil}]

    assert titles(context, group_ids: [group.id], location_ids: [barn.id]) ==
             [{"Both", nil}, {"Herd", "Goat herd"}, {"Sweep", "Barn"}]
  end

  test "the medication that runs today, with the doses given", context do
    write = fn attributes ->
      Journal.write_entry!(Map.put(attributes, :resident_id, context.biscuit.id), context.options)
    end

    running = write.(%{kind: :prescription, medication: "Meloxicam", course: :long_term})

    write.(%{
      kind: :prescription,
      medication: "Doxycycline",
      course: :short,
      starts_on: Date.add(context.today, -10),
      ends_on: Date.add(context.today, -2)
    })

    {:ok, %{prescription: prescription}} = Journal.entry_with_facts(running.id, context.options)

    write.(%{
      kind: :dose,
      prescription_id: prescription.id,
      happened_at: DateTime.add(at(context, context.today, "00:00"), -3600)
    })

    {:ok, [none_today]} = Journal.medication(context.biscuit.id, context.today, context.options)
    assert none_today.prescription.medication == "Meloxicam"
    assert none_today.given_today == []
    assert %{author_id: author} = none_today.newest
    assert author == context.member.id

    given = write.(%{kind: :dose, prescription_id: prescription.id})
    {:ok, [today]} = Journal.medication(context.biscuit.id, context.today, context.options)
    assert today.given_today == [given.happened_at]
    assert today.newest.at == given.happened_at
  end
end
