defmodule Rescord.IntakeTest do
  @moduledoc """
  Holds the lines of "To finish the intake" (issue 43, ADR 0136): when each
  shows and goes, when the section has none, and what a role without the
  power does not see.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Intake, Journal, Lists, Locations, Residents, Tasks}

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    lists = lists!(organisation, root)
    admin = [actor: administrator, tenant: organisation]

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     lists: lists,
     admin: admin,
     today: Accounts.today(organisation),
     biscuit: resident!(lists, admin)}
  end

  defp role(context, user) do
    {:ok, _organisation, member} =
      Accounts.organisation_for(user, context.organisation.short_name)

    Accounts.role_in(user, member)
  end

  defp steps(context, user \\ nil, resident \\ nil) do
    user = user || context.administrator
    options = [actor: user, tenant: context.organisation]

    {:ok, %{} = resident} =
      Residents.resident_with_facts((resident || context.biscuit).id, options)

    {:ok, steps} = Intake.steps(resident, [role: role(context, user)] ++ options)
    steps
  end

  test "each line goes when its record is there", context do
    # No location yet, and no other resident has an identifier.
    assert steps(context) == [:weight, :photo, :examination, :routines]

    barn = Locations.add_location!(%{name: "Barn"}, context.admin)
    assert :place in steps(context)
    {:ok, _} = Locations.settle({:resident, context.biscuit.id}, barn.id, context.admin)
    refute :place in steps(context)

    pepper = resident!(context.lists, context.admin, %{name: "Pepper"})

    Residents.add_identifier!(
      %{resident_id: pepper.id, kind_id: context.lists.identifier_kind.microchip, value: "985"},
      context.admin
    )

    assert :identifier in steps(context)

    Residents.add_identifier!(
      %{
        resident_id: context.biscuit.id,
        kind_id: context.lists.identifier_kind.microchip,
        value: "986"
      },
      context.admin
    )

    refute :identifier in steps(context)

    # A temperature is no weight: the line stays until a mass.
    write = fn facts ->
      Journal.write_entry!(Map.put(facts, :resident_id, context.biscuit.id), context.admin)
    end

    write.(%{
      kind: :measurement,
      measure_kind_id: context.lists.measure_kind.temperature,
      value: "38.5"
    })

    assert :weight in steps(context)

    write.(%{
      kind: :measurement,
      measure_kind_id: context.lists.measure_kind.weight,
      value: "4.2",
      unit_id: context.lists.unit.kg
    })

    refute :weight in steps(context)

    write.(%{kind: :examination, note: "Bright and alert"})
    refute :examination in steps(context)

    group =
      Residents.form_group!(
        %{name: "Litter 4", resident_ids: [context.biscuit.id]},
        context.admin
      )

    Tasks.start_routine!(
      %{
        title: "Feed the litter",
        pattern: :daily,
        starts_on: context.today,
        times: [~T[08:00:00]],
        group_ids: [group.id]
      },
      context.admin
    )

    assert steps(context) == [:photo]
  end

  test "shows only while the resident is expected or new", context do
    old =
      resident!(context.lists, context.admin, %{
        name: "Old Tom",
        arrived_on: Date.add(context.today, -(Intake.window() + 1))
      })

    assert steps(context, nil, old) == []

    expected =
      Residents.register_resident!(
        %{name: "Coming", species_id: context.lists.species.rabbit, sex: :female},
        context.admin
      )

    assert :photo in steps(context, nil, expected)

    {:ok, _} =
      Residents.record_departure(
        %{resident_id: context.biscuit.id, kind: :release, departed_on: context.today},
        context.admin
      )

    assert steps(context) == []
  end

  test "leaves out the identifier when no kind of identifier is in use", context do
    pepper = resident!(context.lists, context.admin, %{name: "Pepper"})
    kinds = context.lists.identifier_kind

    Residents.add_identifier!(
      %{resident_id: pepper.id, kind_id: kinds.microchip, value: "985"},
      context.admin
    )

    assert :identifier in steps(context)

    {:ok, _} = Lists.retire_value(:identifier_kind, kinds.microchip, context.admin)
    {:ok, _} = Lists.retire_value(:identifier_kind, kinds.ear_tag, context.admin)

    refute :identifier in steps(context)
  end

  test "a role leaves out each line that it cannot do", context do
    {:ok, role} = Accounts.define_role(%{name: "Reader", powers: []}, context.admin)
    {membership, reader} = member!(context.organisation, :member, context.administrator)
    {:ok, _member} = Accounts.set_member_role(membership, role.id, context.admin)

    assert steps(context, reader) == []
  end
end
