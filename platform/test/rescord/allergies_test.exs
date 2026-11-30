defmodule Rescord.AllergiesTest do
  @moduledoc """
  Holds the allergies and the reactions of a resident (ADR 0133): who
  records, revises and removes one, the order of a list, the warning from
  the words of a medication, the allergies of each prescription, the
  timeline and the transfer copy.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.Journal
  alias Rescord.Transfers.Snapshot

  doctest Rescord.Journal, only: [allergy_warnings: 2]

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]

    {:ok,
     organisation: organisation,
     administrator: administrator,
     member: member,
     lists: lists,
     options: options,
     today: Rescord.Accounts.today(organisation),
     biscuit: resident!(lists, options)}
  end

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

  describe "an allergy" do
    test "a member records one, confirmed and not severe unless said", context do
      allergy = record!(context, %{substance: "Amoxicillin", reaction: "Hives"})

      assert allergy.certainty == :confirmed
      assert allergy.severe == false
      assert [%{substance: "Amoxicillin", reaction: "Hives"}] = allergies(context)
    end

    test "needs a substance and a kind, and no last reaction after today", context do
      assert {:error, _error} =
               Journal.record_allergy(
                 %{resident_id: context.biscuit.id, substance: "", category: :food},
                 context.options
               )

      assert {:error, _error} =
               Journal.record_allergy(
                 %{resident_id: context.biscuit.id, substance: "Chicken"},
                 context.options
               )

      assert {:error, _error} =
               Journal.record_allergy(
                 %{
                   resident_id: context.biscuit.id,
                   substance: "Chicken",
                   category: :food,
                   last_reacted_on: Date.add(context.today, 1)
                 },
                 context.options
               )

      assert allergies(context) == []
    end

    test "is listed with the severe ones first and the ruled-out ones last", context do
      record!(context, %{substance: "Penicillin", certainty: :ruled_out, severe: true})
      record!(context, %{substance: "Chicken", category: :food})
      record!(context, %{substance: "Vaccine X", category: :vaccine, severe: true})
      record!(context, %{substance: "Amoxicillin", certainty: :suspected})

      assert Enum.map(allergies(context), & &1.substance) ==
               ["Vaccine X", "Amoxicillin", "Chicken", "Penicillin"]
    end

    test "a member revises one, and only a person who corrects the journal removes it",
         context do
      allergy = record!(context, %{substance: "Chicken", category: :food})

      revised =
        Journal.revise_allergy!(allergy, %{certainty: :ruled_out, reaction: "Outgrew it"},
          actor: context.member,
          tenant: context.organisation
        )

      assert revised.certainty == :ruled_out

      assert {:error, %Ash.Error.Forbidden{}} =
               Journal.remove_allergy(revised,
                 actor: context.member,
                 tenant: context.organisation
               )

      assert :ok =
               Journal.remove_allergy(revised,
                 actor: context.administrator,
                 tenant: context.organisation
               )

      assert allergies(context) == []
      refute Journal.role_can_allergy?(:member, :remove)
      assert Journal.role_can_allergy?(:member, :record)
      assert Journal.role_can_allergy?(:administrator, :remove)
    end
  end

  describe "the warning from the words of a medication" do
    test "matches whole words of four letters or more, in any case" do
      chicken = %{substance: "Chicken", certainty: :confirmed}
      penicillin = %{substance: "Penicillin", certainty: :suspected}
      cat = %{substance: "Cat", certainty: :confirmed}
      gone = %{substance: "Cefalexin", certainty: :ruled_out}
      all = [chicken, penicillin, cat, gone]

      assert Journal.allergy_warnings(all, "PENICILLIN G, 1 mL") == [penicillin]
      # A word inside a longer word is no match.
      assert Journal.allergy_warnings(all, "Chickenpox vaccine") == []
      # A word of three letters never warns: too many false alarms.
      assert Journal.allergy_warnings(all, "Cat flu vaccine") == []
      # A ruled-out allergy never warns.
      assert Journal.allergy_warnings(all, "Cefalexin 250 mg") == []
      assert Journal.allergy_warnings(all, nil) == []
    end

    test "each prescription of a resident with an allergy has its allergies", context do
      record!(context, %{substance: "Amoxicillin", severe: true})
      record!(context, %{substance: "Chicken", category: :food, certainty: :ruled_out})

      amoxicillin =
        Journal.write_entry!(
          %{
            resident_id: context.biscuit.id,
            kind: :prescription,
            medication: "Amoxicillin 50 mg",
            course: :short
          },
          context.options
        )

      meloxicam =
        Journal.write_entry!(
          %{
            resident_id: context.biscuit.id,
            kind: :prescription,
            medication: "Meloxicam",
            course: :short
          },
          context.options
        )

      other = resident!(context.lists, context.options)

      quiet =
        Journal.write_entry!(
          %{
            resident_id: other.id,
            kind: :prescription,
            medication: "Amoxicillin",
            course: :short
          },
          context.options
        )

      {:ok, by_prescription} = Journal.medication_allergies(context.options)
      {:ok, %{prescription: %{id: amoxicillin_id}}} = entry(context, amoxicillin.id)
      {:ok, %{prescription: %{id: meloxicam_id}}} = entry(context, meloxicam.id)
      {:ok, %{prescription: %{id: quiet_id}}} = entry(context, quiet.id)

      assert %{allergies: [%{substance: "Amoxicillin"}], warnings: [%{substance: "Amoxicillin"}]} =
               by_prescription[amoxicillin_id]

      assert %{allergies: [%{substance: "Amoxicillin"}], warnings: []} =
               by_prescription[meloxicam_id]

      refute Map.has_key?(by_prescription, quiet_id)
    end
  end

  defp entry(context, id), do: Journal.entry_with_facts(id, context.options)

  test "each vaccination of a resident with an allergy has its allergies (ADR 0134)", context do
    record!(context, %{substance: "Leptospirosis vaccine", category: :vaccine})

    lepto =
      Journal.write_entry!(
        %{resident_id: context.biscuit.id, kind: :vaccination, vaccine: "Leptospirosis"},
        context.options
      )

    {:ok, by_detail} = Journal.medication_allergies(context.options)
    {:ok, %{vaccination: %{id: id}}} = entry(context, lepto.id)

    assert %{warnings: [%{substance: "Leptospirosis vaccine"}]} = by_detail[id]
  end

  test "the timeline says when an allergy was recorded and ruled out", context do
    allergy = record!(context, %{substance: "Chicken", category: :food, certainty: :suspected})
    Journal.revise_allergy!(allergy, %{certainty: :ruled_out}, context.options)
    mistake = record!(context, %{substance: "Typo"})

    :ok =
      Journal.remove_allergy(mistake, actor: context.administrator, tenant: context.organisation)

    {:ok, events} = Rescord.Timeline.events(context.biscuit.id, context.options)
    events = for %{subject: :allergy} = event <- events, do: {event.kind, event.substance}

    assert events == [{:ruled_out, "Chicken"}, {:recorded, "Chicken"}]
  end

  test "the transfer copy has the allergies, and a copy from elsewhere is cleaned", context do
    record!(context, %{substance: "Chicken", category: :food, severe: true})

    {:ok, copy, _sources} = Snapshot.build(context.biscuit.id, [], context.options)

    assert [
             %{
               "substance" => "Chicken",
               "category" => "food",
               "severe" => true,
               "certainty" => "confirmed"
             }
           ] = copy["allergies"]

    {:ok, cleaned} =
      Snapshot.clean(%{
        "facts" => %{},
        "allergies" => [
          %{"substance" => "Chicken", "category" => "poultry", "certainty" => "suspected"},
          %{"substance" => "Odd", "certainty" => "maybe"},
          %{"certainty" => "confirmed"},
          "text"
        ]
      })

    assert cleaned["allergies"] == [
             %{
               "substance" => "Chicken",
               "category" => "other",
               "reaction" => nil,
               "severe" => false,
               "certainty" => "suspected",
               "last_reacted_on" => nil
             }
           ]

    # A copy of an earlier server has no such key, and says nothing.
    {:ok, earlier} = Snapshot.clean(%{"facts" => %{}})
    refute Map.has_key?(earlier, "allergies")
  end
end
