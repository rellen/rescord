defmodule RescordWeb.BoosterPagesTest do
  @moduledoc """
  Holds the booster of a vaccination on the pages (ADR 0134): the day the
  next one is due on the form and the card of a vaccination, "Plan the
  booster", and the row of a booster that is due on the first page.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest, only: [render_async: 1]
  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Journal, Tasks}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]
    biscuit = resident!(lists, options)

    {:ok,
     organisation: organisation,
     options: options,
     biscuit: biscuit,
     today: Accounts.today(organisation),
     journal_path: ~p"/o/#{organisation.short_name}/residents/#{biscuit.id}/journal",
     first_path: ~p"/o/#{organisation.short_name}",
     conn: sign_in(context.conn, member)}
  end

  defp open(conn, path), do: conn |> visit(path) |> unwrap(&render_async/1)
  defp card, do: main() |> region("Entries") |> article(~r/^Vaccination\b/)

  test "a vaccination gives the next due day, and offers the earlier vaccines", context do
    Journal.write_entry!(
      %{resident_id: context.biscuit.id, kind: :vaccination, vaccine: "FVRCP"},
      context.options
    )

    due = Date.add(context.today, 365)

    context.conn
    |> open(context.journal_path <> "?new=vaccination")
    |> assert_has("datalist#earlier-vaccines option[value='FVRCP']")
    |> within(main() |> details("New journal entry"), fn form ->
      form
      |> fill_in("Vaccine", with: "Rabies")
      |> fill_in("Next due, if the vet gave a date", with: Date.to_iso8601(due))
      |> click_button("Write the entry")
    end)
    |> unwrap(&render_async/1)
    |> assert_has(card(), text: "Vaccine: Rabies, next due #{RescordWeb.ResidentWords.date(due)}")
  end

  test "Plan the booster plans a task for the due day, and the first page lists it", context do
    entry =
      Journal.write_entry!(
        %{
          resident_id: context.biscuit.id,
          kind: :vaccination,
          vaccine: "FVRCP",
          happened_at: DateTime.add(DateTime.utc_now(), -400 * 86_400),
          next_due_on: Date.add(context.today, -35)
        },
        context.options
      )

    context.conn
    |> open(context.first_path)
    |> assert_has(main() |> item(~r/: FVRCP/), text: "Booster due")

    context.conn
    |> open(context.journal_path)
    |> within(card() |> details("Plan the booster"), fn form ->
      form
      |> fill_in("Day", with: Date.to_iso8601(context.today))
      |> click_button("Plan the booster")
    end)
    |> assert_has("[role=alert], [role=status]", text: "The booster is in the tasks of that day.")

    {:ok, %{vaccination: vaccination}} = Journal.entry_with_facts(entry.id, context.options)
    {:ok, tasks} = Tasks.tasks(context.options)

    assert [%{title: "Vaccinate: FVRCP"} = task] =
             Enum.filter(tasks, &(&1.vaccination_id == vaccination.id))

    # The planned booster is one row of the first page: its task.
    context.conn
    |> open(context.first_path)
    |> refute_has(main() |> item(~r/: FVRCP/), text: "Booster due")
    |> assert_has(main() |> item(~r/^Vaccinate: FVRCP/))

    assert task.state == :due
  end
end
