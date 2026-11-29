defmodule Rescord.Rosters do
  @moduledoc """
  The roster of an organisation (issue 47, ADR 0139): the shifts at which
  volunteers come, such as the morning feed, and who signs up for each.

  A shift is a `Rescord.Rosters.Shift`: a name, a pattern of days as a
  routine has (`Rescord.Tasks.Pattern`), a start and an end time, and how
  many people it needs. An occurrence of a shift is one of its days, which
  `occurrences/3` calculates: it is not a row.

  This domain is to the right of the tasks: it uses the accounts and the
  pattern of the tasks, and the tasks know nothing of it.
  """

  use Ash.Domain,
    otp_app: :rescord,
    extensions: [AshBoundary, AshPaperTrail.Domain]

  alias Rescord.Accounts
  alias Rescord.Rosters.Shift
  alias Rescord.Tasks.Pattern

  boundary do
    # A relationship and a signal listener are checked too (ADR 0066).
    check aliases: true
    deps [Rescord, Rescord.Accounts, Rescord.Tasks]
  end

  paper_trail do
    include_versions? true
  end

  resources do
    resource Rescord.Rosters.Shift do
      define :shifts, action: :read
      define :shift, action: :read, get_by: [:id], not_found_error?: false
      define :start_shift, action: :start
      define :revise_shift, action: :revise
      define :remove_shift, action: :remove
    end
  end

  @typedoc """
  One occurrence of a shift: the shift, the day of the organisation, and
  the instants at which it starts and ends. A shift whose end time is before
  its start time ends on the next day.
  """
  @type occurrence :: %{
          shift: Ash.Resource.record(),
          day: Date.t(),
          starts: DateTime.t(),
          ends: DateTime.t()
        }

  @doc """
  The shifts of the organisation `:tenant` of `opts`, in the order of their
  names, read as the actor of `opts`.
  """
  @spec shifts_in_order(keyword) :: {:ok, [Ash.Resource.record()]} | {:error, term}
  def shifts_in_order(opts) do
    Shift
    |> Ash.Query.sort(name: :asc, id: :asc)
    |> Ash.read(opts)
  end

  @doc """
  The occurrences of `shifts` from the day `first` to the day `last`, both
  in, in the organisation `tenant`, in the order of their starts.
  """
  @spec occurrences([Ash.Resource.record()], {Date.t(), Date.t()}, term) :: [occurrence]
  def occurrences(shifts, {%Date{} = first, %Date{} = last}, tenant) do
    for shift <- shifts, day <- Pattern.dates(shift, first, last) do
      occurrence(shift, day, tenant)
    end
    |> Enum.sort_by(&{DateTime.to_unix(&1.starts, :microsecond), &1.shift.name, &1.shift.id})
  end

  @doc """
  The occurrence of a shift on a day of the organisation `tenant`, whether
  or not the shift has that day.
  """
  @spec occurrence(Ash.Resource.record(), Date.t(), term) :: occurrence
  def occurrence(shift, %Date{} = day, tenant) do
    {starts, ends} = span(shift, day, tenant)
    %{shift: shift, day: day, starts: starts, ends: ends}
  end

  @doc """
  When a shift starts and ends on a day of the organisation `tenant`. An
  end time before the start time is on the next day.
  """
  @spec span(map, Date.t(), term) :: {DateTime.t(), DateTime.t()}
  def span(%{start_time: start_time, end_time: end_time}, %Date{} = day, tenant) do
    end_day = if Time.compare(end_time, start_time) == :gt, do: day, else: Date.add(day, 1)

    {Accounts.local_instant(tenant, day, start_time),
     Accounts.local_instant(tenant, end_day, end_time)}
  end

  @doc "Whether a shift has the day `day`: whether it is one of its occurrences."
  @spec day_of?(map, Date.t()) :: boolean
  def day_of?(shift, %Date{} = day), do: Pattern.dates(shift, day, day) == [day]

  @doc """
  Whether a role can run an action of a shift at all. A page asks this to
  decide what to show. The policy decides when the action runs.
  """
  @spec role_can_shift?(term, atom) :: boolean
  def role_can_shift?(role, action), do: Accounts.granted?(role, Shift, action)
end
