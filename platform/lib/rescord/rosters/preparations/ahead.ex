defmodule Rescord.Rosters.Preparations.Ahead do
  @moduledoc """
  Keeps the sign-ups whose occurrence starts after now: from yesterday in
  the organisation, for a shift through the night, and then by the start
  of each occurrence. A member who was removed comes off these, and keeps
  the ones that started (ADR 0139).
  """

  use Ash.Resource.Preparation

  require Ash.Query

  alias Rescord.Rosters
  alias Rescord.Rosters.Shift

  @impl true
  def prepare(query, _opts, _context) do
    tenant = query.tenant
    yesterday = tenant |> Rescord.Accounts.today() |> Date.add(-1)

    query
    |> Ash.Query.filter(day >= ^yesterday)
    |> Ash.Query.after_action(fn _query, signups ->
      now = DateTime.utc_now()
      ids = signups |> Enum.map(& &1.shift_id) |> Enum.uniq()

      # The shifts of the sign-ups, with no policy: the policy of the
      # sign-ups answered already. A removed shift has no sign-up ahead.
      shifts =
        Shift
        |> Ash.Query.filter(id in ^ids)
        |> Ash.read!(tenant: tenant, authorize?: false)
        |> Map.new(&{&1.id, &1})

      {:ok,
       Enum.filter(signups, fn signup ->
         case shifts[signup.shift_id] do
           nil ->
             false

           shift ->
             {starts, _ends} = Rosters.span(shift, signup.day, tenant)
             DateTime.compare(starts, now) == :gt
         end
       end)}
    end)
  end
end
