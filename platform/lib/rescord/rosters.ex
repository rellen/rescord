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
    # The notifications listen to a change of a shift (ADR 0139).
    exports [Rescord.Rosters.Signals]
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
  The users on a shift at the instant `instant`: each user with a sign-up
  whose occurrence covers it, from its start up to its end. A user who is
  no member now is left out.

  It reads as the actor of `opts`. A job reads with `authorize?: false`
  and no actor.
  """
  @spec on_duty(DateTime.t(), keyword) :: {:ok, [Ecto.UUID.t()]} | {:error, term}
  def on_duty(%DateTime{} = instant, opts) do
    day = Accounts.local_date(opts[:tenant], instant)

    with {:ok, signed} <- signed(nil, {Date.add(day, -1), day}, opts),
         {:ok, members} <- Accounts.members(read_options(opts)) do
      here = MapSet.new(members, & &1.user_id)

      {:ok,
       for(
         {signup, occurrence} <- signed,
         covers?(occurrence, instant),
         MapSet.member?(here, signup.user_id),
         uniq: true,
         do: signup.user_id
       )}
    end
  end

  @doc """
  The times of the shifts of the user `user_id` on the day `date` of the
  organisation, in order, each as `{starts, ends}`: each occurrence of a
  sign-up of the person that is on that day for a part of it, a shift of
  the night before too. It reads as the actor of `opts`.
  """
  @spec windows(Ecto.UUID.t(), Date.t(), keyword) ::
          {:ok, [{DateTime.t(), DateTime.t()}]} | {:error, term}
  def windows(user_id, %Date{} = date, opts) when is_binary(user_id) do
    {from, to} = Accounts.day_range(opts[:tenant], date)

    with {:ok, signed} <- signed(user_id, {Date.add(date, -1), date}, opts) do
      {:ok,
       signed
       |> Enum.map(fn {_signup, occurrence} -> occurrence end)
       |> Enum.filter(
         &(DateTime.compare(&1.starts, to) == :lt and DateTime.compare(&1.ends, from) == :gt)
       )
       |> Enum.sort_by(&DateTime.to_unix(&1.starts, :microsecond))
       |> Enum.map(&{&1.starts, &1.ends})}
    end
  end

  # A person sees their shift on the first page from this long before it
  # starts.
  @soon 3_600

  @doc """
  The shift of the user `user_id` at `now`: the occurrence of a sign-up of
  the person that covers `now`, or that starts within the hour, the
  soonest first, or `nil`. The first page says it at the top. It reads as
  the actor of `opts`.
  """
  @spec current(Ecto.UUID.t(), DateTime.t(), keyword) :: {:ok, occurrence | nil} | {:error, term}
  def current(user_id, %DateTime{} = now, opts) when is_binary(user_id) do
    today = Accounts.local_date(opts[:tenant], now)
    soon = DateTime.add(now, @soon, :second)

    with {:ok, signed} <- signed(user_id, {Date.add(today, -1), Date.add(today, 1)}, opts) do
      {:ok,
       signed
       |> Enum.map(fn {_signup, occurrence} -> occurrence end)
       |> Enum.filter(
         &(covers?(&1, now) or
             (DateTime.compare(&1.starts, now) == :gt and
                DateTime.compare(&1.starts, soon) != :gt))
       )
       |> Enum.min_by(&DateTime.to_unix(&1.starts, :microsecond), fn -> nil end)}
    end
  end

  # The days ahead of the part of the first page.
  @days_ahead 7

  @doc """
  The occurrences that need somebody (ADR 0065 and ADR 0139): each
  occurrence of the next 7 days, from `:now` of `opts`, that has not
  started and has fewer sign-ups than it needs. The ones with nobody come
  first, and then the others that are short, each the soonest first.

  Returns `%{rows: rows, total: total}`. A row is `%{kind: :shift, record:
  shift, day: date, starts: instant, ends: instant, count: sign-ups}`.
  There are at most `:limit` rows, and `total` counts each such
  occurrence. A role that cannot sign up for a shift gets no row: it can
  do nothing about one.
  """
  @spec attention(term, keyword) :: {:ok, %{rows: [map], total: non_neg_integer}} | {:error, term}
  def attention(role, opts \\ []) do
    {now, opts} = Keyword.pop(opts, :now, DateTime.utc_now())
    {limit, opts} = Keyword.pop(opts, :limit, 8)

    if role_can_signup?(role, :sign_up) do
      today = Accounts.local_date(opts[:tenant], now)
      last = Date.add(today, @days_ahead - 1)

      with {:ok, shifts} <- shifts_in_order(opts),
           {:ok, signups} <-
             Signup
             |> Ash.Query.filter(day >= ^today and day <= ^last)
             |> Ash.Query.select([:shift_id, :day])
             |> Ash.read(opts) do
        counts = Enum.frequencies_by(signups, &{&1.shift_id, &1.day})

        short =
          for occurrence <- occurrences(shifts, {today, last}, opts[:tenant]),
              DateTime.compare(occurrence.starts, now) == :gt,
              count = Map.get(counts, {occurrence.shift.id, occurrence.day}, 0),
              count < occurrence.shift.needed do
            %{
              kind: :shift,
              record: occurrence.shift,
              day: occurrence.day,
              starts: occurrence.starts,
              ends: occurrence.ends,
              count: count
            }
          end

        {nobody, some} = Enum.split_with(short, &(&1.count == 0))
        {:ok, %{rows: Enum.take(nobody ++ some, limit), total: length(short)}}
      end
    else
      {:ok, %{rows: [], total: 0}}
    end
  end

  @doc """
  The occurrences of the shifts for a calendar feed (ADR 0074, ADR 0139),
  in the order of their starts: `{:mine, user_id}` gives those that the
  user signed up for, and `:all` each occurrence. Each runs from the day
  `:from` of `opts` up to 26 weeks after today, as far ahead as a person
  signs up, and there are `:limit` at most.

  Returns an entry for each: `%{kind: :shift, record: shift, day: date,
  at: starts, ends: ends, count: sign-ups}`. The count is the number of
  people on, and an entry names none of them.
  """
  @spec calendar(:all | {:mine, String.t()}, keyword) :: {:ok, [map]} | {:error, term}
  def calendar(scope, opts) do
    {from, opts} = Keyword.pop!(opts, :from)
    {limit, opts} = Keyword.pop(opts, :limit, 2_000)

    last =
      opts[:tenant]
      |> Accounts.today()
      |> Date.add(Rescord.Rosters.Validations.DayOfShift.weeks() * 7)

    with {:ok, shifts} <- shifts_in_order(opts),
         {:ok, signups} <-
           Signup
           |> Ash.Query.filter(day >= ^from and day <= ^last)
           |> Ash.Query.select([:shift_id, :day, :user_id])
           |> Ash.read(opts) do
      counts = Enum.frequencies_by(signups, &{&1.shift_id, &1.day})

      entries =
        for occurrence <- calendar_occurrences(scope, shifts, signups, {from, last}, opts) do
          %{
            kind: :shift,
            record: occurrence.shift,
            day: occurrence.day,
            at: occurrence.starts,
            ends: occurrence.ends,
            count: Map.get(counts, {occurrence.shift.id, occurrence.day}, 0)
          }
        end

      {:ok, Enum.take(entries, limit)}
    end
  end

  defp calendar_occurrences(:all, shifts, _signups, range, opts),
    do: occurrences(shifts, range, opts[:tenant])

  defp calendar_occurrences({:mine, user_id}, shifts, signups, _range, opts) do
    shifts = Map.new(shifts, &{&1.id, &1})

    for signup <- signups,
        signup.user_id == user_id,
        shift = shifts[signup.shift_id],
        not is_nil(shift) do
      occurrence(shift, signup.day, opts[:tenant])
    end
    |> Enum.sort_by(&{DateTime.to_unix(&1.starts, :microsecond), &1.shift.name, &1.shift.id})
  end

  # The sign-ups of the days from `first` to `last`, of one user or of each
  # (`nil`), each with its occurrence. A sign-up of a shift that the read
  # does not find, such as one that was removed, is left out.
  defp signed(user_id, {first, last}, opts) do
    query = Ash.Query.filter(Signup, day >= ^first and day <= ^last)
    query = if user_id, do: Ash.Query.filter(query, user_id == ^user_id), else: query
    options = read_options(opts)

    with {:ok, signups} <- Ash.read(query, options),
         ids = signups |> Enum.map(& &1.shift_id) |> Enum.uniq(),
         {:ok, shifts} <- Shift |> Ash.Query.filter(id in ^ids) |> Ash.read(options) do
      shifts = Map.new(shifts, &{&1.id, &1})

      {:ok,
       for signup <- signups, shift = shifts[signup.shift_id], not is_nil(shift) do
         {signup, occurrence(shift, signup.day, opts[:tenant])}
       end}
    end
  end

  defp read_options(opts), do: Keyword.take(opts, [:actor, :tenant, :authorize?])

  defp covers?(occurrence, instant),
    do:
      DateTime.compare(occurrence.starts, instant) != :gt and
        DateTime.compare(instant, occurrence.ends) == :lt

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
