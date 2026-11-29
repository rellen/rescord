defmodule Rescord.Rosters.Grants do
  @moduledoc """
  What a role can do with the roster of an organisation (ADR 0024 and
  ADR 0139).

  **Each role reads the shifts and the sign-ups**, as it reads the
  members, so the team sees who is on (the maintainer, 28 November 2026).

  The power `:rosters` keeps the roster: it adds a shift, changes one and
  removes one, and puts a member on an occurrence or takes one off. Only
  the administrators have it at first (ADR 0040).

  The power `:shifts` signs the person up for an occurrence, and takes the
  person off one ("Can't come"), with the scope `:own`. A member and an
  administrator have it at first.

  No role has a grant for `drop` and `let_go` of a sign-up: Rescord runs
  those itself.
  """

  @behaviour Rescord.Accounts.Grants

  import Ash.Expr, only: [expr: 1, actor: 1]

  alias Rescord.Rosters.{Shift, Signup}

  @impl true
  def reads, do: [{Shift, :read, :all}, {Signup, :read, :all}]

  @impl true
  def powers do
    %{
      rosters:
        for(action <- [:start, :revise, :remove], do: {Shift, action, :all}) ++
          [{Signup, :put_on, :all}, {Signup, :take_off, :all}],
      shifts: [{Signup, :sign_up, :own}, {Signup, :leave, :own}]
    }
  end

  @impl true
  def filter(Signup, :own), do: expr(user_id == ^actor(:id))
  def filter(_resource, _scope), do: nil
end
