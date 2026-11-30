defmodule Rescord.Tasks.Grants do
  @moduledoc """
  What a role can do with the tasks of an organisation (ADR 0024).

  Each role reads the tasks and the routines. The power `:tasks` is the
  daily work of each member: it plans a task, takes one, gives one to
  members, completes one, skips one with a reason, and opens one again
  (`docs/domain.md`, section 4).

  The power `:tasks` also applies a plan of care to a resident, and stops a
  run of one, because a run is tasks (ADR 0141).

  The power `:routines` starts a routine, changes one, stops one for a time,
  and ends one. It also keeps the plans of care: adds, changes and
  removes one (ADR 0141). Only the administrators have it at first (the maintainer,
  18 November 2026, ADR 0039 and ADR 0040).

  No role has a grant for `generate` and `from_plan` of a task, or for
  `generate` and `mark` of a routine: Rescord runs those itself.
  """

  @behaviour Rescord.Accounts.Grants

  alias Rescord.Tasks.{Plan, PlanRun, Routine, Task, TaskSubject}

  @impl true
  def reads do
    for(resource <- [Task, TaskSubject, Routine, Plan, PlanRun], do: {resource, :read, :all}) ++
      [{Plan, :by_name, :all}, {PlanRun, :of_resident, :all}]
  end

  @impl true
  def powers do
    %{
      tasks:
        for(
          action <- [:plan, :revise, :take, :give, :complete, :skip, :reopen, :cancel],
          do: {Task, action, :all}
        ) ++ for(action <- [:apply, :stop], do: {PlanRun, action, :all}),
      routines:
        for(action <- [:start, :revise, :pause, :resume, :remove], do: {Routine, action, :all}) ++
          for(action <- [:add, :revise, :remove], do: {Plan, action, :all})
    }
  end
end
