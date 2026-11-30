defmodule Rescord.Timeline do
  @moduledoc """
  The timeline of a resident (`docs/domain.md`, section 5.6, ADR 0035 and
  issue 45): its journal entries together with the changes that Rescord
  recorded, newest first.

  A top-level boundary, as `Rescord.Attention` is (ADR 0065): each domain
  gives its part with a bound (`Rescord.Journal.changes/2`,
  `Rescord.Residents.changes/2` and `Rescord.Locations.changes/2`), and this
  module puts them together. It lives outside the journal so that it can
  read the tasks too, which depend on the journal.

  The resident decides, as ADR 0035 says: a person who cannot read it gets
  nothing.
  """

  use Boundary,
    top_level?: true,
    deps: [Rescord, Rescord.Journal, Rescord.Locations, Rescord.Residents]

  alias Rescord.{Journal, Locations, Residents}

  # The order of two events at one instant, the newest first: the name of
  # a new resident is before its arrival.
  @order [
    :name,
    :arrival,
    :placement,
    :group_member,
    :absence,
    :departure,
    :entry,
    :episode,
    :allergy
  ]

  @doc "The subjects of the events of a timeline."
  @spec subjects() :: [atom]
  def subjects, do: @order

  @doc """
  The events of the timeline of a resident, newest first.

  Each event has `subject`, `kind`, `at`, `record`, `user_id` and
  `correlation_id`, as `Rescord.Journal.changes/2` says. The options:

    * `:after` and `:before` - instants that the events are between;
    * `:limit` - at most how many events, the newest;
    * `:only` - the subjects to read;
    * `:kinds` - the kinds of journal entry to read.

  Each domain reads at most `:limit` events of each of its subjects, so the
  read has a bound however old the resident is. The other options go to
  each read: `:actor` and `:tenant`.
  """
  @spec events(String.t(), keyword) :: {:ok, [map]} | {:error, term}
  def events(resident_id, opts \\ []) do
    others = Keyword.delete(opts, :kinds)

    with {:ok, journal} <- Journal.changes(resident_id, opts) do
      events =
        (journal ++
           Residents.changes(resident_id, others) ++ Locations.changes(resident_id, others))
        |> Enum.sort_by(&{DateTime.to_unix(&1.at, :microsecond), order(&1.subject)}, :desc)

      {:ok, if(opts[:limit], do: Enum.take(events, opts[:limit]), else: events)}
    end
  end

  defp order(subject), do: Enum.find_index(@order, &(&1 == subject))
end
