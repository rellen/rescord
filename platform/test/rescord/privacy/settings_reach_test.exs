defmodule Rescord.Privacy.SettingsReachTest do
  @moduledoc """
  Holds what the settings of privacy take through the daily job (ADR 0105
  and ADR 0154): the former members who left longer ago than the months, and
  the closed requests older than the years. A page asks for both before it
  saves, and only a root user lets the months reach a former member whom
  only a root user erases.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures
  import Rescord.StorageFixtures

  alias Rescord.{Accounts, Privacy}

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    disk_store!(tmp_dir)
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)

    {:ok,
     root: [actor: root, tenant: organisation],
     admin: [actor: administrator, tenant: organisation],
     organisation: organisation}
  end

  # A person who left `days` ago.
  defp left!(context, role, days) do
    {member, user} = member!(context.organisation, role, context.root[:actor])
    :ok = Accounts.remove_member(member, context.root)
    left_ago!(context.organisation, member, days)
    user
  end

  defp set(context, months, options),
    do: Privacy.save_settings(%{pseudonymise_after_months: months}, options || context.admin)

  defp settings(months, years \\ 3),
    do: %{pseudonymise_after_months: months, closed_request_years: years}

  defp label(context, user), do: Accounts.labels(context.admin)[user.id]

  test "the daily job pseudonymises who left longer ago than the months, and nobody else",
       context do
    long_gone = left!(context, :member, 100)
    just_left = left!(context, :member, 10)

    assert %{pseudonymised: 0} = Privacy.daily(context.organisation)

    {:ok, _settings} = set(context, 2, nil)
    assert %{pseudonymised: 1} = Privacy.daily(context.organisation)

    assert label(context, long_gone) == "Former member 1"
    assert label(context, just_left) =~ to_string(just_left.email)
    assert %{pseudonymised: 0} = Privacy.daily(context.organisation)
  end

  test "the settings say who the next run takes, and not who it takes already", context do
    left!(context, :member, 400)
    user = left!(context, :member, 100)
    left!(context, :member, 10)

    reached = &Privacy.reached_by(&1, &2, context.organisation)

    assert %{people: [], requests: 0} = reached.(settings(nil), settings(nil))
    assert %{people: [_, _]} = reached.(settings(2), settings(nil))

    assert %{people: [only], requests: 0} = reached.(settings(2), settings(12))
    assert only.user_id == user.id

    assert %{people: []} = reached.(settings(12), settings(2))
  end

  test "the settings say how many closed requests the next run deletes", context do
    {member, _user} = member!(context.organisation, :member, context.root[:actor])

    request =
      Privacy.record_request!(
        %{member_id: member.id, how_received: :email, identity: "By email"},
        context.admin
      )

    {:ok, _refused} =
      Privacy.refuse_request(request, %{refusal_reason: "Withdrawn by phone"}, context.admin)

    Rescord.Repo.query!(
      ~s|UPDATE "org_#{context.organisation.id}".privacy_requests SET closed_at = now() - interval '500 days'|
    )

    assert %{requests: 1} =
             Privacy.reached_by(settings(nil, 1), settings(nil, 3), context.organisation)

    assert %{requests: 0} =
             Privacy.reached_by(settings(nil, 2), settings(nil, 3), context.organisation)
  end

  describe "a former member whom only a root user erases" do
    test "is not reached by the settings of an administrator", context do
      left!(context, :administrator, 40)

      assert {:error, error} = set(context, 1, context.admin)
      assert ["Pseudonymise after months reaches" <> _] = Accounts.error_messages(error)
      assert Privacy.settings(context.organisation).pseudonymise_after_months == nil

      assert {:ok, _settings} = set(context, 12, context.root)
      # Fewer months are refused, and more months and none are not.
      assert {:error, _error} = set(context, 6, context.admin)
      assert {:ok, _settings} = set(context, 24, context.admin)
      assert {:ok, _settings} = set(context, nil, context.admin)
    end

    test "is refused too before the months reach them: they left before the setting", context do
      left!(context, :administrator, 1)
      assert {:error, _error} = set(context, 1, context.admin)
    end

    test "does not stop another setting", context do
      left!(context, :administrator, 40)
      {:ok, _settings} = set(context, 12, context.root)

      assert {:ok, %{money_years: 5}} = Privacy.save_settings(%{money_years: 5}, context.admin)
    end

    test "goes when a root user says so", context do
      gone = left!(context, :administrator, 40)
      assert {:ok, _settings} = set(context, 1, context.root)
      assert %{pseudonymised: 1} = Privacy.daily(context.organisation)
      assert label(context, gone) == "Former member 1"
    end
  end
end
