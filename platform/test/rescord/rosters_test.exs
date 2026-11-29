defmodule Rescord.RostersTest do
  @moduledoc """
  Holds the roster (ADR 0139): the rules of a shift, its occurrences, and
  who can change it.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures

  alias Rescord.{Accounts, Rosters}

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     member: member,
     options: [actor: administrator, tenant: organisation],
     today: Accounts.today(organisation)}
  end

  defp shift!(context, facts \\ %{}) do
    %{
      name: "Morning feed",
      pattern: :daily,
      starts_on: context.today,
      start_time: ~T[07:00:00],
      end_time: ~T[09:00:00],
      needed: 2
    }
    |> Map.merge(facts)
    |> Rosters.start_shift!(context.options)
  end

  describe "a shift" do
    test "keeps its facts, and needs one person when nobody says", context do
      shift = shift!(context, %{location: "The kennels", note: "The key is in the shed"})

      assert shift.location == "The kennels"
      assert shift.needed == 2
      assert shift.weekdays == []
      assert shift.every == nil

      other =
        Rosters.start_shift!(
          %{
            name: "Evening",
            pattern: :daily,
            starts_on: context.today,
            start_time: ~T[17:00:00],
            end_time: ~T[18:00:00]
          },
          context.options
        )

      assert other.needed == 1
    end

    test "is refused with an end time that is its start time", context do
      assert {:error, error} =
               Rosters.start_shift(
                 %{
                   name: "Morning feed",
                   pattern: :daily,
                   starts_on: context.today,
                   start_time: ~T[07:00:00],
                   end_time: ~T[07:00:00]
                 },
                 context.options
               )

      assert Enum.any?(Accounts.error_messages(error), &(&1 =~ "cannot be the start time"))
    end

    test "is refused with more than 20 people, a weekly pattern with no day, or a last day before the first",
         context do
      base = %{
        name: "Morning feed",
        pattern: :daily,
        starts_on: context.today,
        start_time: ~T[07:00:00],
        end_time: ~T[09:00:00]
      }

      for facts <- [
            %{needed: 21},
            %{needed: 0},
            %{pattern: :weekly, weekdays: []},
            %{pattern: :interval, every: nil},
            %{ends_on: Date.add(context.today, -1)}
          ] do
        assert {:error, _error} = Rosters.start_shift(Map.merge(base, facts), context.options),
               "a shift with #{inspect(facts)} was added"
      end
    end

    test "keeps the days of the week of a weekly pattern alone", context do
      shift = shift!(context, %{pattern: :weekly, weekdays: [5, 1, 1], every: 3})
      assert shift.weekdays == [1, 5]
      assert shift.every == nil

      daily = shift!(context, %{pattern: :daily, weekdays: [2]})
      assert daily.weekdays == []
    end

    test "is changed and removed by a person who keeps the roster", context do
      shift = shift!(context)

      {:ok, shift} = Rosters.revise_shift(shift, %{name: "Early feed"}, context.options)
      assert shift.name == "Early feed"

      assert :ok = Rosters.remove_shift(shift, context.options)
      assert {:ok, []} = Rosters.shifts_in_order(context.options)
    end

    test "is read by a member, who adds, changes and removes none", context do
      shift = shift!(context)
      as_member = [actor: context.member, tenant: context.organisation]

      assert {:ok, [%{id: id}]} = Rosters.shifts_in_order(as_member)
      assert id == shift.id

      assert {:error, %Ash.Error.Forbidden{}} =
               Rosters.start_shift(
                 %{
                   name: "Mine",
                   pattern: :daily,
                   starts_on: context.today,
                   start_time: ~T[07:00:00],
                   end_time: ~T[09:00:00]
                 },
                 as_member
               )

      assert {:error, %Ash.Error.Forbidden{}} =
               Rosters.revise_shift(shift, %{name: "Mine"}, as_member)

      assert {:error, %Ash.Error.Forbidden{}} = Rosters.remove_shift(shift, as_member)
    end
  end

  describe "the occurrences" do
    test "are the days of the pattern, each with its start and its end", context do
      shift = shift!(context, %{pattern: :weekly, weekdays: [1, 3], starts_on: ~D[2026-11-30]})

      occurrences =
        Rosters.occurrences([shift], {~D[2026-11-30], ~D[2026-12-06]}, context.organisation)

      assert Enum.map(occurrences, & &1.day) == [~D[2026-11-30], ~D[2026-12-02]]
      # Brisbane is 10 hours ahead of UTC, with no summer time.
      assert hd(occurrences).starts == ~U[2026-11-29 21:00:00Z]
      assert hd(occurrences).ends == ~U[2026-11-29 23:00:00Z]
      assert Rosters.day_of?(shift, ~D[2026-12-02])
      refute Rosters.day_of?(shift, ~D[2026-12-01])
    end

    test "of a shift through the night end on the next day", context do
      shift =
        shift!(context, %{
          name: "Night",
          start_time: ~T[22:00:00],
          end_time: ~T[06:00:00],
          starts_on: ~D[2026-11-30]
        })

      {starts, ends} = Rosters.span(shift, ~D[2026-11-30], context.organisation)
      assert starts == ~U[2026-11-30 12:00:00Z]
      assert ends == ~U[2026-11-30 20:00:00Z]
    end

    test "are in the order of their starts", context do
      late = shift!(context, %{name: "Evening", start_time: ~T[17:00:00], end_time: ~T[18:00:00]})
      early = shift!(context, %{name: "Morning"})

      occurrences =
        Rosters.occurrences([late, early], {context.today, context.today}, context.organisation)

      assert Enum.map(occurrences, & &1.shift.name) == ["Morning", "Evening"]
    end
  end
end
