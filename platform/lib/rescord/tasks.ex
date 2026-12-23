defmodule Rescord.Tasks do
  @moduledoc """
  The tasks of an organisation: the pieces of work that its members do for a
  resident, a group or a location (`docs/domain.md`, section 5.7, and
  ADR 0032).

  `day/2` gives the tasks of one day in the time zone of the organisation,
  and `phase/2` says where a task is: overdue, due, done or skipped.
  """

  use Ash.Domain,
    otp_app: :rescord,
    extensions: [AshBoundary, AshPaperTrail.Domain, AshAi]

  alias Rescord.Tasks.Changes.SyncTasks
  alias Rescord.Tasks.{Plan, PlanRun, Routine, Task, TaskSubject}

  require Ash.Expr
  require Ash.Query
  require Rescord.Log

  boundary do
    # A relationship and a signal listener are checked too (ADR 0066).
    check aliases: true

    deps [
      Rescord,
      Rescord.Accounts,
      Rescord.Lists,
      Rescord.Residents,
      Rescord.Locations,
      Rescord.Journal
    ]

    # The days of a pattern, for the shifts of the roster (issue 47).
    exports [Rescord.Tasks.Pattern, Rescord.Tasks.RoutinePattern]
  end

  paper_trail do
    include_versions? true
  end

  # The tools of the assistant (ADR 0069). A tool here does not exist for
  # Ruby until `Rescord.Ruby.Catalogue` names it, and it runs as the
  # member, with the policy of the action.
  tools do
    tool :get_task, Rescord.Tasks.Task, :read do
      description "Reads one task by its id, with its kind and what it is about."
      get_by :id
      load kind: [:label], subjects: [resident: [:name], location: []]
      # No id of a member goes to the provider: not who has the task, and
      # not who finished it.
      select [:id, :title, :note, :due_at, :state, :prescription_id, :skip_reason, :finished_at]
      annotations(read_only_hint: true)
    end
  end

  resources do
    resource Rescord.Tasks.Task do
      define :tasks, action: :read
      define :task, action: :read, get_by: [:id], not_found_error?: false
      define :plan_task, action: :plan
      define :revise_task, action: :revise
      define :take_task, action: :take
      define :give_task, action: :give
      define :complete_task, action: :complete
      define :skip_task, action: :skip
      define :reopen_task, action: :reopen
      define :cancel_task, action: :cancel
    end

    resource Rescord.Tasks.TaskSubject

    resource Rescord.Tasks.Routine do
      define :routines, action: :read
      define :routine, action: :read, get_by: [:id], not_found_error?: false
      define :start_routine, action: :start
      define :revise_routine, action: :revise
      define :pause_routine, action: :pause
      define :resume_routine, action: :resume
      define :remove_routine, action: :remove
    end

    resource Rescord.Tasks.Plan do
      define :plans, action: :by_name
      define :plan, action: :read, get_by: [:id], not_found_error?: false
      define :add_plan, action: :add
      define :revise_plan, action: :revise
      define :remove_plan, action: :remove
    end

    resource Rescord.Tasks.PlanRun do
      define :runs_of_resident, action: :of_resident, args: [:resident_id]
      define :run, action: :read, get_by: [:id], not_found_error?: false
      define :stop_run, action: :stop
    end
  end

  # What a page shows of a task: its kind, and the name of each subject.
  @facts [
    kind: [:label],
    subjects: [resident: [:name], group: [members: [resident: [:name]]], location: []]
  ]

  @doc """
  The tasks that are due on one day of the organisation, the urgent ones
  first (ADR 0140), then in the order of their times. `date` is a date in the time zone of the organisation, and
  `opts` names the organisation in `:tenant`.
  """
  def day(%Date{} = date, opts \\ []) do
    {from, to} = Rescord.Accounts.day_range(opts[:tenant], date)

    Task
    |> Ash.Query.filter(due_at >= ^from and due_at < ^to)
    |> Ash.Query.sort(rank: :asc, due_at: :asc, title: :asc)
    |> Ash.Query.load(@facts)
    |> Ash.read(opts)
  end

  @doc """
  The query that reads the tasks of one day for a page (ADR 0097): each
  task that is due on that day of the organisation, with its kind and its
  subjects: the urgent ones first (ADR 0140, which amends ADR 0097), then
  in the order of their times. With `earlier: true` it also has each task
  of an earlier day that is still due, which comes before the tasks of the
  day of its priority, as the page of today shows. A collection of a page reads with it, and adds its
  filters, its search and its page.

  `opts` names the organisation in `:tenant`, and the actor.
  """
  @spec query_to_day(Date.t(), keyword) :: Ash.Query.t()
  def query_to_day(%Date{} = date, opts \\ []) do
    {earlier?, opts} = Keyword.pop(opts, :earlier, false)
    {from, to} = Rescord.Accounts.day_range(opts[:tenant], date)

    Task
    |> Ash.Query.for_read(:read, %{}, opts)
    |> on_day(from, to, earlier?)
    |> Ash.Query.sort(rank: :asc, due_at: :asc, title: :asc, id: :asc)
    |> Ash.Query.load(@facts)
  end

  defp on_day(query, from, to, false),
    do: Ash.Query.filter(query, due_at >= ^from and due_at < ^to)

  defp on_day(query, from, to, true) do
    Ash.Query.filter(
      query,
      (due_at >= ^from and due_at < ^to) or (state == :due and due_at < ^from)
    )
  end

  @doc """
  One task of the query of a day (`query_to_day/2`, with the same `opts`),
  with its kind and its subjects, or `nil`: when there is no such task,
  when the day does not show it, and when the actor cannot read it. A page
  that gets the id of a task from the browser finds the task with this, so
  a text that is no id gives `nil` too.
  """
  @spec task_of_day(Date.t(), String.t(), keyword) ::
          {:ok, Ash.Resource.record() | nil} | {:error, term}
  def task_of_day(%Date{} = date, task_id, opts \\ []) when is_binary(task_id) do
    case Ecto.UUID.cast(task_id) do
      {:ok, task_id} ->
        date
        |> query_to_day(opts)
        |> Ash.Query.filter(id == ^task_id)
        |> Ash.read_one(Keyword.delete(opts, :earlier))

      :error ->
        {:ok, nil}
    end
  end

  @doc """
  Narrows a query of tasks to those of one person: `:anybody` gives the
  tasks that name no member, which are for each member, and the id of a
  user gives the tasks that name that user. It is the filter "Who" of the
  page of the tasks.

  `{:mine_or_anybody_within, user_id, windows}` is "My shift" (ADR 0139):
  the tasks that name the user, and the tasks for anybody that are due
  within one of the windows, each `{starts, ends}`, both in. The page asks
  the roster for the windows of the person, so the tasks know nothing of
  the roster.
  """
  @spec for_person(
          Ash.Query.t(),
          :anybody
          | String.t()
          | {:mine_or_anybody_within, String.t(), [{DateTime.t(), DateTime.t()}]}
        ) :: Ash.Query.t()
  def for_person(%Ash.Query{} = query, :anybody),
    do: Ash.Query.filter(query, fragment("cardinality(?) = 0", assignee_ids))

  def for_person(%Ash.Query{} = query, user_id) when is_binary(user_id),
    do: Ash.Query.filter(query, ^user_id in assignee_ids)

  def for_person(%Ash.Query{} = query, {:mine_or_anybody_within, user_id, windows})
      when is_binary(user_id) and is_list(windows) do
    within =
      Enum.reduce(windows, false, fn {starts, ends}, within ->
        Ash.Expr.expr(^within or (due_at >= ^starts and due_at <= ^ends))
      end)

    Ash.Query.filter(
      query,
      ^user_id in assignee_ids or (fragment("cardinality(?) = 0", assignee_ids) and ^within)
    )
  end

  @doc """
  The tasks of one resident on `today`, a date of the organisation
  (issue 43): each task that names the resident in a subject and is due on
  that day, in any state, and each task of an earlier day that is still
  due, the urgent ones first (ADR 0140), then the earliest. With `:group_ids` and `:location_ids` of `opts`,
  the tasks of the groups of the resident and of where it lives come too.
  The read is as the actor.

  Returns `%{task: task, via: via}` for each, where `via` is `nil` for a
  task that names the resident, and else the group or the location of the
  subject that brought it, which the page names ("For Goat herd").
  """
  @spec of_resident(Ecto.UUID.t(), Date.t(), keyword) :: {:ok, [map]} | {:error, term}
  def of_resident(resident_id, %Date{} = today, opts \\ []) do
    {group_ids, opts} = Keyword.pop(opts, :group_ids, [])
    {location_ids, opts} = Keyword.pop(opts, :location_ids, [])
    {from, to} = Rescord.Accounts.day_range(opts[:tenant], today)

    Task
    |> Ash.Query.filter(
      exists(
        subjects,
        resident_id == ^resident_id or group_id in ^group_ids or location_id in ^location_ids
      )
    )
    |> Ash.Query.filter((due_at >= ^from and due_at < ^to) or (state == :due and due_at < ^from))
    |> Ash.Query.sort(rank: :asc, due_at: :asc, title: :asc, id: :asc)
    |> Ash.Query.load(@facts)
    |> Ash.read(opts)
    |> case do
      {:ok, tasks} ->
        {:ok, for(task <- tasks, do: %{task: task, via: via(task, resident_id)})}

      {:error, error} ->
        {:error, error}
    end
  end

  # Where a task of a resident comes from: nil when a subject names it.
  defp via(task, resident_id) do
    if Enum.any?(task.subjects, &(&1.resident_id == resident_id)) do
      nil
    else
      Enum.find_value(task.subjects, &(&1.group || &1.location))
    end
  end

  @doc """
  The tasks of a resident in its timeline (issue 45): each task that was
  done or skipped, as an event at `finished_at`, the newest first, read as
  the actor.

  A task that names the resident comes, and a task of one of its groups or
  of one of its locations while the resident was there: `:periods` lists
  them, each as `{:group | :location, id, from, to}`, instants that the
  day of the task is between (`to` may be `nil`). Each event has
  `subject: :task`, the state as its `kind`, the task as its `record`,
  `finished_by_id` as its `user_id`, the `correlation_id` of the version
  that its last action wrote, and `via`: `nil`, or the group or the
  location that brought it. The window: `:after`, `:before` and `:limit`,
  as `Rescord.Residents.changes/2` takes them.
  """
  @spec changes(Ecto.UUID.t(), keyword) :: {:ok, [map]} | {:error, term}
  def changes(resident_id, opts \\ []) do
    {window, opts} = Keyword.split(opts, [:after, :before, :limit])
    {periods, opts} = Keyword.pop(opts, :periods, [])

    Task
    |> of_resident_in(resident_id, periods)
    |> Ash.Query.filter(state in [:done, :skipped] and not is_nil(finished_at))
    |> then(
      &if(window[:after], do: Ash.Query.filter(&1, finished_at > ^window[:after]), else: &1)
    )
    |> then(
      &if(window[:before], do: Ash.Query.filter(&1, finished_at < ^window[:before]), else: &1)
    )
    |> then(&if(window[:limit], do: Ash.Query.limit(&1, window[:limit]), else: &1))
    |> Ash.Query.sort(finished_at: :desc, id: :desc)
    |> Ash.Query.load(@facts)
    |> Ash.read(opts)
    |> case do
      {:ok, tasks} ->
        acts = last_acts(Enum.map(tasks, & &1.id), opts)

        {:ok,
         for task <- tasks do
           %{
             subject: :task,
             kind: task.state,
             at: task.finished_at,
             record: task,
             user_id: task.finished_by_id,
             correlation_id: Map.get(acts, task.id),
             via: via(task, resident_id)
           }
         end}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc """
  The due tasks of a resident whose time is before `until`, the nearest
  first, at most `:limit` (issue 45): the overdue ones and those to come.
  `:periods` as `changes/2` takes them. Each is `%{task: task, via: via}`,
  as `of_resident/3` gives them.
  """
  @spec coming(Ecto.UUID.t(), DateTime.t(), keyword) :: {:ok, [map]} | {:error, term}
  def coming(resident_id, %DateTime{} = until, opts \\ []) do
    {limit, opts} = Keyword.pop(opts, :limit, 30)
    {periods, opts} = Keyword.pop(opts, :periods, [])

    Task
    |> of_resident_in(resident_id, periods)
    |> Ash.Query.filter(state == :due and due_at < ^until)
    |> Ash.Query.sort(due_at: :asc, rank: :asc, id: :asc)
    |> Ash.Query.limit(limit)
    |> Ash.Query.load(@facts)
    |> Ash.read(opts)
    |> case do
      {:ok, tasks} -> {:ok, for(task <- tasks, do: %{task: task, via: via(task, resident_id)})}
      {:error, error} -> {:error, error}
    end
  end

  @far_future ~U[9999-12-31 23:59:59Z]

  # The tasks that name a resident, or one of its groups or locations in a
  # period that holds the time of the task.
  defp of_resident_in(query, resident_id, periods) do
    condition =
      Enum.reduce(periods, Ash.Expr.expr(resident_id == ^resident_id), fn
        {:group, id, from, to}, acc ->
          Ash.Expr.expr(
            ^acc or
              (group_id == ^id and parent(due_at) >= ^from and
                 parent(due_at) < ^(to || @far_future))
          )

        {:location, id, from, to}, acc ->
          Ash.Expr.expr(
            ^acc or
              (location_id == ^id and parent(due_at) >= ^from and
                 parent(due_at) < ^(to || @far_future))
          )
      end)

    Ash.Query.filter(query, exists(subjects, ^condition))
  end

  # The id of the act of the last complete or skip of each task: its
  # version, read with no policy after the actor read the task.
  defp last_acts([], _opts), do: %{}

  defp last_acts(ids, opts) do
    Task
    |> AshPaperTrail.Resource.Info.version_resource()
    |> Ash.Query.filter(
      version_source_id in ^ids and
        version_action_name in [:complete, :skip, :skip_left_alone]
    )
    |> Ash.Query.sort(version_inserted_at: :asc)
    |> Ash.read!(tenant: opts[:tenant], authorize?: false)
    |> Map.new(&{&1.version_source_id, &1.correlation_id})
  end

  @doc "The tasks that are due and whose time is before `now`, the oldest first."
  def overdue(%DateTime{} = now, opts \\ []) do
    Task
    |> Ash.Query.filter(state == :due and due_at < ^now)
    |> Ash.Query.sort(due_at: :asc)
    |> Ash.Query.load(@facts)
    |> Ash.read(opts)
  end

  @doc """
  The tasks that need somebody now (ADR 0065): each task that is due and
  whose time is before the end of today in the organisation, the urgent
  ones first (ADR 0140), then the oldest. A task of an earlier day that is still due is one of them.

  Returns `%{rows: rows, total: total}`. A row is
  `%{kind: :task, record: task, phase: phase}`, with the phase `:overdue` or
  `:due` at the instant `:now` of `opts`. There are at most `:limit` rows,
  and `total` counts each such task. A role that cannot complete a task
  gets no row: it can do nothing about one.

  After them come the boosters that are due (ADR 0134, which amends
  ADR 0065): each vaccination of `Rescord.Journal.boosters_due/1` that no
  task that is due names, as `%{kind: :booster, record: entry, vaccination:
  vaccination, due_on: date}`, for a role that can plan a task. A planned
  booster is thus one row, its task.
  """
  @spec attention(term, keyword) :: {:ok, %{rows: [map], total: non_neg_integer}} | {:error, term}
  def attention(role, opts \\ []) do
    {now, opts} = Keyword.pop(opts, :now, DateTime.utc_now())
    {limit, opts} = Keyword.pop(opts, :limit, 8)

    with {:ok, tasks} <- due_tasks(role, now, limit, opts),
         {:ok, boosters} <- boosters(role, now, opts) do
      rows = Enum.take(tasks.rows ++ boosters, limit)
      {:ok, %{rows: rows, total: tasks.total + length(boosters)}}
    end
  end

  defp due_tasks(role, now, limit, opts) do
    if role_can?(role, :complete) do
      today = Rescord.Accounts.local_date(opts[:tenant], now)
      {_start, finish} = Rescord.Accounts.day_range(opts[:tenant], today)
      query = Ash.Query.filter(Task, state == :due and due_at < ^finish)

      with {:ok, total} <- Ash.count(query, opts),
           {:ok, tasks} <-
             query
             |> Ash.Query.sort(rank: :asc, due_at: :asc, title: :asc, id: :asc)
             |> Ash.Query.limit(limit)
             |> Ash.Query.load(@facts)
             |> Ash.read(opts) do
        rows = for task <- tasks, do: %{kind: :task, record: task, phase: phase(task, now)}
        {:ok, %{rows: rows, total: total}}
      end
    else
      {:ok, %{rows: [], total: 0}}
    end
  end

  # The boosters that are due and that no due task names.
  defp boosters(role, now, opts) do
    if role_can?(role, :plan) do
      today = Rescord.Accounts.local_date(opts[:tenant], now)

      with {:ok, due} <- Rescord.Journal.boosters_due([today: today] ++ opts),
           ids = Enum.map(due, & &1.vaccination.id),
           {:ok, planned} <-
             Task
             |> Ash.Query.filter(state == :due and vaccination_id in ^ids)
             |> Ash.Query.select([:vaccination_id])
             |> Ash.read(opts) do
        named = MapSet.new(planned, & &1.vaccination_id)

        {:ok,
         for booster <- due, not MapSet.member?(named, booster.vaccination.id) do
           %{
             kind: :booster,
             record: booster.entry,
             vaccination: booster.vaccination,
             due_on: booster.due_on
           }
         end}
      end
    else
      {:ok, []}
    end
  end

  @doc """
  The tasks of a calendar (ADR 0074): each task whose time is at `:from` of
  `opts` or after it, in the order of their times, `:limit` of them at
  most, each with its kind and its subjects.

  `scope` says which tasks: `:all`, `{:mine, user_id}` for the tasks that
  name a user, or `{:mine_and_open, user_id}` for those and the tasks that
  are for each member. Returns an entry for each task:
  `%{kind: :task, record: task, at: due_at}`.
  """
  @spec calendar(:all | {:mine | :mine_and_open, String.t()}, keyword) ::
          {:ok, [map]} | {:error, term}
  def calendar(scope, opts) do
    {from, opts} = Keyword.pop!(opts, :from)
    {limit, opts} = Keyword.pop(opts, :limit, 2_000)

    with {:ok, tasks} <-
           Task
           |> Ash.Query.filter(due_at >= ^from)
           |> named(scope)
           |> Ash.Query.sort(due_at: :asc, title: :asc, id: :asc)
           |> Ash.Query.limit(limit)
           |> Ash.Query.load(@facts)
           |> Ash.read(opts) do
      {:ok, for(task <- tasks, do: %{kind: :task, record: task, at: task.due_at})}
    end
  end

  defp named(query, :all), do: query
  defp named(query, {:mine, user_id}), do: for_person(query, user_id)

  # A task with no member is for each member.
  defp named(query, {:mine_and_open, user_id}) do
    Ash.Query.filter(
      query,
      ^user_id in assignee_ids or fragment("cardinality(?) = 0", assignee_ids)
    )
  end

  # A task done this long after its time is still on time (ADR 0116).
  @grace 3_600

  @doc """
  The counts of the tasks of each day from `first` to `last`, both in, in
  the time zone of the organisation (ADR 0116): a map from each date of
  the range to

      %{total: 9, on_time: 6, late: 1, skipped: 1, overdue: 1, upcoming: 0}

  A task is `on_time` when it was done by its time plus a grace of one
  hour, and `late` when it was done after that. `overdue` is a task that is
  still due and whose time is before `:now` of `opts`, and `upcoming` one
  whose time is not yet. A cancelled task is archived, and no count has it.

  `:kind` of `opts` counts only the tasks of one kind. The read is as the
  actor of `opts`, and selects only the times and the state of each task:
  the page of a chart has no title or note of a task.
  """
  @spec days(Date.t(), Date.t(), keyword) :: {:ok, %{Date.t() => map}} | {:error, term}
  def days(%Date{} = first, %Date{} = last, opts \\ []) do
    {kind_id, opts} = Keyword.pop(opts, :kind)
    {now, opts} = Keyword.pop(opts, :now, DateTime.utc_now())
    zone = Rescord.Accounts.time_zone_of(opts[:tenant])
    {from, _} = Rescord.Accounts.day_range(opts[:tenant], first)
    {_, to} = Rescord.Accounts.day_range(opts[:tenant], last)

    query =
      Task
      |> Ash.Query.filter(due_at >= ^from and due_at < ^to)
      |> Ash.Query.select([:due_at, :state, :finished_at])

    query = if kind_id, do: Ash.Query.filter(query, kind_id == ^kind_id), else: query

    with {:ok, tasks} <- Ash.read(query, opts) do
      empty = %{total: 0, on_time: 0, late: 0, skipped: 0, overdue: 0, upcoming: 0}
      blank = Map.new(Date.range(first, last), &{&1, empty})

      counts =
        Enum.reduce(tasks, blank, fn task, counts ->
          date =
            task.due_at |> DateTime.shift_zone!(zone, Tz.TimeZoneDatabase) |> DateTime.to_date()

          Map.update!(counts, date, fn count ->
            count
            |> Map.update!(:total, &(&1 + 1))
            |> Map.update!(outcome(task, now), &(&1 + 1))
          end)
        end)

      {:ok, counts}
    end
  end

  @doc """
  When the tasks due from `first` to `last`, both in, were done, in the
  time zone of the organisation (ADR 0120):

      %{
        done: %{{weekday, hour} => tasks done then},
        due: %{hour => %{done: tasks due in that hour and done, late: done late}}
      }

  `weekday` is 1 for Monday to 7 for Sunday, and `hour` is 0 to 23. `done`
  has a key for each hour of each day of the week, and `due` for each hour.
  Only a task that is done counts, and it is `late` when it was done more
  than the grace of one hour after its time, as `days/3` says. The read is
  as the actor of `opts`, selects only the times and the state, and counts
  the tasks of the refuge, never of a person.
  """
  @spec hours(Date.t(), Date.t(), keyword) :: {:ok, map} | {:error, term}
  def hours(%Date{} = first, %Date{} = last, opts \\ []) do
    zone = Rescord.Accounts.time_zone_of(opts[:tenant])
    {from, _} = Rescord.Accounts.day_range(opts[:tenant], first)
    {_, to} = Rescord.Accounts.day_range(opts[:tenant], last)

    Task
    |> Ash.Query.filter(due_at >= ^from and due_at < ^to and state == :done)
    |> Ash.Query.select([:due_at, :state, :finished_at])
    |> Ash.read(opts)
    |> case do
      {:ok, tasks} -> {:ok, by_hour(tasks, zone)}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  The doses that were due and not given (ADR 0122): the tasks of the
  prescriptions of `prescription_ids`, due from `first` to `last`, both
  in, that were skipped, or are still due after their time (`:now` of
  `opts`). A map from the id of each prescription to the instants at which
  its doses were due. The read is as the actor of `opts`.
  """
  @spec missed_doses([Ecto.UUID.t()], Date.t(), Date.t(), keyword) ::
          {:ok, %{Ecto.UUID.t() => [DateTime.t()]}} | {:error, term}
  def missed_doses(prescription_ids, %Date{} = first, %Date{} = last, opts \\ []) do
    {now, opts} = Keyword.pop(opts, :now, DateTime.utc_now())
    {from, _} = Rescord.Accounts.day_range(opts[:tenant], first)
    {_, to} = Rescord.Accounts.day_range(opts[:tenant], last)

    Task
    |> Ash.Query.filter(
      prescription_id in ^prescription_ids and due_at >= ^from and due_at < ^to and
        (state == :skipped or (state == :due and due_at < ^now))
    )
    |> Ash.Query.select([:prescription_id, :due_at, :state])
    |> Ash.read(opts)
    |> case do
      {:ok, tasks} ->
        {:ok,
         tasks
         |> Enum.sort_by(& &1.due_at, DateTime)
         |> Enum.group_by(& &1.prescription_id, & &1.due_at)}

      {:error, error} ->
        {:error, error}
    end
  end

  defp by_hour(tasks, zone) do
    blank = %{
      done: Map.new(for(day <- 1..7, hour <- 0..23, do: {{day, hour}, 0})),
      due: Map.new(0..23, &{&1, %{done: 0, late: 0}})
    }

    for %{finished_at: %DateTime{} = finished} = task <- tasks, reduce: blank do
      counts ->
        finished_here = DateTime.shift_zone!(finished, zone, Tz.TimeZoneDatabase)
        due_hour = DateTime.shift_zone!(task.due_at, zone, Tz.TimeZoneDatabase).hour
        late? = outcome(task, finished) == :late
        when_done = {Date.day_of_week(finished_here), finished_here.hour}

        %{
          done: Map.update!(counts.done, when_done, &(&1 + 1)),
          due:
            Map.update!(counts.due, due_hour, fn hour ->
              %{done: hour.done + 1, late: hour.late + if(late?, do: 1, else: 0)}
            end)
        }
    end
  end

  defp outcome(%{state: :done, finished_at: %DateTime{} = finished, due_at: due}, _now) do
    if DateTime.diff(finished, due, :second) <= @grace, do: :on_time, else: :late
  end

  defp outcome(%{state: :done}, _now), do: :on_time
  defp outcome(%{state: :skipped}, _now), do: :skipped
  defp outcome(task, now), do: if(phase(task, now) == :overdue, do: :overdue, else: :upcoming)
  @doc "One task with its kind and its subjects, or `nil`."
  def task_with_facts(id, opts \\ []), do: task(id, Keyword.put(opts, :load, @facts))

  @doc """
  Where a task is at an instant: `:overdue` for a task that is due and whose
  time is before the instant, and its state in each other case.
  """
  @spec phase(map, DateTime.t()) :: :overdue | :due | :done | :skipped
  def phase(%{state: :due, due_at: due_at}, %DateTime{} = now) do
    if DateTime.before?(due_at, now), do: :overdue, else: :due
  end

  def phase(%{state: state}, _now), do: state

  @doc "The names of what a task is for, in one list. Empty for a task with no subject."
  def subject_names(%Task{subjects: subjects}) when is_list(subjects) do
    for subject <- subjects, name = subject_name(subject), not is_nil(name), do: name
  end

  defp subject_name(%TaskSubject{resident: %{} = resident})
       when not is_struct(resident, Ash.NotLoaded), do: resident.name || "A resident with no name"

  defp subject_name(%TaskSubject{group: %{members: _} = group}),
    do: Rescord.Residents.group_name(group)

  defp subject_name(%TaskSubject{location: %{name: name}}), do: name
  defp subject_name(_subject), do: nil

  @doc """
  The routines of the organisation with the kind of each, in the order of
  their titles. Each one has the metadata `:next`: the time of its first
  task that is due after `now`, or `nil`.
  """
  def routines_with_facts(now \\ DateTime.utc_now(), opts \\ []) do
    with {:ok, routines} <-
           Routine
           |> Ash.Query.sort(title: :asc, id: :asc)
           |> Ash.Query.load(kind: [:label])
           |> Ash.read(opts),
         {:ok, coming} <-
           Task
           |> Ash.Query.filter(not is_nil(routine_id) and state == :due and due_at >= ^now)
           |> Ash.Query.sort(due_at: :asc)
           |> Ash.Query.select([:routine_id, :due_at])
           |> Ash.read(opts) do
      # The first task of each routine is its next one: the list is in order.
      next = coming |> Enum.uniq_by(& &1.routine_id) |> Map.new(&{&1.routine_id, &1.due_at})

      {:ok, Enum.map(routines, &Ash.Resource.put_metadata(&1, :next, next[&1.id]))}
    end
  end

  @doc """
  Whether a routine names the resident, or one of the groups of
  `group_ids` (issue 43). Read as the actor.
  """
  @spec routine_names?(Ecto.UUID.t(), [Ecto.UUID.t()], keyword) :: {:ok, boolean} | {:error, term}
  def routine_names?(resident_id, group_ids, opts \\ []) do
    with {:ok, routines} <-
           Routine |> Ash.Query.select([:id, :resident_ids, :group_ids]) |> Ash.read(opts) do
      {:ok,
       Enum.any?(
         routines,
         &(resident_id in &1.resident_ids or Enum.any?(&1.group_ids, fn id -> id in group_ids end))
       )}
    end
  end

  @doc """
  When a routine that has just started has its first task, as of `now`
  (ADR 0150):

    * `{:ok, {:made, instant}}` - the earliest task of it that exists and is
      due from `now`;
    * `{:ok, {:later, instant}}` - no task exists yet, because the first
      time of the pattern is further ahead than the days ahead;
    * `{:ok, nil}` - the pattern has no time from `now` to its last day.

  Read as the actor.
  """
  @spec first_time_of(Routine.t(), DateTime.t(), keyword) ::
          {:ok, {:made | :later, DateTime.t()} | nil} | {:error, term}
  def first_time_of(%Routine{} = routine, %DateTime{} = now, opts) do
    with {:ok, task} <-
           Task
           |> Ash.Query.filter(routine_id == ^routine.id and state == :due and due_at >= ^now)
           |> Ash.Query.sort(due_at: :asc)
           |> Ash.Query.limit(1)
           |> Ash.read_one(opts) do
      case task do
        nil -> {:ok, later_time(routine, now, opts[:tenant])}
        task -> {:ok, {:made, task.due_at}}
      end
    end
  end

  # The longest step of a pattern is 36 months, so three years and a month
  # after the first day have the first time of each pattern that has one.
  defp later_time(routine, now, tenant) do
    organisation = Rescord.Accounts.organisation_of(tenant)
    from = Enum.max([Rescord.Accounts.local_date(organisation, now), routine.starts_on], Date)
    {_start, until} = Rescord.Accounts.day_range(organisation, Date.shift(from, month: 37))

    case SyncTasks.instants(routine, organisation, now, until) do
      [first | _later] -> {:later, first}
      [] -> nil
    end
  end

  @doc "The time of the next task of a routine that `routines_with_facts/2` read, or `nil`."
  def next_task_at(%Routine{} = routine), do: Ash.Resource.get_metadata(routine, :next)

  @doc """
  Makes the tasks of each routine of an organisation up to its horizon, as
  of `now`. The job calls this each hour. It asks no policy: no person is
  there. Returns the number of routines that got tasks.

  A fault in one routine does not stop the others. The log names the
  routine and the fault.
  """
  @spec generate(Ash.Resource.record(), DateTime.t()) :: non_neg_integer
  def generate(organisation, now \\ DateTime.utc_now()) do
    internal = [tenant: organisation, authorize?: false]

    Routine
    |> Ash.Query.filter(paused == false)
    |> Ash.read!(internal)
    |> Enum.reject(&up_to_date?(&1, organisation, now))
    |> Enum.count(fn routine ->
      case routine
           |> Ash.Changeset.for_update(:generate, %{now: now}, internal)
           |> Ash.update() do
        {:ok, _routine} ->
          true

        {:error, error} ->
          Rescord.Log.failure(:error, "The routine #{routine.id} got no tasks", error)
          false
      end
    end)
  end

  # A routine whose tasks exist up to its horizon, or up to the end of its
  # last day, needs no write. A routine that ended thus costs nothing.
  defp up_to_date?(%{generated_until: nil}, _organisation, _now), do: false

  defp up_to_date?(routine, organisation, now) do
    horizon = SyncTasks.horizon(routine, organisation, now)

    limit =
      case routine.ends_on do
        nil ->
          horizon

        ends_on ->
          {_start, finish} = Rescord.Accounts.day_range(organisation, ends_on)
          Enum.min([horizon, finish], DateTime)
      end

    DateTime.compare(routine.generated_until, limit) != :lt
  end

  @doc """
  Whether a role can run an action of a routine at all. A page asks this to
  decide what to show. The policy decides when the action runs.
  """
  @spec role_can_routine?(atom | nil, atom) :: boolean
  def role_can_routine?(role, action), do: Rescord.Accounts.granted?(role, Routine, action)

  @doc "The leads of a reminder, in minutes (`Rescord.Tasks.Lead`)."
  @spec leads() :: [non_neg_integer]
  defdelegate leads, to: Rescord.Tasks.Lead, as: :values

  # How late a task can be and still remind: a task planned in the past
  # reminds nobody (ADR 0142).
  @late_minutes 15

  @doc """
  The tasks of an organisation whose reminder is due at `now`, for the job
  of the reminders (ADR 0142): due, with a lead and no reminder sent,
  whose time less the lead has come, and whose time is at most 15 minutes
  ago. It reads with no policy: the job then reads each task as each
  person that it reminds.

  A task for anybody is there too: the job asks the roster who is on at
  its time (ADR 0139). The tasks know nothing of the roster.
  """
  @spec to_remind(term, DateTime.t()) :: [Task.t()]
  def to_remind(tenant, %DateTime{} = now) do
    now = DateTime.truncate(now, :second)
    from = DateTime.add(now, -@late_minutes, :minute)
    until = DateTime.add(now, Enum.max(leads()), :minute)

    Task
    |> Ash.Query.filter(
      state == :due and not is_nil(remind_before) and is_nil(reminded_at) and
        due_at >= ^from and due_at <= ^until
    )
    |> Ash.Query.sort(due_at: :asc, id: :asc)
    |> Ash.read!(tenant: tenant, authorize?: false)
    |> Enum.filter(fn task ->
      DateTime.compare(DateTime.add(task.due_at, -task.remind_before, :minute), now) != :gt
    end)
  end

  @doc """
  Marks that the reminder of a task is sent, for the job of the reminders.
  It refuses a task whose reminder another run sent first
  (`Ash.Error.Changes.StaleRecord`), so two runs at once send once.
  """
  @spec mark_reminded_for_job(Task.t(), keyword) :: {:ok, Task.t()} | {:error, term}
  def mark_reminded_for_job(%Task{} = task, opts) do
    task
    |> Ash.Changeset.for_update(:mark_reminded, %{}, Keyword.put(opts, :authorize?, false))
    |> Ash.update()
  end

  @doc "Whether a role can run an action of a plan of care at all (ADR 0141)."
  @spec role_can_plan?(atom | nil, atom) :: boolean
  def role_can_plan?(role, action), do: Rescord.Accounts.granted?(role, Plan, action)

  @doc "Whether a role can run an action of a run of a plan at all: `:apply` or `:stop`."
  @spec role_can_run?(atom | nil, atom) :: boolean
  def role_can_run?(role, action), do: Rescord.Accounts.granted?(role, PlanRun, action)

  @doc """
  Applies a plan to each resident of `resident_ids` from day 0 `starts_on`
  (ADR 0141): one run for each resident, each with its tasks, all in one
  transaction, so a refusal for one resident makes none. `assignee_ids`
  are the members that the tasks are for; none is each member.
  """
  @spec apply_plan(String.t(), [String.t()], Date.t(), [String.t()], keyword) ::
          {:ok, [PlanRun.t()]} | {:error, term}
  def apply_plan(plan_id, resident_ids, %Date{} = starts_on, assignee_ids, opts) do
    # One correlation id for each run and each task (ADR 0101).
    opts = Rescord.Correlation.start(opts)

    Ash.transact(
      [PlanRun, Task],
      fn ->
        Enum.reduce_while(Enum.uniq(resident_ids), {:ok, []}, fn resident_id, {:ok, runs} ->
          PlanRun
          |> Ash.Changeset.for_create(
            :apply,
            %{
              plan_id: plan_id,
              resident_id: resident_id,
              starts_on: starts_on,
              assignee_ids: assignee_ids
            },
            opts
          )
          |> Ash.create()
          |> case do
            {:ok, run} -> {:cont, {:ok, [run | runs]}}
            {:error, error} -> {:halt, {:error, error}}
          end
        end)
      end,
      tenant: opts[:tenant]
    )
    |> case do
      {:ok, {:ok, runs}} -> {:ok, Enum.reverse(runs)}
      {:ok, {:error, error}} -> {:error, error}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  Whether a role can run an action of a task at all. A page asks this to
  decide what to show. The policy decides when the action runs.
  """
  @spec role_can?(atom | nil, atom) :: boolean
  def role_can?(role, action), do: Rescord.Accounts.granted?(role, Task, action)

  @doc """
  The ids of the tasks of `query` that a person can still choose in a list
  (ADR 0137): those that are due. A page that holds a choice of tasks asks
  this after the list reads again, with the query of the list narrowed to
  the chosen ids, so a task that another member finished, or that left the
  list, leaves the choice.
  """
  @spec choosable(Ash.Query.t(), keyword) :: {:ok, [String.t()]} | {:error, term}
  def choosable(query, opts \\ []) do
    query
    |> Ash.Query.unset([:load])
    |> Ash.Query.filter(state == :due)
    |> Ash.Query.select([:id])
    |> Ash.read(Keyword.take(opts, [:actor, :tenant]))
    |> case do
      {:ok, tasks} -> {:ok, Enum.map(tasks, & &1.id)}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  Marks done each task of `query` that is still due (issue 39): the tasks
  that a person chose in a list, as a collection of Cinder gives them. Each
  task is done with its own action, as the Done button does, in one
  transaction with one correlation id (ADR 0101): a refused task completes
  none. A chosen task that is no longer due is left as it is. Returns the
  number of tasks that it completed.
  """
  @spec complete_chosen(Ash.Query.t(), keyword) :: {:ok, non_neg_integer} | {:error, term}
  def complete_chosen(query, opts \\ []),
    do: each_chosen(query, opts, &(&1.state == :due), &complete_task(&1, %{}, &2))

  @doc """
  Takes each task of `query` that is still due and that the actor does not
  have yet, as `complete_chosen/2` completes them.
  """
  @spec take_chosen(Ash.Query.t(), keyword) :: {:ok, non_neg_integer} | {:error, term}
  def take_chosen(query, opts \\ []) do
    user_id = opts[:actor] && opts[:actor].id
    each_chosen(query, opts, &(&1.state == :due and user_id not in &1.assignee_ids), &take_task/2)
  end

  # A collection of Cinder passes its own options too, such as `bulk_options`.
  defp each_chosen(query, opts, wanted?, action) do
    opts = opts |> Keyword.take([:actor, :tenant, :context]) |> Rescord.Correlation.start()

    with {:ok, tasks} <- Ash.read(query, Keyword.take(opts, [:actor, :tenant])) do
      Ash.transact(
        Task,
        fn ->
          tasks
          |> Enum.filter(wanted?)
          |> Enum.reduce_while({:ok, 0}, fn task, {:ok, count} ->
            case action.(task, opts) do
              {:ok, _task} -> {:cont, {:ok, count + 1}}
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

  @doc """
  Whether a role can complete this task. A task that names a prescription
  or a vaccination (ADR 0134) writes the dose or the booster in the
  journal as the member who completes it, so it takes the power to write
  in the journal as well.
  """
  @spec role_can_complete?(atom | nil, map) :: boolean
  def role_can_complete?(role, %{prescription_id: nil, vaccination_id: nil}),
    do: role_can?(role, :complete)

  def role_can_complete?(role, %{prescription_id: nil} = task)
      when not is_map_key(task, :vaccination_id), do: role_can?(role, :complete)

  def role_can_complete?(role, _task),
    do: role_can?(role, :complete) and Rescord.Journal.role_can_write?(role)
end
