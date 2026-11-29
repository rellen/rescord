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

  require Ash.Query

  alias Rescord.Accounts
  alias Rescord.Rosters.{Shift, Signup}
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

    resource Rescord.Rosters.Signup do
      define :signups, action: :read
      define :leave, action: :leave
      define :take_off, action: :take_off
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

  @doc """
  The occurrences of the week that starts on `monday`, in the order of
  their starts, each with its sign-ups in `:signups`, the first to sign up
  first. `opts` name the organisation in `:tenant`, and the actor.
  """
  @spec week(Date.t(), keyword) :: {:ok, [map]} | {:error, term}
  def week(%Date{} = monday, opts) do
    sunday = Date.add(monday, 6)

    with {:ok, shifts} <- shifts_in_order(opts),
         {:ok, signups} <-
           Signup
           |> Ash.Query.filter(day >= ^monday and day <= ^sunday)
           |> Ash.Query.sort(inserted_at: :asc, id: :asc)
           |> Ash.read(opts) do
      on = Enum.group_by(signups, &{&1.shift_id, &1.day})

      {:ok,
       for occurrence <- occurrences(shifts, {monday, sunday}, opts[:tenant]) do
         Map.put(occurrence, :signups, Map.get(on, {occurrence.shift.id, occurrence.day}, []))
       end}
    end
  end

  @doc """
  Signs the actor of `opts` up for the shift on `day`, and on the same day
  of each of the `weeks - 1` weeks after it that the shift has, 26 weeks
  ahead at most. A week on which the person is on already is left as it
  is. Each sign-up is its own action, in one transaction with one
  correlation id (ADR 0101): a refused day signs up for none. Returns the
  number of days.
  """
  @spec sign_up(Ash.Resource.record(), Date.t(), pos_integer, keyword) ::
          {:ok, pos_integer} | {:error, term}
  def sign_up(shift, %Date{} = day, weeks, opts) do
    user_id = opts[:actor] && opts[:actor].id

    each_week(
      shift,
      day,
      weeks,
      user_id,
      opts,
      &Ash.Changeset.for_create(Signup, :sign_up, &1, &2)
    )
  end

  @doc """
  Puts the member `user_id` on the shift on `day`, and on the same day of
  the weeks after it, as `sign_up/4` does. The actor keeps the roster.
  """
  @spec put_on(Ash.Resource.record(), Date.t(), Ecto.UUID.t(), pos_integer, keyword) ::
          {:ok, pos_integer} | {:error, term}
  def put_on(shift, %Date{} = day, user_id, weeks, opts) do
    each_week(shift, day, weeks, user_id, opts, fn input, opts ->
      Ash.Changeset.for_create(Signup, :put_on, Map.put(input, :user_id, user_id), opts)
    end)
  end

  defp each_week(shift, day, weeks, user_id, opts, changeset)
       when is_integer(weeks) and weeks >= 1 do
    opts = opts |> Keyword.take([:actor, :tenant, :context]) |> Rescord.Correlation.start()

    last =
      opts[:tenant]
      |> Accounts.today()
      |> Date.add(Rescord.Rosters.Validations.DayOfShift.weeks() * 7)

    later = for n <- 1..(weeks - 1)//1, date = Date.add(day, 7 * n), do: date

    with {:ok, on} <- days_on(shift, [day | later], user_id, opts) do
      # The first day is the one that the person chose: its action says why
      # it is refused. A later day is one that the shift has, and that has
      # no sign-up of the person yet.
      days =
        [day] ++
          Enum.filter(later, fn date ->
            day_of?(shift, date) and Date.compare(date, last) != :gt and
              not MapSet.member?(on, date)
          end)

      Ash.transact(
        Signup,
        fn ->
          Enum.reduce_while(days, {:ok, 0}, fn date, {:ok, count} ->
            case %{shift_id: shift.id, day: date} |> changeset.(opts) |> Ash.create() do
              {:ok, _signup} -> {:cont, {:ok, count + 1}}
              {:error, error} -> {:halt, {:error, error}}
            end
          end)
        end,
        tenant: opts[:tenant]
      )
      |> case do
        {:ok, {:ok, count}} -> {:ok, count}
        {:error, error} -> {:error, error}
      end
    end
  end

  defp days_on(shift, days, user_id, opts) do
    with {:ok, signups} <-
           Signup
           |> Ash.Query.filter(shift_id == ^shift.id and user_id == ^user_id and day in ^days)
           |> Ash.read(Keyword.take(opts, [:actor, :tenant])) do
      {:ok, MapSet.new(signups, & &1.day)}
    end
  end

  @doc """
  Whether a role can run an action of a sign-up at all. A page asks this
  to decide what to show. The policy decides when the action runs.
  """
  @spec role_can_signup?(term, atom) :: boolean
  def role_can_signup?(role, action), do: Accounts.granted?(role, Signup, action)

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
