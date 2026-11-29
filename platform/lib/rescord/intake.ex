defmodule Rescord.Intake do
  @moduledoc """
  What is left to do for a new resident (issue 43, ADR 0136): the lines of
  "To finish the intake" on the page of a resident.

  Rescord works the lines out from the records and stores nothing. Each
  line goes when its record is there:

  | Line | Goes when | Left out when |
  | --- | --- | --- |
  | `:place` | it has a home | the organisation has no location |
  | `:identifier` | it has one | no kind of identifier is in use, or no other resident of its species has one |
  | `:weight` | it has a measurement in a unit of mass | there is no measure kind |
  | `:photo` | it has a photo | never |
  | `:examination` | it has an entry of that kind | never |
  | `:routines` | a routine names it or one of its groups | never |

  A line is there only for a role with the power that does it, as on the
  first page (ADR 0065). The lines are there while the resident is
  expected, and for `window/0` days after its arrival; never for a
  resident that left.

  Like `Rescord.Attention`, it asks each domain, and each read runs as the
  actor, so the policies decide.
  """

  use Boundary,
    top_level?: true,
    deps: [
      Rescord.Accounts,
      Rescord.Journal,
      Rescord.Lists,
      Rescord.Locations,
      Rescord.Photos,
      Rescord.Residents,
      Rescord.Tasks
    ]

  alias Rescord.{Accounts, Journal, Lists, Locations, Photos, Residents, Tasks}

  # The days after the arrival in which the lines show (call 11).
  @window 30

  @typedoc "A line of the intake."
  @type step :: :place | :identifier | :weight | :photo | :examination | :routines

  @doc "The days after the arrival in which the lines show."
  @spec window() :: pos_integer
  def window, do: @window

  @doc """
  The lines that are left for a resident, in their order. The resident has
  its status, arrival, species and identifiers loaded, as
  `Rescord.Residents.resident_with_facts/2` gives it. Options: `:role`,
  `:actor` and `:tenant`, and `:today`, a date of the organisation.
  """
  @spec steps(map, keyword) :: {:ok, [step]} | {:error, term}
  def steps(resident, opts) do
    {role, opts} = Keyword.pop(opts, :role)
    {today, opts} = Keyword.pop_lazy(opts, :today, fn -> Accounts.today(opts[:tenant]) end)

    if new?(resident, today) do
      lines(resident, role, opts)
    else
      {:ok, []}
    end
  end

  # Expected, or arrived in the window.
  defp new?(%{status: :expected}, _today), do: true
  defp new?(%{status: :left}, _today), do: false

  defp new?(%{arrival: %{arrived_on: %Date{} = arrived_on}}, today),
    do: Date.diff(today, arrived_on) <= @window

  defp new?(_resident, _today), do: false

  defp lines(resident, role, opts) do
    checks = [
      place: {Locations.role_can?(role, :placement, :place), fn -> place(resident, opts) end},
      identifier:
        {Residents.role_can?(role, :identifier, :add), fn -> identifier(resident, opts) end},
      weight: {Journal.role_can_write?(role), fn -> weight(resident, opts) end},
      photo: {Photos.role_can?(role, :photo, :add), fn -> photo(resident, opts) end},
      examination: {Journal.role_can_write?(role), fn -> examination(resident, opts) end},
      routines: {Tasks.role_can_routine?(role, :start), fn -> routines(resident, opts) end}
    ]

    Enum.reduce_while(checks, {:ok, []}, fn
      {_step, {false, _check}}, acc ->
        {:cont, acc}

      {step, {true, check}}, {:ok, steps} ->
        case check.() do
          {:ok, true} -> {:cont, {:ok, steps ++ [step]}}
          {:ok, false} -> {:cont, {:ok, steps}}
          {:error, error} -> {:halt, {:error, error}}
        end
    end)
  end

  # Each check answers whether the line is left to do.

  defp place(resident, opts) do
    case Locations.locations(opts) do
      {:ok, []} ->
        {:ok, false}

      {:ok, _locations} ->
        with {:ok, homes} <- Locations.home(resident.id, opts), do: {:ok, homes == []}

      {:error, error} ->
        {:error, error}
    end
  end

  defp identifier(%{identifiers: [_ | _]}, _opts), do: {:ok, false}

  defp identifier(resident, opts) do
    case Lists.offered_values(:identifier_kind, opts) do
      {:ok, []} -> {:ok, false}
      {:ok, _kinds} -> Residents.species_has_identifiers?(resident.species_id, resident.id, opts)
      {:error, error} -> {:error, error}
    end
  end

  defp weight(resident, opts) do
    with {:ok, kinds} <- Lists.values(:measure_kind, opts),
         {:ok, entries} <- weighed(kinds, resident, opts) do
      {:ok, kinds != [] and not Enum.any?(entries, &mass?/1)}
    end
  end

  defp weighed([], _resident, _opts), do: {:ok, []}
  defp weighed(_kinds, resident, opts), do: Journal.latest_measurements(resident.id, opts)

  defp mass?(entry) do
    match?({:ok, %{unit: %{dimension: :mass}}}, Journal.quantity(entry.measurement))
  end

  defp photo(resident, opts) do
    with {:ok, any?} <- Photos.any_photo?(resident.id, opts), do: {:ok, not any?}
  end

  defp examination(resident, opts) do
    with {:ok, entries} <- Journal.entries(resident.id, opts),
         do: {:ok, not Enum.any?(entries, &(&1.kind == :examination))}
  end

  defp routines(resident, opts) do
    group_ids =
      for {_membership, group} <- Residents.relations(resident.id, opts).groups, do: group.id

    with {:ok, named?} <- Tasks.routine_names?(resident.id, group_ids, opts),
         do: {:ok, not named?}
  end
end
