defmodule Rescord.ChosenResidentsTest do
  @moduledoc """
  Holds the acts on several residents that a person chose in the list
  (issue 49, ADR 0137): `Rescord.Residents.put_in_group/3` and
  `Rescord.Locations.place_residents/4`. Each runs the act of one resident
  for each, in one transaction with one correlation id, all or nothing.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Locations, Residents}
  alias Rescord.Residents.Errors.ResidentRefused

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    admin = [actor: administrator, tenant: organisation]
    options = [actor: member, tenant: organisation]
    pig = fn name -> resident!(lists, options, %{name: name, sex: :female}) end

    {:ok,
     organisation: organisation,
     administrator: administrator,
     member: member,
     lists: lists,
     admin: admin,
     options: options,
     pen: Locations.add_location!(%{name: "Pen 2"}, admin),
     fern: pig.("Fern"),
     sage: pig.("Sage"),
     basil: pig.("Basil")}
  end

  # The ids of the residents of a group.
  defp members(group, options) do
    {:ok, group} = Residents.group(group.id, [load: [:members]] ++ options)
    Enum.map(group.members, & &1.resident_id)
  end

  # The correlation id of each row of the memberships of the groups: a
  # temporal table keeps each version as a row (ADR 0012).
  defp correlations(organisation) do
    Rescord.Repo.query!(
      ~s(select correlation_id::text from "org_#{organisation.id}"."group_members")
    ).rows
    |> List.flatten()
  end

  describe "put_in_group/3" do
    test "puts each chosen resident in the group, in one piece of work, and leaves one in it",
         context do
      group =
        Residents.form_group!(
          %{name: "Litter 4", resident_ids: [context.fern.id]},
          context.options
        )

      before = correlations(context.organisation)

      assert {:ok, %{put: 2, already: 1}} =
               Residents.put_in_group(
                 group.id,
                 [context.fern.id, context.sage.id, context.basil.id],
                 context.options
               )

      assert Enum.sort(members(group, context.options)) ==
               Enum.sort([context.fern.id, context.sage.id, context.basil.id])

      # The two joins of the press have one correlation id (ADR 0101).
      assert [_one, _two] = new = correlations(context.organisation) -- before
      assert [_id] = Enum.uniq(new)
    end

    test "is refused to a role with no power over the residents", context do
      group = Residents.form_group!(%{name: "Litter 4"}, context.options)
      {:ok, reader} = Accounts.define_role(%{name: "Reader", powers: []}, context.admin)
      {_, user} = member!(context.organisation, :member, context.administrator)
      {:ok, record} = Accounts.member_of_user(user.id, context.admin)
      {:ok, _} = Accounts.set_member_role(record, reader.id, context.admin)
      options = [actor: user, tenant: context.organisation]

      assert {:error, %Ash.Error.Forbidden{}} =
               Residents.put_in_group(group.id, [context.fern.id], options)

      assert members(group, context.options) == []
    end

    test "ignores an id that names no resident", context do
      group = Residents.form_group!(%{name: "Litter 4"}, context.options)

      assert {:ok, %{put: 1, already: 0}} =
               Residents.put_in_group(
                 group.id,
                 [context.fern.id, Ecto.UUID.generate()],
                 context.options
               )
    end
  end

  describe "place_residents/4" do
    test "moves a resident with a placement, and gives one to a resident with none", context do
      other = Locations.add_location!(%{name: "Pen 1"}, context.admin)
      {:ok, _} = Locations.settle({:resident, context.fern.id}, other.id, context.options)

      assert {:ok, 2} =
               Locations.place_residents(
                 [context.fern.id, context.sage.id],
                 context.pen.id,
                 nil,
                 context.options
               )

      for resident <- [context.fern, context.sage] do
        assert {:ok, [%{location: %{id: id}, with: :own}]} =
                 Locations.home(resident.id, context.options)

        assert id == context.pen.id
      end
    end

    test "gives a resident that lives with its group a place of its own; the group stays",
         context do
      other = Locations.add_location!(%{name: "Pen 1"}, context.admin)

      group =
        Residents.form_group!(
          %{resident_ids: [context.fern.id, context.sage.id]},
          context.options
        )

      {:ok, _} = Locations.settle({:group, group.id}, other.id, context.options)

      assert {:ok, 1} =
               Locations.place_residents([context.fern.id], context.pen.id, nil, context.options)

      assert {:ok, [%{location: %{id: pen}, with: :own}]} =
               Locations.home(context.fern.id, context.options)

      assert pen == context.pen.id

      assert {:ok, [%{location: %{id: stays}}]} = Locations.home(context.sage.id, context.options)
      assert stays == other.id
    end

    test "is all or nothing: a resident that the database refuses moves none", context do
      # Acorn was there before the instant of the move, and Zinnia came
      # after it: a resident has no place before it is in the register,
      # which the database holds at the commit.
      acorn = resident!(context.lists, context.options, %{name: "Acorn", sex: :female})
      between = DateTime.utc_now()
      zinnia = resident!(context.lists, context.options, %{name: "Zinnia", sex: :female})

      assert {:error, _error} =
               Locations.place_residents(
                 [zinnia.id, acorn.id],
                 context.pen.id,
                 between,
                 context.options
               )

      assert {:ok, []} = Locations.home(acorn.id, context.options)
    end
  end

  test "a refusal of one resident names it, and says that none changed" do
    error = ResidentRefused.exception(resident: "Zinnia", reasons: ["You cannot do that"])
    assert Accounts.error_messages(error) == ["Zinnia: You cannot do that. No resident changed"]

    nameless = ResidentRefused.exception(resident: nil, reasons: [])

    assert Accounts.error_messages(nameless) == [
             "A resident with no name could not be changed, so no resident changed"
           ]
  end
end
