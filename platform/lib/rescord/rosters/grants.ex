defmodule Rescord.Rosters.Grants do
  @moduledoc """
  What a role can do with the roster of an organisation (ADR 0024 and
  ADR 0139).

  Each role reads the shifts, as it reads the members.

  The power `:rosters` keeps the roster: it adds a shift, changes one and
  removes one. Only the administrators have it at first (ADR 0040).

  The power `:shifts` is for each person who comes: a member and an
  administrator have it at first.
  """

  @behaviour Rescord.Accounts.Grants

  alias Rescord.Rosters.Shift

  @impl true
  def reads, do: [{Shift, :read, :all}]

  @impl true
  def powers do
    %{
      rosters: for(action <- [:start, :revise, :remove], do: {Shift, action, :all}),
      shifts: []
    }
  end
end
