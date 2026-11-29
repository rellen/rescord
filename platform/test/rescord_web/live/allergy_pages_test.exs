defmodule RescordWeb.AllergyPagesTest do
  @moduledoc """
  Holds the allergies and the reactions of a resident on the pages
  (ADR 0133): the section of the page of a resident with its forms, the
  warning on the form of a prescription, and the allergies where a person
  gives medication: the page of a task and the dose calculator.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest, only: [render_async: 1]
  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Journal, Tasks}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]
    biscuit = resident!(lists, options)
    short = organisation.short_name

    {:ok,
     organisation: organisation,
     administrator: administrator,
     member: member,
     options: options,
     biscuit: biscuit,
     resident_path: ~p"/o/#{short}/residents/#{biscuit.id}",
     journal_path: ~p"/o/#{short}/residents/#{biscuit.id}/journal",
     dose_path: ~p"/o/#{short}/tools/dose?#{[resident: biscuit.id]}",
     conn: sign_in(context.conn, member)}
  end

  defp open(conn, path), do: conn |> visit(path) |> unwrap(&render_async/1)
  defp section, do: main() |> region("Allergies and reactions")

  defp record!(context, attributes) do
    Journal.record_allergy!(
      Map.merge(%{resident_id: context.biscuit.id, category: :medication}, attributes),
      context.options
    )
  end

  defp allergies(context) do
    {:ok, allergies} = Journal.allergies_of(context.biscuit.id, context.options)
    allergies
  end

  describe "the page of a resident" do
    test "says none known, and a member records an allergy", context do
      context.conn
      |> open(context.resident_path)
      |> assert_has(section(), text: "None known.")
      |> within(section() |> details("New allergy or reaction"), fn form ->
        form
        |> fill_in("What the resident reacts to", with: "Chicken")
        |> select("Kind", option: "Food")
        |> fill_in("The reaction", with: "Itchy skin")
        |> check("Severe: it needed a vet at once")
        |> click_button("Record the allergy")
      end)
      |> unwrap(&render_async/1)
      |> assert_has(section(), text: "Chicken")
      |> assert_has(section(), text: "Severe")

      assert [%{substance: "Chicken", category: :food, severe: true, certainty: :confirmed}] =
               allergies(context)
    end

    test "a member rules one out, and it stays as history", context do
      allergy = record!(context, %{substance: "Amoxicillin"})

      context.conn
      |> open(context.resident_path)
      |> within(section() |> details("Change"), fn form ->
        form
        |> select("How sure", option: "Ruled out")
        |> click_button("Save the allergy")
      end)
      |> unwrap(&render_async/1)
      |> assert_has(section(), text: "None known.")
      |> assert_has(section() |> details("1 ruled-out allergy"), text: "Amoxicillin")

      assert [%{id: id, certainty: :ruled_out}] = allergies(context)
      assert id == allergy.id
    end

    test "only a person who corrects the journal removes one", context do
      record!(context, %{substance: "Amoxicillin"})

      context.conn
      |> open(context.resident_path)
      |> refute_has(section() |> button("Remove the allergy Amoxicillin"))

      build_conn()
      |> sign_in(context.administrator)
      |> open(context.resident_path)
      |> within(section(), fn part ->
        click_button(part, "Remove the allergy Amoxicillin")
      end)
      |> unwrap(&render_async/1)
      |> assert_has(section(), text: "None known.")

      assert allergies(context) == []
    end
  end

  test "the form of a prescription shows the allergies, and warns on a match", context do
    record!(context, %{substance: "Amoxicillin", severe: true})

    context.conn
    |> open(context.journal_path <> "?new=prescription")
    |> assert_has(main() |> complementary(~r/^Allergies and reactions/), text: "Amoxicillin")
    |> refute_has("[data-allergy-warning]")
    |> within(main() |> details("New journal entry"), fn form ->
      fill_in(form, "Medication", with: "amoxicillin 50 mg")
    end)
    |> assert_has("[role=alert][data-allergy-warning]",
      text: "Allergy on record: Amoxicillin (confirmed)"
    )
    |> assert_has("[data-allergy-warning]", text: "no warning does not mean it is safe")
  end

  test "the page of a medication task shows the allergies of its resident", context do
    record!(context, %{substance: "Amoxicillin"})

    entry =
      Journal.write_entry!(
        %{
          resident_id: context.biscuit.id,
          kind: :prescription,
          medication: "Amoxicillin",
          course: :short
        },
        context.options
      )

    {:ok, %{prescription: prescription}} = Journal.entry_with_facts(entry.id, context.options)

    task =
      Tasks.plan_task!(
        %{
          title: "Medicate Biscuit",
          prescription_id: prescription.id,
          resident_ids: [context.biscuit.id],
          due_at: DateTime.add(DateTime.utc_now(), 3600)
        },
        actor: context.administrator,
        tenant: context.organisation
      )

    context.conn
    |> open(~p"/o/#{context.organisation.short_name}/tasks/#{task.id}")
    |> assert_has("[role=alert][data-allergy-warning]", text: "Allergy on record: Amoxicillin")
    |> assert_has(main() |> complementary(~r/^Allergies and reactions/), text: "Amoxicillin")

    context.conn
    |> open(~p"/o/#{context.organisation.short_name}/tasks")
    |> assert_has("td [data-allergies]", text: "Allergies: Amoxicillin")
    |> assert_has("td [data-allergy-warning]", text: "Allergy on record: Amoxicillin")
  end

  test "the dose calculator shows the allergies of the resident", context do
    context.conn
    |> open(context.dose_path)
    |> assert_has(main() |> complementary(~r/^Allergies and reactions/), text: "None known.")

    record!(context, %{substance: "Meloxicam", severe: true})

    context.conn
    |> open(context.dose_path)
    |> assert_has(main() |> complementary(~r/^Allergies and reactions/), text: "Meloxicam")
    |> assert_has(main() |> complementary(~r/^Allergies and reactions/), text: "Severe")
  end
end
