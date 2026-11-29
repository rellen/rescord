defmodule Rescord.Repo.TenantMigrations.GiveTheFirstRolesTheRoster do
  @moduledoc """
  Gives the two powers of the roster (ADR 0139) to the roles that each
  organisation starts with: `rosters`, which keeps the roster, to the role
  with the key `administrator`, as ADR 0040 says for each new power; and
  `shifts`, which signs up for shifts, to the roles with the keys
  `administrator` and `member`, because a shift is for each person who
  comes. Another role gets them when an administrator ticks them.

  A role is not temporal, so the table has one row for each role and no
  history to change. `down` takes the two powers from each role, also from
  a role that an administrator gave them to.
  """

  use Ecto.Migration

  def up do
    execute("""
    UPDATE "#{prefix()}"."roles"
    SET powers = array_append(powers, 'rosters')
    WHERE key = 'administrator' AND NOT ('rosters' = ANY(powers))
    """)

    execute("""
    UPDATE "#{prefix()}"."roles"
    SET powers = array_append(powers, 'shifts')
    WHERE key IN ('administrator', 'member') AND NOT ('shifts' = ANY(powers))
    """)
  end

  def down do
    execute("""
    UPDATE "#{prefix()}"."roles"
    SET powers = array_remove(array_remove(powers, 'rosters'), 'shifts')
    """)
  end
end
