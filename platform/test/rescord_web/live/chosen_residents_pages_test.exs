defmodule RescordWeb.ChosenResidentsPagesTest do
  @moduledoc """
  Holds the bar of the chosen residents on the residents page (issue 49,
  ADR 0137): put them in a group, move them, a refusal that changes
  nothing, and who gets the boxes. The tests find what a person finds
  (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest, only: [element: 2, render_async: 1, render_click: 1]

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Locations, Residents}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    admin = [actor: administrator, tenant: organisation]
    options = [actor: member, tenant: organisation]
    kitten = fn name -> resident!(lists, options, %{name: name, sex: :female}) end

    shed = Locations.add_location!(%{name: "Main shed"}, admin)
    Locations.add_location!(%{name: "Pen 2", parent_id: shed.id}, admin)

    {:ok,
     organisation: organisation,
     administrator: administrator,
     admin: admin,
     options: options,
     pen: Locations.add_location!(%{name: "Pen 3", parent_id: shed.id}, admin),
     pip: kitten.("Pip"),
     moss: kitten.("Moss"),
     wren: kitten.("Wren"),
     path: ~p"/o/#{organisation.short_name}/residents",
     conn: sign_in(context.conn, member)}
  end

  defp open(conn, path), do: conn |> visit(path) |> unwrap(&render_async/1)

  defp pick(session, resident) do
    unwrap(session, fn view ->
      view
      |> element("tr[data-item-id='#{resident.id}'] input[type=checkbox]")
      |> render_click()
    end)
  end

  defp bar, do: main() |> region("Chosen residents")

  defp members(group, options) do
    {:ok, group} = Residents.group(group.id, [load: [:members]] ++ options)
    group.members |> Enum.map(& &1.resident_id) |> Enum.sort()
  end

  test "puts the chosen residents in a group, and leaves one that is in it already", context do
    group =
      Residents.form_group!(%{name: "Litter 4", resident_ids: [context.pip.id]}, context.options)

    context.conn
    |> open(context.path)
    |> refute_has(bar())
    |> pick(context.pip)
    |> pick(context.moss)
    |> pick(context.wren)
    |> assert_has(bar(), text: "3 residents chosen")
    |> within(bar() |> details("Put in a group"), fn session ->
      session
      |> select("Group", option: "Litter 4")
      |> click_button("Put the 3 residents in the group")
    end)
    |> assert_has(status(), text: "Put 2 residents in Litter 4. 1 was in it already.")
    |> refute_has(bar())

    assert members(group, context.options) ==
             Enum.sort([context.pip.id, context.moss.id, context.wren.id])
  end

  test "moves the chosen residents, and gives a place to one that lived with its group",
       context do
    group = Residents.form_group!(%{resident_ids: [context.pip.id]}, context.options)
    {:ok, shed} = Locations.locations(context.options)
    shed = Enum.find(shed, &(&1.name == "Main shed"))
    {:ok, _} = Locations.settle({:group, group.id}, shed.id, context.options)

    session =
      context.conn
      |> open(context.path)
      |> pick(context.pip)
      |> pick(context.moss)
      |> assert_has(bar(), text: "2 residents chosen")

    assert description(session, bar() |> field("To")) =~
             "A resident that lives with its group gets a place of its own. The group stays where it is."

    session
    |> within(bar() |> details("Move"), fn session ->
      session
      |> select("To", option: "– Pen 3")
      |> click_button("Move the 2 residents")
    end)
    |> assert_has(status(), text: "Moved 2 residents to Pen 3.")
    |> refute_has(bar())

    for resident <- [context.pip, context.moss] do
      assert {:ok, [%{location: %{id: id}, with: :own}]} =
               Locations.home(resident.id, context.options)

      assert id == context.pen.id
    end

    # The group stays where it was.
    assert {:ok, %{location_id: location_id}} =
             Locations.group_home(group.id, context.options)

    assert location_id == shed.id
  end

  test "a refused move changes nothing, says why, and keeps the choice", context do
    later = context.organisation |> Accounts.today() |> Date.add(2) |> Date.to_iso8601()

    context.conn
    |> open(context.path)
    |> pick(context.pip)
    |> within(bar() |> details("Move"), fn session ->
      session
      |> select("To", option: "– Pen 3")
      |> fill_in("When", with: "#{later}T09:00")
      |> click_button("Move the resident")
    end)
    |> assert_has(main() |> alert(), text: "The time cannot be after now")
    |> assert_has(bar(), text: "1 resident chosen")

    assert {:ok, []} = Locations.home(context.pip.id, context.options)
  end

  test "a role that can neither group nor move a resident has no boxes", context do
    {:ok, reader} = Accounts.define_role(%{name: "Reader", powers: []}, context.admin)
    {_, user} = member!(context.organisation, :member, context.administrator)
    {:ok, record} = Accounts.member_of_user(user.id, context.admin)
    {:ok, _} = Accounts.set_member_role(record, reader.id, context.admin)

    build_conn()
    |> sign_in(user)
    |> open(context.path)
    |> assert_has(main() |> row(~r/^Pip\b/))
    |> refute_has("tbody input[type=checkbox]")
  end

  test "a change of the search clears the choice", context do
    context.conn
    |> open(context.path)
    |> pick(context.pip)
    |> assert_has(bar(), text: "1 resident chosen")
    |> fill_in("Search", with: "Pip")
    |> unwrap(&render_async/1)
    |> assert_has(main() |> row(~r/^Pip\b/))
    |> refute_has(bar())
  end
end
