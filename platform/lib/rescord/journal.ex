defmodule Rescord.Journal do
  @moduledoc """
  The journal of each resident: what the members write about it, with its
  medical history (`docs/domain.md`, section 5.6, and ADR 0030).

  A member writes an entry with `write_entry/2`. The facts of a medical
  kind, such as the value of a measurement, are arguments of that one
  action. `entries/2` gives the journal of a resident with those facts, the
  newest first.

  Each resource here is temporal (ADR 0012), so a correction keeps the entry
  as it was. Pass `as_of:` in the options of a function to read the journal
  as it was at a past instant.
  """

  use Ash.Domain,
    otp_app: :rescord,
    extensions: [AshBoundary, AshPaperTrail.Domain]

  alias Rescord.Journal.{EntryKind, Episode, JournalEntry, Series}

  require Ash.Query

  boundary do
    # A relationship and a signal listener are checked too (ADR 0066).
    check aliases: true

    deps [
      Rescord,
      Rescord.Accounts,
      Rescord.Lists,
      Rescord.Residents,
      Rescord.Locations,
      Rescord.Storage.Scan
    ]

    # A page reads a series of measurements, which is no resource.
    exports [Rescord.Journal.Series, Rescord.Journal.Series.Point, Rescord.Journal.Standard]
  end

  paper_trail do
    include_versions? true
  end

  resources do
    resource Rescord.Journal.JournalEntry do
      define :write_entry, action: :write
      define :correct_entry, action: :correct
      define :track_entry, action: :track
      define :entry, action: :read, get_by: [:id], not_found_error?: false
    end

    resource Rescord.Journal.Episode do
      define :episodes, action: :read
      define :episode, action: :read, get_by: [:id], not_found_error?: false
      define :resolve_episode, action: :resolve
      define :reopen_episode, action: :reopen
      define :revise_episode, action: :revise
      define :remove_episode, action: :remove
    end

    # An allergy or a reaction of a resident (ADR 0133).
    resource Rescord.Journal.Allergy do
      define :record_allergy, action: :record
      define :revise_allergy, action: :revise
      define :remove_allergy, action: :remove
      define :allergy, action: :read, get_by: [:id], not_found_error?: false
    end

    resource Rescord.Journal.Diagnosis
    resource Rescord.Journal.Measurement
    resource Rescord.Journal.Procedure
    resource Rescord.Journal.Vaccination
    resource Rescord.Journal.Prescription
    resource Rescord.Journal.Dose

    resource Rescord.Journal.Attachment do
      define :attach_file, action: :attach
      define :attachment, action: :read, get_by: [:id], not_found_error?: false
      define :remove_attachment, action: :remove
    end
  end

  # The facts of each kind that a page shows.
  @facts [
    :vaccination,
    :prescription,
    :follows,
    episode: [condition: [:label]],
    diagnosis: [condition: [:label]],
    measurement: [measure_kind: [:label, standard_unit: [:label]], unit: [:label]],
    procedure: [procedure_kind: [:label]],
    dose: [:prescription]
  ]

  @doc """
  The journal of a resident: its entries with their facts, the newest first
  by the time that each thing happened. `only: :medical` gives the medical
  history, and `episode: id` the entries about one condition of the
  resident (ADR 0083).
  """
  def entries(resident_id, opts \\ []) do
    {only, opts} = Keyword.pop(opts, :only)
    {episode_id, opts} = Keyword.pop(opts, :episode)

    query = Ash.Query.filter(JournalEntry, resident_id == ^resident_id)

    query =
      if episode_id,
        do: Ash.Query.filter(query, episode_id == ^episode_id),
        else: query

    query =
      if only == :medical,
        do: Ash.Query.filter(query, kind in ^EntryKind.medical()),
        else: query

    query
    |> Ash.Query.sort(happened_at: :desc)
    |> Ash.Query.load(@facts)
    |> Ash.read(opts)
  end

  @doc """
  The query that reads the journal of a resident for a page (ADR 0092):
  its entries with their facts and their files, the newest first. A
  collection of a page reads with it, and adds its filters, its search
  and its page.

  `episode: id` gives the entries about one condition of the resident.
  `entry: id` gives one entry, with each entry that adds to it.
  """
  @spec query_to_journal(String.t(), keyword) :: Ash.Query.t()
  def query_to_journal(resident_id, opts \\ []) do
    {episode_id, opts} = Keyword.pop(opts, :episode)
    {entry_id, opts} = Keyword.pop(opts, :entry)

    JournalEntry
    |> Ash.Query.for_read(:read, %{}, opts)
    |> Ash.Query.filter(resident_id == ^resident_id)
    |> about(episode_id)
    |> around(entry_id)
    |> Ash.Query.sort(happened_at: :desc, id: :desc)
    |> Ash.Query.load([:attachments | @facts])
  end

  defp about(query, nil), do: query
  defp about(query, episode_id), do: Ash.Query.filter(query, episode_id == ^episode_id)

  defp around(query, nil), do: query

  defp around(query, entry_id),
    do: Ash.Query.filter(query, id == ^entry_id or follows_id == ^entry_id)

  @doc "Narrows a query of entries to the medical history: the entries of a medical kind."
  @spec medical(Ash.Query.t()) :: Ash.Query.t()
  def medical(%Ash.Query{} = query), do: Ash.Query.filter(query, kind in ^EntryKind.medical())

  @doc """
  Narrows a query of entries to those with the text, in any case of the
  letters: in the note, in the name of a medication or of a vaccine, or in
  the dose of a prescription. It is the search of the journal of a
  resident.
  """
  @spec with_text(Ash.Query.t(), String.t()) :: Ash.Query.t()
  def with_text(%Ash.Query{} = query, text) when is_binary(text) do
    text = Ash.CiString.new(text)

    Ash.Query.filter(
      query,
      contains(note, ^text) or contains(prescription.medication, ^text) or
        contains(prescription.dose, ^text) or contains(vaccination.vaccine, ^text)
    )
  end

  @doc """
  One entry of the journal of a resident, with its facts, or `nil`: when
  there is no such entry, when it is of another resident, and when the
  actor cannot read it. A page that gets the id of an entry from the
  browser finds the entry with this.
  """
  @spec entry_of(String.t(), String.t(), keyword) ::
          {:ok, Ash.Resource.record() | nil} | {:error, term}
  def entry_of(resident_id, entry_id, opts \\ []) do
    JournalEntry
    |> Ash.Query.filter(resident_id == ^resident_id and id == ^entry_id)
    |> Ash.Query.load(@facts)
    |> Ash.read_one(opts)
  end

  @doc """
  One file of the journal of a resident, or `nil`: when there is no such
  file, when its entry is of another resident, and when the actor cannot
  read it.
  """
  @spec attachment_of(String.t(), String.t(), keyword) ::
          {:ok, Ash.Resource.record() | nil} | {:error, term}
  def attachment_of(resident_id, attachment_id, opts \\ []) do
    with {:ok, %{} = attachment} <- attachment(attachment_id, opts),
         {:ok, %{}} <- entry_of(resident_id, attachment.entry_id, opts) do
      {:ok, attachment}
    end
  end

  # The order of two events at one instant: the name of a new resident is
  # before its arrival.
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

  @doc """
  The part of the journal in the timeline of a resident (`docs/domain.md`,
  section 5.6, ADR 0035 and issue 45): its journal entries, and when each
  of its conditions and allergies changed, newest first.
  `Rescord.Timeline` puts them together with the changes of the other
  domains.

  Each event has `subject`, `kind`, `at`, `record`, `user_id` and
  `correlation_id`. A journal entry has the subject `:entry` and the kind
  `:written`, at the time that the thing happened, and the
  `correlation_id` of its first version, so a correction does not move it.

  An event with the subject `:episode` says that a condition of the
  resident was resolved or was opened again (ADR 0083), or that a later
  diagnosis confirmed a suspected one or ruled it out (ADR 0131): its kind
  is `:resolved`, `:reopened`, `:confirmed` or `:ruled_out`, and it has the
  name of the condition in `condition`. The start of a condition is its
  diagnosis, which is an entry.

  An event with the subject `:allergy` says that an allergy or a reaction
  was recorded, or was ruled out (ADR 0133): its kind is `:recorded` or
  `:ruled_out`, and it has the substance in `substance`.

  The window: `:after` and `:before` are instants that the events are
  between, `:limit` at most how many of the newest of each subject it
  reads, `:only` the subjects to read (`:entry`, `:episode`, `:allergy`),
  and `:kinds` the kinds of entry to read.
  """
  def changes(resident_id, opts \\ []) do
    {window, opts} = Keyword.split(opts, [:after, :before, :limit])
    {only, opts} = Keyword.pop(opts, :only)
    {kinds, opts} = Keyword.pop(opts, :kinds)
    wants? = &(is_nil(only) or &1 in only)

    with {:ok, written} <-
           if(wants?.(:entry), do: written(resident_id, kinds, window, opts), else: {:ok, []}) do
      changes =
        if(wants?.(:episode), do: episode_changes(resident_id, window, opts), else: []) ++
          if(wants?.(:allergy), do: allergy_changes(resident_id, window, opts), else: [])

      {:ok,
       Enum.sort_by(
         written ++ Enum.filter(changes, &Rescord.History.in_window?(&1.at, window)),
         &{DateTime.to_unix(&1.at, :microsecond), order(&1.subject)},
         :desc
       )}
    end
  end

  defp order(subject), do: Enum.find_index(@order, &(&1 == subject))

  # The entries in the window, the newest first, each with the id of the
  # act of its first version.
  defp written(resident_id, kinds, window, opts) do
    query =
      JournalEntry
      |> Ash.Query.filter(resident_id == ^resident_id)
      |> then(&if(kinds, do: Ash.Query.filter(&1, kind in ^kinds), else: &1))
      |> then(
        &if(window[:after], do: Ash.Query.filter(&1, happened_at > ^window[:after]), else: &1)
      )
      |> then(
        &if(window[:before], do: Ash.Query.filter(&1, happened_at < ^window[:before]), else: &1)
      )
      |> then(&if(window[:limit], do: Ash.Query.limit(&1, window[:limit]), else: &1))

    with {:ok, entries} <-
           query
           |> Ash.Query.sort(happened_at: :desc, id: :desc)
           |> Ash.Query.load(@facts)
           |> Ash.read(opts) do
      first = first_correlations(Enum.map(entries, & &1.id), opts)

      {:ok,
       for entry <- entries do
         %{
           subject: :entry,
           kind: :written,
           at: entry.happened_at,
           record: entry,
           user_id: entry.author_id,
           correlation_id: Map.get(first, entry.id)
         }
       end}
    end
  end

  # The id of the act of the first version of each entry. The entries were
  # read as the actor, so their versions are read with no policy.
  defp first_correlations([], _opts), do: %{}

  defp first_correlations(ids, opts) do
    JournalEntry
    |> AshPaperTrail.Resource.Info.version_resource()
    |> Ash.Query.filter(id in ^ids)
    |> Ash.Query.select([:id, :valid_at, :correlation_id])
    |> Ash.read!(tenant: opts[:tenant], authorize?: false)
    |> Enum.group_by(& &1.id)
    |> Map.new(fn {id, versions} ->
      {id, Enum.min_by(versions, & &1.valid_at.lower, DateTime).correlation_id}
    end)
  end

  # When each condition of a resident was resolved and was opened again,
  # from the versions of its episodes. The policy of the versions refuses
  # each actor (ADR 0063), so the resident decides.
  defp episode_changes(resident_id, window, opts) do
    with {:ok, %{id: ^resident_id}} <- Rescord.Residents.resident(resident_id, opts),
         {:ok, conditions} <- Rescord.Lists.values(:condition, opts) do
      labels = Map.new(conditions, &{&1.id, to_string(&1.label)})

      Episode
      |> AshPaperTrail.Resource.Info.version_resource()
      |> Ash.Query.filter(resident_id == ^resident_id)
      |> Rescord.History.versions([tenant: opts[:tenant]] ++ window)
      |> Enum.group_by(& &1.id)
      |> Enum.flat_map(fn {_id, versions} ->
        versions
        |> Enum.sort_by(& &1.valid_at.lower, DateTime)
        |> Enum.chunk_every(2, 1, :discard)
        |> Enum.flat_map(fn [before, version] ->
          case {before.ended_on, version.ended_on, version_certainty(version)} do
            {nil, %Date{}, :ruled_out} -> [episode_change(:ruled_out, version, labels)]
            {nil, %Date{}, _} -> [episode_change(:resolved, version, labels)]
            {%Date{}, nil, _} -> [episode_change(:reopened, version, labels)]
            {nil, nil, :confirmed} -> confirmed(before, version, labels)
            _the_same -> []
          end
        end)
      end)
    else
      _no_resident -> []
    end
  end

  # When each allergy of a resident was recorded and was ruled out, from
  # its versions (ADR 0133). The resident and its allergies decide, as the
  # actor reads them: an allergy that was removed as a mistake says nothing.
  defp allergy_changes(resident_id, window, opts) do
    with {:ok, %{id: ^resident_id}} <- Rescord.Residents.resident(resident_id, opts),
         {:ok, allergies} <- allergies_of(resident_id, opts) do
      ids = Enum.map(allergies, & &1.id)

      Rescord.Journal.Allergy
      |> AshPaperTrail.Resource.Info.version_resource()
      |> Ash.Query.filter(resident_id == ^resident_id and id in ^ids)
      |> Rescord.History.versions([tenant: opts[:tenant]] ++ window)
      |> Enum.group_by(& &1.id)
      |> Enum.flat_map(fn {_id, versions} ->
        [first | _rest] = versions = Enum.sort_by(versions, & &1.valid_at.lower, DateTime)

        ruled_out =
          versions
          |> Enum.chunk_every(2, 1, :discard)
          |> Enum.filter(fn [before, version] ->
            before.certainty != :ruled_out and version.certainty == :ruled_out
          end)
          |> Enum.map(fn [_before, version] -> allergy_change(:ruled_out, version) end)

        [allergy_change(:recorded, first) | ruled_out]
      end)
    else
      _no_resident -> []
    end
  end

  defp allergy_change(kind, version) do
    %{
      subject: :allergy,
      kind: kind,
      at: version.valid_at.lower,
      record: version,
      user_id: Map.get(version, :user_id),
      correlation_id: Map.get(version, :correlation_id),
      substance: version.substance
    }
  end

  # A version from before the certainty of a condition (ADR 0131) has none:
  # it was confirmed.
  defp version_certainty(version), do: Map.get(version, :certainty) || :confirmed

  defp confirmed(before, version, labels) do
    if version_certainty(before) == :suspected,
      do: [episode_change(:confirmed, version, labels)],
      else: []
  end

  defp episode_change(kind, version, labels) do
    %{
      subject: :episode,
      kind: kind,
      at: version.valid_at.lower,
      record: version,
      user_id: Map.get(version, :user_id),
      correlation_id: Map.get(version, :correlation_id),
      condition: Map.get(labels, version.condition_id)
    }
  end

  @doc "One entry with its facts, or `nil` when the actor can read no such entry."
  def entry_with_facts(id, opts \\ []), do: entry(id, Keyword.put(opts, :load, @facts))

  @doc """
  The conditions of a resident (ADR 0083): its episodes, each with the name
  of its condition, its state and the number of its entries. The ongoing
  ones are first, the newest first day first, and then the resolved ones,
  the newest last day first.
  """
  def episodes_of(resident_id, opts \\ []) do
    Episode
    |> Ash.Query.filter(resident_id == ^resident_id)
    |> Ash.Query.load([:state, :entry_count, condition: [:label]])
    |> Ash.read(opts)
    |> case do
      {:ok, episodes} -> {:ok, Enum.sort_by(episodes, &episode_order/1)}
      {:error, error} -> {:error, error}
    end
  end

  defp episode_order(%{ended_on: nil} = episode),
    do: {0, -Date.to_gregorian_days(episode.started_on), episode.id}

  defp episode_order(episode), do: {1, -Date.to_gregorian_days(episode.ended_on), episode.id}

  @doc "One condition of a resident, as `episodes_of/2` gives it, or `nil`."
  def episode_with_facts(id, opts \\ []),
    do: episode(id, Keyword.put(opts, :load, [:state, :entry_count, condition: [:label]]))

  @doc """
  What the residents have now (ADR 0083): the ongoing conditions of the
  residents that are in care or away.

  Returns `%{conditions: number, residents: number, by_condition: rows,
  by_location: rows}`. A row of `by_condition` is
  `%{condition: value, count: residents}`, with the value of the list of the
  organisation. A row of `by_location` is `%{location: location, count:
  conditions}`, by where each resident lives now, and the location is `nil`
  for the residents with no place. Each list has the largest number first.
  """
  @spec conditions_now(keyword) :: {:ok, map} | {:error, term}
  def conditions_now(opts \\ []) do
    Episode
    |> Ash.Query.filter(is_nil(ended_on) and certainty != :ruled_out)
    |> Ash.Query.load(condition: [:label], resident: [:status])
    |> Ash.read(opts)
    |> case do
      {:ok, episodes} ->
        current = Enum.filter(episodes, &(&1.resident && &1.resident.status in [:in_care, :away]))
        resident_ids = current |> Enum.map(& &1.resident_id) |> Enum.uniq()

        {:ok,
         %{
           conditions: length(current),
           residents: length(resident_ids),
           by_condition: by_condition(current, & &1.resident_id),
           by_location: by_location(current, resident_ids, opts)
         }}

      {:error, error} ->
        {:error, error}
    end
  end

  # The episodes by condition, with the number of different values of
  # `count_by` in each, the largest number first.
  defp by_condition(episodes, count_by) do
    episodes
    |> Enum.group_by(& &1.condition_id)
    |> Enum.map(fn {_id, [first | _] = of_condition} ->
      %{
        condition: first.condition,
        count: of_condition |> Enum.map(count_by) |> Enum.uniq() |> length()
      }
    end)
    |> Enum.sort_by(&{-&1.count, String.downcase(to_string(&1.condition.label))})
  end

  defp by_location(episodes, resident_ids, opts) do
    homes =
      Map.new(resident_ids, fn resident_id ->
        case Rescord.Locations.home(resident_id, opts) do
          {:ok, [%{location: location} | _]} -> {resident_id, location}
          _no_place -> {resident_id, nil}
        end
      end)

    # Two reads of one location are two records: group by its id.
    episodes
    |> Enum.group_by(fn episode ->
      location = Map.get(homes, episode.resident_id)
      location && location.id
    end)
    |> Enum.map(fn {_id, [first | _] = there} ->
      %{location: Map.get(homes, first.resident_id), count: length(there)}
    end)
    |> Enum.sort_by(&{-&1.count, is_nil(&1.location), &1.location && &1.location.name})
  end

  @doc """
  The conditions that started in each of the last `months` months
  (ADR 0083), by the first day of each, this month included. `condition:
  id` counts one condition only, and `today:` is the date of today in the
  organisation.

  Returns `%{total: number, by_month: rows, by_condition: rows}`. A row of
  `by_month` is `%{month: first_day, count: conditions}`, the newest month
  first, with a row for a month with none. A row of `by_condition` is
  `%{condition: value, count: conditions}`, the largest number first.
  """
  @spec conditions_started(pos_integer, keyword) :: {:ok, map} | {:error, term}
  def conditions_started(months, opts \\ []) when is_integer(months) and months > 0 do
    {condition_id, opts} = Keyword.pop(opts, :condition)

    {today, opts} =
      Keyword.pop_lazy(opts, :today, fn -> Rescord.Accounts.today(opts[:tenant]) end)

    this_month = Date.beginning_of_month(today)
    first = Date.shift(this_month, month: -(months - 1))

    # A ruled-out condition was never a case (ADR 0131).
    query =
      Ash.Query.filter(
        Episode,
        started_on >= ^first and started_on <= ^today and certainty != :ruled_out
      )

    query =
      if condition_id,
        do: Ash.Query.filter(query, condition_id == ^condition_id),
        else: query

    query
    |> Ash.Query.load(condition: [:label])
    |> Ash.read(opts)
    |> case do
      {:ok, episodes} ->
        counts = Enum.frequencies_by(episodes, &Date.beginning_of_month(&1.started_on))

        {:ok,
         %{
           total: length(episodes),
           by_month:
             for back <- 0..(months - 1) do
               month = Date.shift(this_month, month: -back)
               %{month: month, count: Map.get(counts, month, 0)}
             end,
           by_condition: by_condition(episodes, & &1.id)
         }}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc """
  The new cases of each condition in each week that starts on one of
  `mondays`, the oldest first, and the cases of each that go on now
  (ADR 0119). A case is an episode (ADR 0083); it goes on while it has no
  end and its resident is in care or away, as `conditions_now/1` counts.

  Returns `%{conditions: rows, weeks: totals, new: number, ongoing: number}`.
  A row is `%{condition: value, weeks: [count], new: number, ongoing:
  number}`, with a count for each of `mondays`, for each condition with a
  new case in those weeks or a case that goes on; the most new cases first.
  `weeks` holds the new cases of all the conditions in each week.
  """
  @spec conditions_by_week([Date.t(), ...], keyword) :: {:ok, map} | {:error, term}
  def conditions_by_week([first | _] = mondays, opts \\ []) do
    {location_ids, opts} = Keyword.pop(opts, :location_ids)

    Episode
    |> Ash.Query.filter((started_on >= ^first or is_nil(ended_on)) and certainty != :ruled_out)
    |> Ash.Query.select([:id, :condition_id, :resident_id, :started_on, :ended_on])
    |> Ash.Query.load(condition: [:label], resident: [:status])
    |> Ash.read(opts)
    |> case do
      {:ok, episodes} -> {:ok, by_week(episodes_in(episodes, location_ids, opts), mondays)}
      {:error, error} -> {:error, error}
    end
  end

  # Only the cases of residents who lived in one of the locations on the day
  # that the case started: nil keeps them all.
  defp episodes_in(episodes, nil, _opts), do: episodes

  defp episodes_in(episodes, location_ids, opts) do
    wanted = MapSet.new(location_ids)

    Enum.filter(episodes, fn episode ->
      episode.resident_id
      |> Rescord.Locations.place_ids_on(episode.started_on, opts)
      |> Enum.any?(&MapSet.member?(wanted, &1))
    end)
  end

  defp by_week(episodes, mondays) do
    known = MapSet.new(mondays)

    rows =
      episodes
      |> Enum.group_by(& &1.condition_id)
      |> Enum.map(fn {_id, [first | _] = of_condition} ->
        counts =
          of_condition
          |> Enum.map(&Date.beginning_of_week(&1.started_on))
          |> Enum.filter(&MapSet.member?(known, &1))
          |> Enum.frequencies()

        weeks = Enum.map(mondays, &Map.get(counts, &1, 0))

        %{
          condition: first.condition,
          weeks: weeks,
          new: Enum.sum(weeks),
          ongoing: Enum.count(of_condition, &goes_on?/1)
        }
      end)
      |> Enum.reject(&(&1.new == 0 and &1.ongoing == 0))
      |> Enum.sort_by(&{-&1.new, -&1.ongoing, String.downcase(to_string(&1.condition.label))})

    totals =
      case rows do
        [] -> Enum.map(mondays, fn _ -> 0 end)
        rows -> rows |> Enum.map(& &1.weeks) |> Enum.zip_with(&Enum.sum/1)
      end

    %{
      conditions: rows,
      weeks: totals,
      new: Enum.sum(totals),
      ongoing: rows |> Enum.map(& &1.ongoing) |> Enum.sum()
    }
  end

  defp goes_on?(episode),
    do:
      is_nil(episode.ended_on) and not is_nil(episode.resident) and
        episode.resident.status in [:in_care, :away]

  @doc """
  The courses of medication that run on a day from `first` to `last`, both
  in, with the doses given in those days (ADR 0122). A course is a
  prescription: it starts on its first day, or on the day of its entry
  when it names none, and ends on its last day. A course with no last day
  goes on while its resident is in care or away.

  Returns a list of maps with `id` (of the prescription), `entry_id`,
  `resident_id`, `resident` (the name), `medication`, `dose`, `route`,
  `starts_on`, `ends_on`, `course` (ADR 0132) and `given`, the instants of
  the doses given in those days; in the order of the names of the
  residents and the medications. The reads are as the actor of `opts`, and `:resident` of
  `opts` reads only the courses of one resident (ADR 0128).
  """
  @spec courses(Date.t(), Date.t(), keyword) :: {:ok, [map]} | {:error, term}
  def courses(%Date{} = first, %Date{} = last, opts \\ []) do
    {resident_id, opts} = Keyword.pop(opts, :resident)
    {from, _} = Rescord.Accounts.day_range(opts[:tenant], first)
    {_, to} = Rescord.Accounts.day_range(opts[:tenant], last)

    with {:ok, prescriptions} <-
           Rescord.Journal.Prescription
           |> Ash.Query.filter(is_nil(ends_on) or ends_on >= ^first)
           |> of_resident(resident_id)
           |> Ash.Query.load(entry: [resident: [:name, :status]])
           |> Ash.read(opts),
         courses = running(prescriptions, last, opts[:tenant]),
         ids = Enum.map(courses, & &1.id),
         {:ok, doses} <-
           Rescord.Journal.Dose
           |> Ash.Query.filter(
             prescription_id in ^ids and entry.happened_at >= ^from and
               entry.happened_at < ^to
           )
           |> Ash.Query.load(:entry)
           |> Ash.read(opts) do
      given =
        doses
        |> Enum.filter(& &1.entry)
        |> Enum.group_by(& &1.prescription_id, & &1.entry.happened_at)

      {:ok,
       for course <- courses do
         Map.put(course, :given, given |> Map.get(course.id, []) |> Enum.sort(DateTime))
       end}
    end
  end

  defp of_resident(query, nil), do: query

  defp of_resident(query, resident_id),
    do: Ash.Query.filter(query, entry.resident_id == ^resident_id)

  defp running(prescriptions, last, tenant) do
    for prescription <- prescriptions,
        %{resident: %{} = resident} = entry <- [prescription.entry],
        starts_on =
          prescription.starts_on || Rescord.Accounts.local_date(tenant, entry.happened_at),
        Date.compare(starts_on, last) != :gt,
        prescription.ends_on || resident.status in [:in_care, :away] do
      %{
        id: prescription.id,
        entry_id: entry.id,
        resident_id: entry.resident_id,
        resident: resident.name && to_string(resident.name),
        medication: prescription.medication,
        dose: prescription.dose,
        route: prescription.route,
        starts_on: starts_on,
        ends_on: prescription.ends_on,
        course: prescription.course
      }
    end
    |> Enum.sort_by(&{String.downcase(&1.resident || ""), String.downcase(&1.medication), &1.id})
  end

  @doc """
  The ongoing episode of a condition that a resident has, or `nil`: the one
  that a new diagnosis of that condition joins.
  """
  def ongoing_episode(resident_id, condition_id, opts \\ []) do
    Episode
    |> Ash.Query.filter(
      resident_id == ^resident_id and condition_id == ^condition_id and is_nil(ended_on)
    )
    |> Ash.Query.sort(started_on: :desc, id: :asc)
    |> Ash.Query.limit(1)
    |> Ash.read(opts)
    |> case do
      {:ok, [episode]} -> {:ok, episode}
      {:ok, []} -> {:ok, nil}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  Whether a role can run an action of a condition of a resident at all:
  `:resolve`, `:reopen`, `:revise` or `:remove`. A page asks this to decide
  what to show. The policy decides when the action runs.
  """
  @spec role_can_episode?(atom | nil, atom) :: boolean
  def role_can_episode?(role, action) when action in [:resolve, :reopen, :revise, :remove],
    do: Rescord.Accounts.granted?(role, Episode, action)

  @doc """
  Whether a role can run an action of an allergy of a resident at all
  (ADR 0133): `:record`, `:revise` or `:remove`. A page asks this to decide
  what to show. The policy decides when the action runs.
  """
  @spec role_can_allergy?(atom | nil, atom) :: boolean
  def role_can_allergy?(role, action) when action in [:record, :revise, :remove],
    do: Rescord.Accounts.granted?(role, Rescord.Journal.Allergy, action)

  @doc "Whether a role can start the condition of a diagnosis that has none."
  @spec role_can_track?(atom | nil) :: boolean
  def role_can_track?(role), do: Rescord.Accounts.granted?(role, JournalEntry, :track)

  @doc """
  The newest measurement of each kind for a resident, each as the entry with
  its measurement: the weight of today, for example.
  """
  def latest_measurements(resident_id, opts \\ []) do
    with {:ok, entries} <- entries(resident_id, opts) do
      {:ok,
       entries
       |> Enum.filter(& &1.measurement)
       |> Enum.uniq_by(& &1.measurement.measure_kind_id)
       |> Enum.sort_by(&to_string(&1.measurement.measure_kind.label))}
    end
  end

  @doc """
  The measurements of a resident over time: a series for each measure kind
  that the resident has a measurement of, in the order of the names of the
  kinds (ADR 0080). A chart of the weight draws one of them.
  """
  @spec series(String.t(), keyword) :: {:ok, [Series.t()]} | {:error, term}
  def series(resident_id, opts \\ []) do
    with {:ok, of_each} <- series_of([resident_id], opts) do
      {:ok, Map.get(of_each, resident_id, [])}
    end
  end

  @doc """
  The series of several residents, as a map from the id of each resident to
  its series: the members of a group, for example. A resident with no
  measurement is not a key. This reads the measurements alone, and not the
  rest of the journal.
  """
  @spec series_of([String.t()], keyword) :: {:ok, %{String.t() => [Series.t()]}} | {:error, term}
  def series_of(resident_ids, opts \\ []) do
    JournalEntry
    |> Ash.Query.filter(resident_id in ^resident_ids and kind == :measurement)
    |> Ash.Query.load(
      measurement: [measure_kind: [:label, standard_unit: [:label]], unit: [:label]]
    )
    |> Ash.read(opts)
    |> case do
      {:ok, entries} ->
        {:ok,
         entries
         |> Enum.group_by(& &1.resident_id)
         |> Map.new(fn {resident_id, of_resident} ->
           {resident_id, Series.from_entries(of_resident)}
         end)}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc """
  A measurement as a page shows it: in the standard unit of its kind,
  beside what the person recorded (ADR 0094). The measurement has its unit
  and its kind with the standard unit, as `entries/2` and
  `latest_measurements/2` give it.
  """
  @spec standard(map) :: Rescord.Journal.Standard.t()
  def standard(measurement), do: Rescord.Journal.Standard.of(measurement)

  @doc """
  A measurement as a quantity, `1095 g`, or `:error` when it has no unit or
  a unit that Rescord does not know (ADR 0071). The measurement has its
  unit with the label, as `entries/2` and `latest_measurements/2` give it.
  """
  @spec quantity(term) :: {:ok, Rescord.Units.Quantity.t()} | :error
  def quantity(%{value: %Decimal{} = value, unit: unit}) do
    with {:ok, unit} <- Rescord.Lists.known_unit(unit),
         {:ok, quantity} <- Rescord.Units.Quantity.new(value, unit) do
      {:ok, quantity}
    else
      _unknown -> :error
    end
  end

  def quantity(_measurement), do: :error

  @doc """
  The prescriptions of a resident that a dose can name: each as the entry
  with its prescription, the newest first.
  """
  def prescriptions(resident_id, opts \\ []) do
    JournalEntry
    |> Ash.Query.filter(resident_id == ^resident_id and exists(prescription, true))
    |> Ash.Query.sort(happened_at: :desc)
    |> Ash.Query.load(@facts)
    |> Ash.read(opts)
  end

  @doc """
  The medication of one resident on `today`, a date of the organisation
  (issue 43): each prescription of the resident that runs that day by
  `running?/4`, the newest first, with the times of the doses given that
  day, the earliest first, and the newest dose given at all, with its
  author. Two reads, as the actor.

  Returns `%{entry: entry, prescription: prescription, given_today:
  [instant], newest: %{at: instant, author_id: id} | nil}` for each.
  """
  @spec medication(Ecto.UUID.t(), Date.t(), keyword) :: {:ok, [map]} | {:error, term}
  def medication(resident_id, %Date{} = today, opts \\ []) do
    with {:ok, entries} <- prescriptions(resident_id, opts) do
      entries
      |> Enum.filter(&(&1.prescription && running?(&1.prescription, &1, today, opts[:tenant])))
      |> with_doses(today, opts)
    end
  end

  @doc """
  One prescription as `medication/3` gives it, whether it runs today or
  not, or `nil` (issue 43): the facts on the page of a task that gives a
  dose. Read as the actor.
  """
  @spec course_of(Ecto.UUID.t(), Date.t(), keyword) :: {:ok, map | nil} | {:error, term}
  def course_of(prescription_id, %Date{} = today, opts \\ []) do
    with {:ok, entry} when not is_nil(entry) <- entry_of_prescription(prescription_id, opts),
         {:ok, entry} <- Ash.load(entry, [prescription: []], opts),
         {:ok, [course]} <- with_doses([entry], today, opts) do
      {:ok, course}
    else
      {:ok, nil} -> {:ok, nil}
      {:error, error} -> {:error, error}
    end
  end

  # The doses of each prescription of `running`, with those of `today`.
  defp with_doses(running, today, opts) do
    {from, to} = Rescord.Accounts.day_range(opts[:tenant], today)
    ids = Enum.map(running, & &1.prescription.id)

    with {:ok, doses} <-
           Rescord.Journal.Dose
           |> Ash.Query.filter(prescription_id in ^ids)
           |> Ash.Query.load(:entry)
           |> Ash.read(opts) do
      by_prescription =
        doses
        |> Enum.filter(& &1.entry)
        |> Enum.group_by(& &1.prescription_id, & &1.entry)

      {:ok,
       for entry <- running do
         given = Map.get(by_prescription, entry.prescription.id, [])
         newest = Enum.max_by(given, & &1.happened_at, DateTime, fn -> nil end)

         %{
           entry: entry,
           prescription: entry.prescription,
           given_today:
             given
             |> Enum.map(& &1.happened_at)
             |> Enum.filter(&(DateTime.compare(&1, from) != :lt and DateTime.before?(&1, to)))
             |> Enum.sort(DateTime),
           newest: newest && %{at: newest.happened_at, author_id: newest.author_id}
         }
       end}
    end
  end

  @doc """
  Whether a prescription runs on a day: from its first day, or the day it
  was written when it names none, to its last day, or with no end. The
  entry is that of the prescription, for the day it was written.
  """
  @spec running?(map, map, Date.t(), term) :: boolean
  def running?(prescription, entry, day, tenant) do
    first = prescription.starts_on || Rescord.Accounts.local_date(tenant, entry.happened_at)

    Date.compare(first, day) != :gt and
      (is_nil(prescription.ends_on) or Date.compare(prescription.ends_on, day) != :lt)
  end

  @typedoc """
  A row of `care_overview/1`: a resident in care, the entries of its
  prescriptions that run today, the newest first, and the instant of its
  newest measurement of the kinds that were asked, or `nil` for none.
  """
  @type care_row :: %{
          resident: Ash.Resource.record(),
          prescriptions: [Ash.Resource.record()],
          last_measured_at: DateTime.t() | nil
        }

  @doc """
  Each resident in care (in care or away for a time), in the order of the
  names, with what a carer asks about all of them at once: the
  prescriptions that run today, and when it was last measured with one of
  the measure kinds of `measure_kind_ids:`, a weight for example.

  It reads the residents, the prescriptions that can run today and the
  measurements of those kinds: three reads for all the residents, and no
  read for each one. Each read is as the actor of `opts`. `today:` is the
  day of the organisation by default.
  """
  @spec care_overview(keyword) :: {:ok, [care_row]} | {:error, term}
  def care_overview(opts \\ []) do
    {kind_ids, opts} = Keyword.pop(opts, :measure_kind_ids, [])

    {today, opts} =
      Keyword.pop_lazy(opts, :today, fn -> Rescord.Accounts.today(opts[:tenant]) end)

    with {:ok, residents} <-
           Rescord.Residents.residents(Keyword.put(opts, :load, Rescord.Residents.summary())),
         residents = Enum.filter(residents, &(&1.status in [:in_care, :away])),
         ids = Enum.map(residents, & &1.id),
         {:ok, prescribed} <- running_prescriptions(ids, today, opts),
         {:ok, measured} <- last_measured(ids, kind_ids, opts) do
      by_resident = Enum.group_by(prescribed, & &1.resident_id)

      {:ok,
       residents
       |> Enum.sort_by(&{String.downcase(to_string(&1.name || "")), &1.id})
       |> Enum.map(fn resident ->
         %{
           resident: resident,
           prescriptions: Map.get(by_resident, resident.id, []),
           last_measured_at: Map.get(measured, resident.id)
         }
       end)}
    end
  end

  # A prescription whose dates can include today: the rule of `running?/4`
  # decides for one with no first day.
  defp running_prescriptions([], _today, _opts), do: {:ok, []}

  defp running_prescriptions(ids, today, opts) do
    JournalEntry
    |> Ash.Query.filter(
      resident_id in ^ids and
        exists(
          prescription,
          (is_nil(starts_on) or starts_on <= ^today) and
            (is_nil(ends_on) or ends_on >= ^today)
        )
    )
    |> Ash.Query.sort(happened_at: :desc)
    |> Ash.Query.load(prescription: [])
    |> Ash.read(opts)
    |> case do
      {:ok, entries} ->
        {:ok, Enum.filter(entries, &running?(&1.prescription, &1, today, opts[:tenant]))}

      {:error, error} ->
        {:error, error}
    end
  end

  defp last_measured(_ids, [], _opts), do: {:ok, %{}}
  defp last_measured([], _kind_ids, _opts), do: {:ok, %{}}

  defp last_measured(ids, kind_ids, opts) do
    JournalEntry
    |> Ash.Query.filter(
      resident_id in ^ids and kind == :measurement and
        exists(measurement, measure_kind_id in ^kind_ids)
    )
    |> Ash.Query.select([:id, :resident_id, :happened_at])
    |> Ash.read(opts)
    |> case do
      {:ok, entries} ->
        {:ok,
         entries
         |> Enum.group_by(& &1.resident_id, & &1.happened_at)
         |> Map.new(fn {id, instants} -> {id, Enum.max(instants, DateTime)} end)}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc """
  The journal entry of a prescription, or `nil`. A task that gives a dose
  finds the resident of its prescription with it.
  """
  def entry_of_prescription(prescription_id, opts \\ []) do
    case Ash.get(Rescord.Journal.Prescription, prescription_id, [not_found_error?: false] ++ opts) do
      {:ok, nil} -> {:ok, nil}
      {:ok, prescription} -> entry(prescription.entry_id, opts)
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  A vaccination with its entry, or `nil` (ADR 0134). A task that gives a
  booster finds the resident and the vaccine with it.
  """
  def vaccination_with_entry(vaccination_id, opts \\ []) do
    Ash.get(
      Rescord.Journal.Vaccination,
      vaccination_id,
      [not_found_error?: false, load: [:entry]] ++ opts
    )
  end

  @doc """
  The last day of a prescription, for the code of Rescord with no person:
  `{:ok, date}`, `{:ok, nil}` for a prescription with no end, or `:none`
  when no prescription has the id now. A routine of the prescription ends
  with it (issue 38, F4).
  """
  @spec prescription_ends_on(Ecto.UUID.t(), term) :: {:ok, Date.t() | nil} | :none
  def prescription_ends_on(prescription_id, tenant) do
    case Ash.get(Rescord.Journal.Prescription, prescription_id,
           tenant: tenant,
           authorize?: false,
           not_found_error?: false
         ) do
      {:ok, %{ends_on: ends_on}} -> {:ok, ends_on}
      {:ok, nil} -> :none
    end
  end

  @doc """
  Writes a journal entry with its files, in one transaction: a refused file
  writes no entry (ADR 0041). `files` is a list of `{name, bytes}`.
  """
  @spec write_entry_with_files(map, [{String.t(), binary}], keyword) ::
          {:ok, Ash.Resource.record()} | {:error, term}
  def write_entry_with_files(facts, files, opts \\ []) do
    # One correlation id for the entry and each of its files (ADR 0101).
    opts = Rescord.Correlation.start(opts)

    Ash.transact(
      [JournalEntry, Rescord.Journal.Attachment],
      fn ->
        with {:ok, entry} <- write_entry(facts, opts),
             :ok <- attach_each(entry, files, opts) do
          {:ok, entry}
        end
      end,
      tenant: opts[:tenant]
    )
    |> case do
      {:ok, {:ok, entry}} -> {:ok, entry}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  Records one kind of measurement for several residents at once, in one
  transaction: the weights of a litter (issue 39). `shared` has the
  `measure_kind_id`, the `unit_id` and the `happened_at` of each row, and
  each row has a `resident_id`, a `value` and a `note`.

  Each row is a journal entry that `write_entry/2` writes, so the policies,
  the paper trail and the checks are those of one measurement. All the
  entries have one correlation id (ADR 0101). A refused row writes nothing,
  and the error says which resident it was: `{:error, {resident_id, error}}`.
  """
  @spec record_measurements(map, [map], keyword) ::
          {:ok, [Ash.Resource.record()]} | {:error, {String.t(), term} | term}
  def record_measurements(shared, rows, opts \\ []) when is_map(shared) and is_list(rows) do
    opts = Rescord.Correlation.start(opts)
    shared = Map.take(shared, [:measure_kind_id, :unit_id, :happened_at])

    Ash.transact(
      [JournalEntry, Rescord.Journal.Measurement],
      fn ->
        Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, entries} ->
          facts =
            shared
            |> Map.merge(Map.take(row, [:resident_id, :value, :note]))
            |> Map.put(:kind, :measurement)

          # The row says which resident a refusal is about, and the
          # transaction rolls back after it.
          case write_entry(facts, Keyword.put(opts, :rollback_on_error?, false)) do
            {:ok, entry} ->
              {:cont, {:ok, [entry | entries]}}

            # Ash.transact gives back an Ash error, so the error names its
            # resident in its path.
            {:error, error} ->
              {:halt,
               {:error,
                Ash.Error.set_path(Ash.Error.to_ash_error(error), [:rows, row.resident_id])}}
          end
        end)
      end,
      tenant: opts[:tenant]
    )
    |> case do
      {:ok, {:ok, entries}} -> {:ok, Enum.reverse(entries)}
      {:error, error} -> {:error, {resident_of(error), error}}
    end
  end

  defp resident_of(%{errors: errors}) when is_list(errors),
    do: Enum.find_value(errors, &resident_of/1)

  defp resident_of(%{path: [:rows, resident_id | _]}), do: resident_id
  defp resident_of(_error), do: nil

  defp attach_each(entry, files, opts) do
    Enum.reduce_while(files, :ok, fn {name, bytes}, :ok ->
      case attach_file(%{entry_id: entry.id, name: name, content: bytes}, opts) do
        {:ok, _attachment} -> {:cont, :ok}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end

  @doc """
  The attachments of journal entries, the oldest first, as a map from the id of
  each entry to its attachments. An entry with none is not a key.
  """
  @spec attachments_of([String.t()], keyword) :: {:ok, %{String.t() => [map]}} | {:error, term}
  def attachments_of(entry_ids, opts \\ []) do
    Rescord.Journal.Attachment
    |> Ash.Query.filter(entry_id in ^entry_ids)
    |> Ash.Query.sort(inserted_at: :asc, id: :asc)
    |> Ash.read(opts)
    |> case do
      {:ok, attachments} -> {:ok, Enum.group_by(attachments, & &1.entry_id)}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  An attachment and the bytes of its file, when the actor can read the
  attachment and the store has the file. A page that sends the file uses
  this.
  """
  @spec attachment_file(String.t(), keyword) ::
          {:ok, map, binary} | {:error, :not_found | term}
  def attachment_file(id, opts \\ []), do: file_of(id, :key, opts)

  @doc """
  An attachment and the bytes of the thumbnail of its photo, as
  `attachment_file/2` gives the file (ADR 0055). A PDF, and a photo that
  was attached before Rescord made thumbnails, have none.
  """
  @spec attachment_thumbnail(String.t(), keyword) ::
          {:ok, map, binary} | {:error, :not_found | term}
  def attachment_thumbnail(id, opts \\ []), do: file_of(id, :thumbnail_key, opts)

  @doc """
  An attachment and the bytes of the display file of its photo, which a
  page opens in place of the photo (issue 34). A PDF, a GIF, and a photo
  whose display file is not made yet have none.
  """
  @spec attachment_display(String.t(), keyword) ::
          {:ok, map, binary} | {:error, :not_found | term}
  def attachment_display(id, opts \\ []), do: file_of(id, :display_key, opts)

  defp file_of(id, field, opts) do
    with {:ok, %{} = attachment} <- attachment(id, opts),
         key when is_binary(key) <- Map.fetch!(attachment, field),
         {:ok, bytes} <- Rescord.Storage.get_named(key) do
      {:ok, attachment, bytes}
    else
      {:error, error} -> {:error, error}
      _nothing -> {:error, :not_found}
    end
  end

  @doc """
  Each key of the store that an attachment of the organisation names: the
  file and the thumbnail of each attachment, the removed ones too
  (`Rescord.Storage.Named`, ADR 0091). It reads the table with no actor,
  for `bin/check-files`, and no page calls it.
  """
  @spec file_keys(String.t()) :: [Rescord.Storage.Named.entry()]
  def file_keys(organisation_id),
    do:
      Rescord.Storage.Named.keys(
        Rescord.Journal.Attachment,
        "journal attachment",
        organisation_id
      )

  @doc """
  Whether a role can take a file off an entry: each file with the power
  `:correct_journal`, and the files that the person attached with the power
  `:journal`. A page asks this to decide what to show.
  """
  @spec can_remove_attachment?(term, map, map) :: boolean
  def can_remove_attachment?(:root, _user, _attachment), do: true

  def can_remove_attachment?(role, %{id: user_id}, %{author_id: author_id}) do
    case Rescord.Accounts.Grants.scope(role, Rescord.Journal.Attachment, :remove) do
      {:ok, :all} -> true
      {:ok, :own} -> user_id == author_id
      :none -> false
    end
  end

  @doc "The type of a file from its first bytes, or `nil` for a type that Rescord does not take."
  defdelegate file_type(bytes), to: Rescord.Journal.Changes.StoreAttachment, as: :type_of

  @doc "The largest file of an attachment, in bytes."
  defdelegate max_attachment_size(), to: Rescord.Journal.Changes.StoreAttachment, as: :max_size

  @doc "Whether a kind of entry is a part of the medical history."
  defdelegate medical?(kind), to: EntryKind

  @doc "The arguments that a kind of entry needs, or `nil` for a kind that needs words."
  defdelegate needs(kind), to: Rescord.Journal.Validations.KindHasItsFacts

  @doc "Whether a role can write a journal entry at all."
  @spec role_can_write?(atom | nil) :: boolean
  def role_can_write?(role), do: Rescord.Accounts.granted?(role, JournalEntry, :write)

  @doc """
  Whether a user with a role can correct an entry: its author, an
  administrator, and a root user. A page asks this to decide what to show.
  The policy decides when the action runs.
  """
  @spec can_correct?(term, map, map) :: boolean
  def can_correct?(:root, _user, _entry), do: true

  def can_correct?(role, %{id: user_id}, %{author_id: author_id}) do
    case Rescord.Accounts.Grants.scope(role, JournalEntry, :correct) do
      {:ok, :all} -> true
      {:ok, :own} -> user_id == author_id
      :none -> false
    end
  end

  @doc """
  The health of one resident in four lists, for a record on paper and the
  cage card (issue 44, part 5), read as the actor of `opts` on `:today` of
  `opts`, which is today in the organisation unless given:

    * `conditions` - the ongoing ones, each with its label, whether it is
      suspected and whether it is chronic (ADR 0131);
    * `medication` - the prescriptions that run today by the rule of
      ADR 0122, each with its medication, its dose, its last day and its
      course (ADR 0132);
    * `allergies` - the ones that are not ruled out, severe first
      (ADR 0133);
    * `vaccinations` - the newest vaccination of each vaccine, with its day
      and the day the next is due (ADR 0134). Two vaccines that differ
      only in case or in the spaces at their ends are one.

  An empty list is "none known": Rescord has no record of one.
  """
  @spec health_summary(Ecto.UUID.t(), keyword) :: {:ok, map} | {:error, term}
  def health_summary(resident_id, opts) do
    {today, opts} =
      Keyword.pop_lazy(opts, :today, fn -> Rescord.Accounts.today(opts[:tenant]) end)

    with {:ok, episodes} <- episodes_of(resident_id, opts),
         {:ok, courses} <- courses(today, today, [resident: resident_id] ++ opts),
         {:ok, allergies} <- allergies_of(resident_id, opts),
         {:ok, entries} <-
           JournalEntry
           |> Ash.Query.filter(resident_id == ^resident_id and exists(vaccination, true))
           |> Ash.Query.sort(happened_at: :desc, id: :asc)
           |> Ash.Query.load(:vaccination)
           |> Ash.read(opts) do
      {:ok,
       %{
         on: today,
         conditions:
           for episode <- episodes, is_nil(episode.ended_on), episode.certainty != :ruled_out do
             %{
               label: to_string(episode.condition.label),
               suspected: episode.certainty == :suspected,
               chronic: episode.chronic
             }
           end,
         medication: Enum.map(courses, &Map.take(&1, [:medication, :dose, :ends_on, :course])),
         allergies: Enum.reject(allergies, &(&1.certainty == :ruled_out)),
         vaccinations:
           entries
           |> Enum.uniq_by(&same_vaccine(&1.vaccination.vaccine))
           |> Enum.map(fn entry ->
             %{
               vaccine: String.trim(entry.vaccination.vaccine),
               on: Rescord.Accounts.local_date(opts[:tenant], entry.happened_at),
               next_due_on: entry.vaccination.next_due_on
             }
           end)
           |> Enum.sort_by(&String.downcase(&1.vaccine))
       }}
    end
  end

  @doc """
  The vaccines of the vaccinations of a resident, each once, by name: the
  choices of the form of a booster (ADR 0134). Two that differ only in
  case or in the spaces at their ends are one.
  """
  @spec vaccines_of(Ecto.UUID.t(), keyword) :: {:ok, [String.t()]} | {:error, term}
  def vaccines_of(resident_id, opts \\ []) do
    Rescord.Journal.Vaccination
    |> Ash.Query.filter(entry.resident_id == ^resident_id)
    |> Ash.Query.sort(id: :asc)
    |> Ash.read(opts)
    |> case do
      {:ok, vaccinations} ->
        {:ok,
         vaccinations
         |> Enum.map(&String.trim(&1.vaccine))
         |> Enum.sort_by(&{String.downcase(&1), &1})
         |> Enum.uniq_by(&String.downcase/1)}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc """
  The vaccinations whose next one is due on `:today` of `opts` or before
  it, and that no later vaccination answers (ADR 0134), for the residents
  in care or away. A later vaccination of the same resident answers one
  when its vaccine is the same text, ignoring case and the spaces at its
  ends.

  Returns `%{entry: entry, vaccination: vaccination, resident: resident,
  due_on: date}` for each, the earliest due first. The entry has its
  resident with its name. The reads are as the actor of `opts`.
  """
  @spec boosters_due(keyword) :: {:ok, [map]} | {:error, term}
  def boosters_due(opts) do
    {today, opts} =
      Keyword.pop_lazy(opts, :today, fn -> Rescord.Accounts.today(opts[:tenant]) end)

    with {:ok, due} <-
           JournalEntry
           |> Ash.Query.filter(exists(vaccination, next_due_on <= ^today))
           |> Ash.Query.load([:vaccination, resident: [:name, :status]])
           |> Ash.read(opts),
         due = Enum.filter(due, &(&1.resident && &1.resident.status in [:in_care, :away])),
         resident_ids = due |> Enum.map(& &1.resident_id) |> Enum.uniq(),
         {:ok, all} <-
           JournalEntry
           |> Ash.Query.filter(resident_id in ^resident_ids and exists(vaccination, true))
           |> Ash.Query.load(:vaccination)
           |> Ash.read(opts) do
      by_resident = Enum.group_by(all, & &1.resident_id)

      {:ok,
       for entry <- due,
           not answered?(entry, Map.get(by_resident, entry.resident_id, [])) do
         %{
           entry: entry,
           vaccination: entry.vaccination,
           resident: entry.resident,
           due_on: entry.vaccination.next_due_on
         }
       end
       |> Enum.sort_by(&{Date.to_gregorian_days(&1.due_on), &1.entry.id})}
    end
  end

  defp answered?(entry, others) do
    vaccine = same_vaccine(entry.vaccination.vaccine)

    Enum.any?(others, fn other ->
      other.id != entry.id and DateTime.after?(other.happened_at, entry.happened_at) and
        same_vaccine(other.vaccination.vaccine) == vaccine
    end)
  end

  defp same_vaccine(text), do: text |> String.trim() |> String.downcase()

  @doc """
  The allergies and the reactions of a resident (ADR 0133): the ones that
  are not ruled out first, severe first, then by substance; the ruled-out
  ones after, as history.
  """
  @spec allergies_of(Ecto.UUID.t(), keyword) :: {:ok, [map]} | {:error, term}
  def allergies_of(resident_id, opts \\ []) do
    Rescord.Journal.Allergy
    |> Ash.Query.filter(resident_id == ^resident_id)
    |> Ash.read(opts)
    |> case do
      {:ok, allergies} -> {:ok, Enum.sort_by(allergies, &allergy_order/1)}
      {:error, error} -> {:error, error}
    end
  end

  defp allergy_order(allergy),
    do:
      {allergy.certainty == :ruled_out, not allergy.severe, String.downcase(allergy.substance),
       allergy.id}

  @doc """
  The allergies of `allergies` that a medication may be about (ADR 0133):
  each one, not ruled out, with a word of its substance in `text`, the
  name or the words of a medication. The match ignores case and takes whole
  words of at least four letters, so "Chicken" is no match for "chickenpox"
  and "Penicillin" is one for "penicillin G".

  It compares words alone. A page that shows a warning says so, and that no
  warning does not mean the medication is safe. A page shows every allergy
  as well.

      iex> allergy = %{substance: "Amoxicillin", certainty: :confirmed}
      iex> Rescord.Journal.allergy_warnings([allergy], "Amoxicillin 50 mg")
      [%{substance: "Amoxicillin", certainty: :confirmed}]
      iex> Rescord.Journal.allergy_warnings([allergy], "Amoxicillinum")
      []
  """
  @spec allergy_warnings([map], String.t() | nil) :: [map]
  def allergy_warnings(allergies, text) when is_binary(text) do
    words = MapSet.new(allergy_words(text))

    Enum.filter(allergies, fn allergy ->
      allergy.certainty != :ruled_out and
        Enum.any?(allergy_words(allergy.substance), &MapSet.member?(words, &1))
    end)
  end

  def allergy_warnings(_allergies, _no_text), do: []

  # The words of a text, in small letters, of four letters or more.
  defp allergy_words(text) do
    ~r/[\p{L}\p{N}]+/u
    |> Regex.scan(String.downcase(text))
    |> List.flatten()
    |> Enum.filter(&(String.length(&1) >= 4))
  end

  @doc """
  The allergies that bear on each prescription and each vaccination of a
  resident with an allergy (ADR 0133, ADR 0134), for a page of tasks: a
  map from the id of a prescription or of a vaccination to
  `%{resident: name, allergies: list, warnings: list}`. `allergies` holds
  the ones of its resident that are not ruled out, severe first, and
  `warnings` the ones that the medication or the vaccine may be about
  (`allergy_warnings/2`). A prescription or a vaccination of a resident
  with no allergy is not in the map. The reads are as the actor of `opts`.
  """
  @spec medication_allergies(keyword) :: {:ok, %{Ecto.UUID.t() => map}} | {:error, term}
  def medication_allergies(opts \\ []) do
    with {:ok, allergies} <-
           Rescord.Journal.Allergy
           |> Ash.Query.filter(certainty != :ruled_out)
           |> Ash.Query.load(resident: [:name])
           |> Ash.read(opts),
         by_resident = Enum.group_by(allergies, & &1.resident_id),
         resident_ids = Map.keys(by_resident),
         {:ok, prescriptions} <-
           Rescord.Journal.Prescription
           |> Ash.Query.filter(entry.resident_id in ^resident_ids)
           |> Ash.Query.load(:entry)
           |> Ash.read(opts),
         {:ok, vaccinations} <-
           Rescord.Journal.Vaccination
           |> Ash.Query.filter(entry.resident_id in ^resident_ids)
           |> Ash.Query.load(:entry)
           |> Ash.read(opts) do
      {:ok,
       for %{entry: %{resident_id: resident_id}} = detail <- prescriptions ++ vaccinations,
           [first | _] = list <- [
             by_resident |> Map.get(resident_id, []) |> Enum.sort_by(&allergy_order/1)
           ],
           into: %{} do
         {detail.id,
          %{
            resident: first.resident && first.resident.name && to_string(first.resident.name),
            allergies: list,
            warnings:
              allergy_warnings(list, Map.get(detail, :medication) || Map.get(detail, :vaccine))
          }}
       end}
    end
  end

  @doc """
  The prescriptions with `ids`, each with its entry and the name of its
  resident, as the actor of `opts` reads them: the rows of the care check
  of the courses with no last day (ADR 0132).
  """
  @spec prescriptions_with_ids([Ecto.UUID.t()], keyword) :: [map]
  def prescriptions_with_ids(ids, opts) do
    Rescord.Journal.Prescription
    |> Ash.Query.filter(id in ^ids)
    |> Ash.Query.load(entry: [resident: [:name]])
    |> Ash.Query.sort(id: :asc)
    |> Ash.read!(opts)
    |> Enum.filter(&(&1.entry && &1.entry.resident))
  end

  @doc """
  Whether a role can correct each entry, and not only the ones of its own
  author: the power `:correct_journal`. The care check of the courses with
  no last day (ADR 0132) shows its rows to such a role.
  """
  @spec role_can_correct_each?(term) :: boolean
  def role_can_correct_each?(:root), do: true

  def role_can_correct_each?(role),
    do: Rescord.Accounts.Grants.scope(role, JournalEntry, :correct) == {:ok, :all}
end
