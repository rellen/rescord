defmodule Rescord.SeedTest do
  @moduledoc """
  Holds the sample refuge (issue 51): each part of its history is there,
  a read as of a past day finds the past, and a second planting with the
  same short name is refused.

  The test creates an organisation, so it does not run beside others.
  """

  use Rescord.DataCase, async: false

  alias Rescord.{Accounts, Journal, Locations, Residents, Seed, Tasks}

  # The planting writes a few hundred records, so the tests share one: each
  # part is a function here, and one test runs them all.
  test "plants each part, reads the past, and refuses its short name again" do
    seed = Seed.plant!(short_name: "wattle-creek", admin: "admin@example.org")
    admin = [actor: seed.members.administrator, tenant: seed.organisation]

    for check <- [
          &organisation/2,
          &residents/2,
          &the_past/2,
          &journal/2,
          &tasks/2,
          &stock_money_comments/2,
          &refused/2
        ] do
      check.(seed, admin)
    end
  end

  defp organisation(seed, _admin) do
    assert seed.organisation.short_name == "wattle-creek"
    assert seed.organisation.name == "Wattle Creek Animal Rescue (sample)"
    assert to_string(seed.members.administrator.email) == "admin@example.org"
    assert to_string(seed.members.member.email) == "member@wattle-creek.invalid"
    assert Accounts.today(seed.organisation) == seed.today
  end

  defp refused(seed, _admin) do
    assert {:error, :short_name_taken} = Seed.plant(short_name: "wattle-creek")

    assert {:ok, %{id: id}} =
             Accounts.organisation_by_short_name("wattle-creek", authorize?: false)

    assert id == seed.organisation.id
  end

  defp residents(seed, admin) do
    history = seed.history

    assert map_size(seed.residents) == 5
    assert length(history.litter.kittens) == 3
    assert Enum.all?(history.litter.kittens, &(&1.born_on == Date.add(seed.today, -84)))
    assert history.rusty.departure.departed_on == Date.add(seed.today, -20)

    {:ok, residents} = Residents.residents([load: [:name]] ++ admin)
    names = residents |> Enum.map(&to_string(&1.name)) |> Enum.sort()

    # Rusty left: a departed resident is still a record.
    for name <- ~w(Biscuit Clover Fig Juniper Maple Olive Pepper Rusty Sage Willow) do
      assert name in names
    end
  end

  defp the_past(seed, admin) do
    maple = seed.residents["Maple"]
    days_ago = &Accounts.local_instant(seed.organisation, Date.add(seed.today, -&1), ~T[12:00:00])

    {:ok, [now]} = Locations.home(maple.id, admin)
    assert to_string(now.location.name) == "Kennel 1"

    {:ok, [then]} = Locations.home(maple.id, [as_of: days_ago.(40)] ++ admin)
    assert to_string(then.location.name) == "Intake kennel"

    # The weight of a kitten of 8 weeks ago.
    fig = hd(seed.history.litter.kittens)
    {:ok, [series]} = Journal.series(fig.id, [as_of: days_ago.(55)] ++ admin)
    newest = List.last(series.points)

    assert Decimal.equal?(newest.value, Decimal.new(100 + 4 * 110))
    assert length(series.points) == 5
  end

  defp journal(seed, _admin) do
    history = seed.history

    assert length(history.litter.weights) == 36
    assert length(history.weights) == 4
    assert history.condition.episode.ended_on == Date.add(seed.today, -10)
    assert history.condition.episode.started_on == Date.add(seed.today, -25)
    assert length(history.doses) == 4
  end

  defp tasks(seed, admin) do
    tasks = seed.history.routines.tasks

    assert length(tasks) == 56 + 4
    assert Enum.count(tasks, &(&1.state == :skipped)) == 3
    assert Enum.all?(tasks, &(&1.finished_at && DateTime.after?(&1.finished_at, &1.due_at)))

    late = Enum.filter(tasks, &(DateTime.diff(&1.finished_at, &1.due_at, :minute) > 60))
    assert length(late) == 2

    {:ok, routines} = Tasks.routines(admin)
    assert length(routines) == 2
  end

  defp stock_money_comments(seed, _admin) do
    history = seed.history

    assert length(history.hay.uses) == 14
    assert history.expenses.vet.state == :approved
    assert history.expenses.submitted.state == :submitted
    assert history.expenses.declined.state == :declined
    assert Money.equal?(history.expenses.vet.tax, Money.new(:AUD, "16.91"))
    assert length(history.comments) == 2
  end
end
