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
    {member_record, member} = member!(organisation, :member, administrator)

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     member: member,
     member_record: member_record,
     as_member: [actor: member, tenant: organisation],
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

  defp on(context, shift, day) do
    {:ok, signups} = Rosters.signups(context.options)

    for signup <- signups, signup.shift_id == shift.id, signup.day == day, do: signup.user_id
  end

  describe "a sign-up" do
    test "puts the person on a day of the shift, and the roster of the week has it", context do
      # From a week before, so that each day of the week of tomorrow has it.
      shift = shift!(context, %{starts_on: Date.add(context.today, -7)})
      tomorrow = Date.add(context.today, 1)

      assert {:ok, 1} = Rosters.sign_up(shift, tomorrow, 1, context.as_member)
      assert on(context, shift, tomorrow) == [context.member.id]

      monday = Date.add(tomorrow, 1 - Date.day_of_week(tomorrow))
      {:ok, week} = Rosters.week(monday, context.as_member)
      occurrence = Enum.find(week, &(&1.day == tomorrow))
      assert [%{user_id: user_id}] = occurrence.signups
      assert user_id == context.member.id
      assert length(week) == 7
    end

    test "for several weeks writes the days that the shift has, and skips a day on already",
         context do
      shift = shift!(context, %{pattern: :weekly, weekdays: [Date.day_of_week(context.today)]})
      next_week = Date.add(context.today, 7)

      assert {:ok, 1} = Rosters.sign_up(shift, Date.add(next_week, 14), 1, context.as_member)
      assert {:ok, 3} = Rosters.sign_up(shift, next_week, 4, context.as_member)

      for weeks <- 0..3 do
        assert on(context, shift, Date.add(next_week, 7 * weeks)) == [context.member.id]
      end
    end

    test "is refused for a day that the shift does not have, that started, or too far ahead",
         context do
      shift =
        shift!(context, %{pattern: :interval, every: 2, starts_on: Date.add(context.today, -4)})

      for {day, words} <- [
            {Date.add(context.today, 3), "is not a day of the shift"},
            {Date.add(context.today, -2), "has started already"},
            {Date.add(context.today, 200), "is more than 26 weeks ahead"}
          ] do
        assert {:error, error} = Rosters.sign_up(shift, day, 1, context.as_member)
        assert Enum.any?(Accounts.error_messages(error), &(&1 =~ words)), words
      end
    end

    test "is refused a second time for the same day", context do
      shift = shift!(context)
      tomorrow = Date.add(context.today, 1)

      assert {:ok, 1} = Rosters.sign_up(shift, tomorrow, 1, context.as_member)
      assert {:error, error} = Rosters.sign_up(shift, tomorrow, 1, context.as_member)
      assert Enum.any?(Accounts.error_messages(error), &(&1 =~ "already"))
    end

    test "may be more than the shift needs", context do
      shift = shift!(context, %{needed: 1})
      tomorrow = Date.add(context.today, 1)

      assert {:ok, 1} = Rosters.sign_up(shift, tomorrow, 1, context.as_member)
      assert {:ok, 1} = Rosters.sign_up(shift, tomorrow, 1, context.options)
      assert length(on(context, shift, tomorrow)) == 2
    end

    test "can't come takes the person off, and they can sign up again", context do
      shift = shift!(context)
      tomorrow = Date.add(context.today, 1)
      {:ok, 1} = Rosters.sign_up(shift, tomorrow, 1, context.as_member)
      {:ok, [signup]} = Rosters.signups(context.as_member)

      assert :ok = Rosters.leave(signup, context.as_member)
      assert on(context, shift, tomorrow) == []
      assert {:ok, 1} = Rosters.sign_up(shift, tomorrow, 1, context.as_member)
    end

    test "of a day that started stays", context do
      shift = shift!(context)
      yesterday = Date.add(context.today, -1)

      signup =
        Ash.Seed.seed!(
          Rescord.Rosters.Signup,
          %{
            shift_id: shift.id,
            day: yesterday,
            user_id: context.member.id
          },
          tenant: context.organisation
        )

      assert {:error, error} = Rosters.leave(signup, context.as_member)
      assert Enum.any?(Accounts.error_messages(error), &(&1 =~ "has started already"))
    end
  end

  describe "who can" do
    test "a member signs up only themselves, and comes off only their own day", context do
      shift = shift!(context)
      tomorrow = Date.add(context.today, 1)
      {:ok, 1} = Rosters.sign_up(shift, tomorrow, 1, context.options)
      {:ok, [admin_signup]} = Rosters.signups(context.as_member)

      # Each role sees who is on (the maintainer, 28 November 2026).
      assert admin_signup.user_id == context.administrator.id

      assert {:error, %Ash.Error.Forbidden{}} = Rosters.leave(admin_signup, context.as_member)
      assert {:error, %Ash.Error.Forbidden{}} = Rosters.take_off(admin_signup, context.as_member)

      assert {:error, %Ash.Error.Forbidden{}} =
               Rosters.put_on(shift, tomorrow, context.administrator.id, 1, context.as_member)
    end

    test "a person who keeps the roster puts a member on, and takes one off", context do
      shift = shift!(context)
      tomorrow = Date.add(context.today, 1)

      assert {:ok, 2} = Rosters.put_on(shift, tomorrow, context.member.id, 2, context.options)
      assert on(context, shift, tomorrow) == [context.member.id]

      {:ok, signups} = Rosters.signups(context.options)
      signup = Enum.find(signups, &(&1.day == tomorrow))
      assert :ok = Rosters.take_off(signup, context.options)
      assert on(context, shift, tomorrow) == []
    end

    test "nobody is put on who is not a member", context do
      shift = shift!(context)

      assert {:error, error} =
               Rosters.put_on(
                 shift,
                 Date.add(context.today, 1),
                 Ash.UUID.generate(),
                 1,
                 context.options
               )

      assert Enum.any?(Accounts.error_messages(error), &(&1 =~ "is not a member"))
    end

    test "a role with no power signs up nobody", context do
      shift = shift!(context)
      {:ok, role} = Accounts.define_role(%{name: "Reader", powers: []}, context.options)
      {:ok, _} = Accounts.set_member_role(context.member_record, role.id, context.options)

      assert {:error, %Ash.Error.Forbidden{}} =
               Rosters.sign_up(shift, Date.add(context.today, 1), 1, context.as_member)
    end
  end

  describe "a change of a shift" do
    test "takes each person off a day after now that the shift no longer has", context do
      shift = shift!(context)
      day = Date.add(context.today, 7)

      kept =
        Enum.find(1..6, &(Date.day_of_week(Date.add(context.today, &1)) != Date.day_of_week(day)))

      other = Date.add(context.today, kept)
      {:ok, 1} = Rosters.sign_up(shift, day, 1, context.as_member)
      {:ok, 1} = Rosters.sign_up(shift, other, 1, context.as_member)

      {:ok, _shift} =
        Rosters.revise_shift(
          shift,
          %{pattern: :weekly, weekdays: [Date.day_of_week(other)]},
          context.options
        )

      assert on(context, shift, day) == []
      assert on(context, shift, other) == [context.member.id]
    end

    test "keeps the sign-ups of the days that started", context do
      shift = shift!(context)
      yesterday = Date.add(context.today, -1)

      Ash.Seed.seed!(
        Rescord.Rosters.Signup,
        %{
          shift_id: shift.id,
          day: yesterday,
          user_id: context.member.id
        },
        tenant: context.organisation
      )

      {:ok, _shift} = Rosters.revise_shift(shift, %{starts_on: context.today}, context.options)
      assert on(context, shift, yesterday) == [context.member.id]
    end

    test "a removal takes each person off each day after now", context do
      shift = shift!(context)
      {:ok, 2} = Rosters.sign_up(shift, Date.add(context.today, 1), 2, context.as_member)

      assert :ok = Rosters.remove_shift(shift, context.options)
      assert {:ok, []} = Rosters.signups(context.options)
    end
  end

  describe "a member who is removed" do
    test "comes off each day after now, and keeps the days that started", context do
      shift = shift!(context)
      yesterday = Date.add(context.today, -1)
      {:ok, 2} = Rosters.sign_up(shift, Date.add(context.today, 1), 2, context.as_member)

      Ash.Seed.seed!(
        Rescord.Rosters.Signup,
        %{
          shift_id: shift.id,
          day: yesterday,
          user_id: context.member.id
        },
        tenant: context.organisation
      )

      # A role with the power to change the members and no other (ADR 0067).
      {:ok, role} = Accounts.define_role(%{name: "Members", powers: [:members]}, context.options)
      {other_record, other} = member!(context.organisation, :member, context.administrator)
      {:ok, _} = Accounts.set_member_role(other_record, role.id, context.options)

      assert :ok =
               Accounts.remove_member(context.member_record,
                 actor: other,
                 tenant: context.organisation
               )

      {:ok, signups} = Rosters.signups(context.options)
      assert Enum.map(signups, & &1.day) == [yesterday]
    end
  end

  # A sign-up written as it stands, with no rule: of a day that started, or
  # of a person who is no member.
  defp seed!(context, shift, day, user_id) do
    Ash.Seed.seed!(
      Rescord.Rosters.Signup,
      %{shift_id: shift.id, day: day, user_id: user_id},
      tenant: context.organisation
    )
  end

  defp at(context, day, time), do: Accounts.local_instant(context.organisation, day, time)

  describe "who is on" do
    test "at an instant is each member whose shift covers it, from its start to its end",
         context do
      shift = shift!(context)
      day = Date.add(context.today, 3)
      seed!(context, shift, day, context.member.id)
      seed!(context, shift, day, Ash.UUID.generate())
      seed!(context, shift, Date.add(day, 1), context.administrator.id)

      assert Rosters.on_duty(at(context, day, ~T[07:00:00]), context.options) ==
               {:ok, [context.member.id]}

      assert Rosters.on_duty(at(context, day, ~T[08:59:00]), context.options) ==
               {:ok, [context.member.id]}

      assert Rosters.on_duty(at(context, day, ~T[09:00:00]), context.options) == {:ok, []}
      assert Rosters.on_duty(at(context, day, ~T[06:59:00]), context.options) == {:ok, []}
    end

    test "through the night is on after midnight too", context do
      shift =
        shift!(context, %{name: "Night watch", start_time: ~T[22:00:00], end_time: ~T[06:00:00]})

      day = Date.add(context.today, 3)
      seed!(context, shift, day, context.member.id)

      assert Rosters.on_duty(at(context, Date.add(day, 1), ~T[05:00:00]), context.options) ==
               {:ok, [context.member.id]}
    end

    test "the times of the shifts of a person on a day, the night before too", context do
      morning = shift!(context)

      night =
        shift!(context, %{name: "Night watch", start_time: ~T[22:00:00], end_time: ~T[06:00:00]})

      day = Date.add(context.today, 3)
      seed!(context, night, Date.add(day, -1), context.member.id)
      seed!(context, morning, day, context.member.id)
      seed!(context, morning, Date.add(day, 1), context.member.id)
      seed!(context, night, day, context.administrator.id)

      assert Rosters.windows(context.member.id, day, context.as_member) ==
               {:ok,
                [
                  {at(context, Date.add(day, -1), ~T[22:00:00]), at(context, day, ~T[06:00:00])},
                  {at(context, day, ~T[07:00:00]), at(context, day, ~T[09:00:00])}
                ]}

      assert Rosters.windows(context.administrator.id, Date.add(day, 2), context.as_member) ==
               {:ok, []}
    end

    test "the shift of a person now is the one that covers now, or that starts within the hour",
         context do
      shift = shift!(context)
      day = Date.add(context.today, 3)
      seed!(context, shift, day, context.member.id)
      current = &Rosters.current(context.member.id, at(context, day, &1), context.as_member)

      assert {:ok, %{day: ^day, shift: %{name: "Morning feed"}}} = current.(~T[06:00:00])
      assert {:ok, %{day: ^day}} = current.(~T[08:00:00])
      assert current.(~T[05:59:00]) == {:ok, nil}
      assert current.(~T[09:00:00]) == {:ok, nil}
    end
  end

  describe "the shifts that need somebody" do
    test "are the ones of the next 7 days with too few people, the ones with nobody first",
         context do
      tomorrow = Date.add(context.today, 1)

      feed =
        shift!(context, %{starts_on: tomorrow, ends_on: Date.add(tomorrow, 1), needed: 2})

      full =
        shift!(context, %{name: "Night watch", starts_on: tomorrow, ends_on: tomorrow, needed: 1})

      {:ok, 1} = Rosters.sign_up(feed, tomorrow, 1, context.as_member)
      {:ok, 1} = Rosters.sign_up(full, tomorrow, 1, context.as_member)
      _later = shift!(context, %{name: "Later", starts_on: Date.add(context.today, 7)})

      assert {:ok, %{rows: rows, total: 2}} = Rosters.attention(:member, context.as_member)

      assert Enum.map(rows, &{&1.record.name, &1.day, &1.count}) == [
               {"Morning feed", Date.add(tomorrow, 1), 0},
               {"Morning feed", tomorrow, 1}
             ]

      assert {:ok, %{rows: [_], total: 2}} =
               Rosters.attention(:member, [limit: 1] ++ context.as_member)
    end

    test "are none for a role that cannot sign up", context do
      shift!(context, %{starts_on: Date.add(context.today, 1)})
      {:ok, role} = Accounts.define_role(%{name: "Members", powers: [:members]}, context.options)

      assert Rosters.attention(role, context.options) == {:ok, %{rows: [], total: 0}}
      assert {:ok, %{total: 6}} = Rosters.attention(:administrator, context.options)
    end
  end
end
