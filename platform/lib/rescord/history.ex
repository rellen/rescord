defmodule Rescord.History do
  @moduledoc """
  Reads the versions of the records of a temporal resource as changes, with
  no database (ADR 0035).

  A temporal resource keeps each version of a record as a row with a period
  (ADR 0012). The first version of a record is where it started, each later
  version is a change, and a last version whose period has an end is where
  it ended. A domain reads the versions of a resource, and this module says
  what happened and when.

  ## Examples

      iex> versions = [
      ...>   %{id: "a", valid_at: %{lower: ~U[2026-11-16 08:00:00Z], upper: ~U[2026-11-16 09:00:00Z]}, user_id: "u"},
      ...>   %{id: "a", valid_at: %{lower: ~U[2026-11-16 09:00:00Z], upper: ~U[2026-11-16 10:00:00Z]}, user_id: "v"}
      ...> ]
      iex> for change <- Rescord.History.changes(versions), do: {change.kind, change.at}
      [
        started: ~U[2026-11-16 08:00:00Z],
        changed: ~U[2026-11-16 09:00:00Z],
        ended: ~U[2026-11-16 10:00:00Z]
      ]
  """

  @typedoc """
  One change of a record:

    * `kind` - `:started`, `:changed` or `:ended`;
    * `at` - the instant of the change;
    * `record` - the version that the change made. For an end, it is the
      last version of the record;
    * `user_id` - the user who made the change. The versions do not say who
      ended a record, so an end has `nil`.
    * `correlation_id` - the id of the act of the version (ADR 0101), or
      `nil` for a version from before it, and for an end.
  """
  @type change :: %{
          kind: :started | :changed | :ended,
          at: DateTime.t(),
          record: map,
          user_id: String.t() | nil,
          correlation_id: String.t() | nil
        }

  @doc """
  The changes of the records of a list of versions, in the order of time.
  A version is a record with `id`, `valid_at` and `user_id`.
  """
  @spec changes([map]) :: [change]
  def changes(versions) do
    versions
    |> Enum.group_by(& &1.id)
    |> Enum.flat_map(fn {_id, rows} ->
      of_record(Enum.sort_by(rows, & &1.valid_at.lower, DateTime))
    end)
    |> Enum.sort_by(& &1.at, DateTime)
  end

  require Ash.Expr
  require Ash.Query
  require Ash.Sort

  @far_past ~U[0001-01-01 00:00:00Z]
  @far_future ~U[9999-12-31 23:59:59Z]

  @doc """
  The versions of the records of `query`, a query of a version resource,
  that have a change in the window of `opts`, each record with all of its
  versions, so that `changes/1` says which change started it (issue 45).

  The window is `:after` and `:before`, instants that it holds neither of,
  and `:limit`, at most how many versions in the window, the newest first,
  name the records to read. A record has a change at the start of each
  version, and its end at the end of its last, so the newest `:limit`
  changes in the window are changes of those records. With no option it
  reads each version of the query, as `Ash.read!/2` does.

  The domain reads with no policy, after the resident decided (ADR 0063).
  """
  @spec versions(Ash.Query.t(), keyword) :: [map]
  def versions(query, opts) do
    {window, opts} = Keyword.split(opts, [:after, :before, :limit])

    if window == [] do
      Ash.read!(query, Keyword.put(opts, :authorize?, false))
    else
      ids = ids_in_window(query, window, opts)

      query
      |> Ash.Query.filter(id in ^ids)
      |> Ash.read!(Keyword.put(opts, :authorize?, false))
    end
  end

  @doc "Whether an instant is in the window of `versions/2`."
  @spec in_window?(DateTime.t(), keyword) :: boolean
  def in_window?(at, opts) do
    DateTime.after?(at, opts[:after] || @far_past) and
      DateTime.before?(at, opts[:before] || @far_future)
  end

  # The newest change of a version in the window: its start, or its end,
  # whichever is the later of those in the window. GREATEST leaves out a
  # NULL, so a version with neither in the window has none.
  defp ids_in_window(query, window, opts) do
    later = window[:after] || @far_past
    earlier = window[:before] || @far_future

    newest =
      Ash.Expr.expr(
        fragment(
          "GREATEST(CASE WHEN lower(?) > ? AND lower(?) < ? THEN lower(?) END, CASE WHEN upper(?) > ? AND upper(?) < ? THEN upper(?) END)",
          valid_at,
          ^later,
          valid_at,
          ^earlier,
          valid_at,
          valid_at,
          ^later,
          valid_at,
          ^earlier,
          valid_at
        )
      )

    query
    |> Ash.Query.filter(not is_nil(^newest))
    |> Ash.Query.sort([{Ash.Sort.expr_sort(^newest, :utc_datetime_usec), :desc}])
    |> then(&if(window[:limit], do: Ash.Query.limit(&1, window[:limit]), else: &1))
    |> Ash.Query.select([:id])
    |> Ash.read!(Keyword.put(opts, :authorize?, false))
    |> Enum.map(& &1.id)
    |> Enum.uniq()
  end

  defp of_record(rows) do
    made =
      rows
      |> Enum.with_index()
      |> Enum.map(fn {row, index} ->
        %{
          kind: kind(row, index),
          at: row.valid_at.lower,
          record: row,
          user_id: Map.get(row, :user_id),
          correlation_id: Map.get(row, :correlation_id)
        }
      end)

    last = List.last(rows)

    # A record that a member archived has its end in its last version.
    if last.valid_at.upper && not archived?(last),
      do:
        made ++
          [
            %{
              kind: :ended,
              at: last.valid_at.upper,
              record: last,
              user_id: nil,
              correlation_id: nil
            }
          ],
      else: made
  end

  defp kind(row, index) do
    cond do
      archived?(row) -> :ended
      index == 0 -> :started
      true -> :changed
    end
  end

  defp archived?(row), do: not is_nil(Map.get(row, :archived_at))
end
