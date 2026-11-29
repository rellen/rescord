defmodule Rescord.Journal.Changes.LinkEpisode do
  @moduledoc """
  Says which condition of the resident a journal entry is about: the
  episode of the entry (ADR 0083). The change runs before the write of the
  entry, in the same transaction and as of the same instant.

  For a new entry (`write`):

    * an entry that names an episode keeps it. The episode is one of the
      same resident, and for a diagnosis it has the condition of the
      diagnosis;
    * an addendum with no episode gets the one of the entry that it adds to;
    * a diagnosis with no episode joins the ongoing episode of its
      condition, or starts one when the resident has none. The first day of
      a new episode is the argument `onset_on`, or the day of the entry in
      the time zone of the organisation;
    * a dose with no episode gets the one of its prescription.

  For a correction (`correct`):

    * a change of `episode_id` is held to the same rules;
    * a new condition for a diagnosis that has an episode: when the
      diagnosis is the only one of its episode, the episode gets the new
      condition, and in each other case the diagnosis moves to the episode
      of the new condition, as a new diagnosis does.

  How sure a diagnosis is (`certainty`, ADR 0131):

    * a suspected or confirmed diagnosis joins or starts an episode as
      above, and the episode gets its certainty when it is the newest
      diagnosis of that episode;
    * a ruled-out diagnosis joins the ongoing episode of its condition and
      ends it on the day of the entry. With no ongoing episode it starts
      none, and is about no condition;
    * a correction of the certainty of the newest diagnosis gives the
      episode the new one. A ruled-out episode that its diagnosis no
      longer rules out is open again.

  With the option `track: true` (`track`) the change gives an episode to a
  diagnosis that has none: one from before Rescord had episodes.

  The policy of the entry decided that the actor can run the action. The
  episode is a part of that action, so the change reads and writes it with
  no second decision, and names the actor for the paper trail.
  """

  use Ash.Resource.Change

  require Ash.Query

  alias Rescord.Journal.{Diagnosis, Episode, JournalEntry, Prescription}

  # The change reads and writes through Ash only, as of the instant of the
  # action, and it does not read the clock.
  @impl true
  def temporal_safe?(_opts), do: true

  @impl true
  def change(changeset, opts, context) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      options = options(changeset, context)

      cond do
        opts[:track] -> track(changeset, options)
        changeset.action_type == :create -> written(changeset, options)
        true -> corrected(changeset, options)
      end
    end)
  end

  # --- a new entry

  defp written(changeset, options) do
    kind = Ash.Changeset.get_attribute(changeset, :kind)
    follows_id = Ash.Changeset.get_attribute(changeset, :follows_id)
    condition_id = argument(changeset, :condition_id)

    cond do
      Ash.Changeset.get_attribute(changeset, :episode_id) ->
        diagnosis? = kind == :diagnosis and is_nil(follows_id)

        changeset
        |> named(if(diagnosis?, do: condition_id), options)
        |> then(&if(diagnosis?, do: certify(&1, options), else: &1))

      follows_id ->
        put(changeset, episode_of_entry(follows_id, options))

      kind == :diagnosis and condition_id ->
        if certainty(changeset, options) == :ruled_out,
          do: rule_out(changeset, condition_id, options),
          else: changeset |> join_or_start(condition_id, options) |> certify(options)

      kind == :dose ->
        put(changeset, episode_of_prescription(argument(changeset, :prescription_id), options))

      true ->
        changeset
    end
  end

  # --- a correction

  defp corrected(changeset, options) do
    changeset
    |> moved(options)
    |> recertified(options)
  end

  defp moved(changeset, options) do
    entry = changeset.data
    diagnosis? = entry.kind == :diagnosis and is_nil(entry.follows_id)
    old = if diagnosis?, do: condition_of(entry, options)
    new = if diagnosis?, do: argument(changeset, :condition_id)

    cond do
      Ash.Changeset.changing_attribute?(changeset, :episode_id) ->
        case Ash.Changeset.get_attribute(changeset, :episode_id) do
          nil -> changeset
          _id -> named(changeset, if(diagnosis?, do: new || old), options)
        end

      is_nil(new) or new == old or is_nil(entry.episode_id) ->
        changeset

      only_diagnosis?(entry, options) ->
        rename(changeset, entry.episode_id, new, options)

      true ->
        join_or_start(changeset, new, options)
    end
  end

  # A correction of the certainty of a diagnosis. A diagnosis that ruled
  # out a condition that the resident did not have is about no condition:
  # a correction to suspected or confirmed joins or starts one.
  defp recertified(%{valid?: false} = changeset, _options), do: changeset

  defp recertified(changeset, options) do
    entry = changeset.data
    new = argument(changeset, :certainty)

    with true <- entry.kind == :diagnosis and is_nil(entry.follows_id),
         true <- not is_nil(new),
         old when old != new <- certainty_of(entry, options) do
      episode_id = Ash.Changeset.get_attribute(changeset, :episode_id)

      cond do
        episode_id ->
          certify(changeset, options)

        new != :ruled_out and old == :ruled_out ->
          case argument(changeset, :condition_id) || condition_of(entry, options) do
            nil -> changeset
            condition_id -> changeset |> join_or_start(condition_id, options) |> certify(options)
          end

        true ->
          changeset
      end
    else
      _same -> changeset
    end
  end

  # --- a diagnosis from before Rescord had episodes

  defp track(changeset, options) do
    entry = changeset.data

    cond do
      entry.kind != :diagnosis or entry.follows_id ->
        Ash.Changeset.add_error(changeset, field: :kind, message: "is not a diagnosis")

      entry.episode_id ->
        Ash.Changeset.add_error(changeset, field: :episode_id, message: "is tracked already")

      true ->
        case condition_of(entry, options) do
          nil -> Ash.Changeset.add_error(changeset, field: :kind, message: "names no condition")
          condition_id -> join_or_start(changeset, condition_id, options)
        end
    end
  end

  # --- the rules

  # The entry names an episode: one of its resident, and of the condition
  # `condition_id` when the entry is a diagnosis.
  defp named(changeset, condition_id, options) do
    id = Ash.Changeset.get_attribute(changeset, :episode_id)
    resident_id = Ash.Changeset.get_attribute(changeset, :resident_id)

    case Ash.get(Episode, id, [not_found_error?: false] ++ options) do
      {:ok, %Episode{resident_id: ^resident_id} = episode} ->
        if is_nil(condition_id) or episode.condition_id == condition_id do
          changeset
        else
          Ash.Changeset.add_error(changeset,
            field: :episode_id,
            message: "is another condition than the one of the diagnosis"
          )
        end

      {:ok, _other} ->
        Ash.Changeset.add_error(changeset,
          field: :episode_id,
          message: "is not a condition of this resident"
        )

      {:error, error} ->
        Ash.Changeset.add_error(changeset, error)
    end
  end

  # The ongoing episode of the condition, the newest first day first, or a
  # new one.
  defp join_or_start(changeset, condition_id, options) do
    resident_id = Ash.Changeset.get_attribute(changeset, :resident_id)

    ongoing =
      Episode
      |> Ash.Query.filter(
        resident_id == ^resident_id and condition_id == ^condition_id and is_nil(ended_on)
      )
      |> Ash.Query.sort(started_on: :desc, id: :asc)
      |> Ash.Query.limit(1)
      |> Ash.read(options)

    case ongoing do
      {:ok, [episode]} ->
        put(changeset, episode.id)

      {:ok, []} ->
        Episode
        |> Ash.Changeset.for_create(
          :start,
          %{
            resident_id: resident_id,
            condition_id: condition_id,
            started_on: argument(changeset, :onset_on) || day_of(changeset),
            chronic: argument(changeset, :chronic) || false,
            certainty: certainty(changeset, options)
          },
          options
        )
        |> Ash.create()
        |> case do
          {:ok, episode} -> put(changeset, episode.id)
          {:error, error} -> Ash.Changeset.add_error(changeset, error)
        end

      {:error, error} ->
        Ash.Changeset.add_error(changeset, error)
    end
  end

  # A ruled-out diagnosis joins the ongoing episode of its condition, and
  # ends it. With none, it starts none.
  defp rule_out(changeset, condition_id, options) do
    resident_id = Ash.Changeset.get_attribute(changeset, :resident_id)

    case Rescord.Journal.ongoing_episode(resident_id, condition_id, options) do
      {:ok, nil} -> changeset
      {:ok, episode} -> changeset |> put(episode.id) |> certify(options)
      {:error, error} -> Ash.Changeset.add_error(changeset, error)
    end
  end

  # The episode of the diagnosis gets its certainty when the diagnosis is
  # the newest of the episode: a ruled-out one ends on the day of the
  # entry, and one that is no longer ruled out is open again.
  defp certify(%{valid?: false} = changeset, _options), do: changeset

  defp certify(changeset, options) do
    certainty = certainty(changeset, options)

    with id when not is_nil(id) <- Ash.Changeset.get_attribute(changeset, :episode_id),
         {:ok, %Episode{} = episode} <-
           Ash.get(Episode, id, [not_found_error?: false] ++ options),
         true <- newest?(changeset, episode, options) do
      changes =
        cond do
          certainty == :ruled_out ->
            %{certainty: certainty, ended_on: episode.ended_on || last_day(changeset, episode)}

          episode.certainty == :ruled_out ->
            %{certainty: certainty, ended_on: nil}

          true ->
            %{certainty: certainty}
        end

      if Enum.all?(changes, fn {key, value} -> Map.fetch!(episode, key) == value end) do
        changeset
      else
        episode
        |> Ash.Changeset.for_update(:certify, changes, options)
        |> Ash.update()
        |> case do
          {:ok, _episode} -> changeset
          {:error, error} -> Ash.Changeset.add_error(changeset, error)
        end
      end
    else
      {:error, error} -> Ash.Changeset.add_error(changeset, error)
      _no_episode_or_older -> changeset
    end
  end

  # Whether no other diagnosis of the episode happened after this one.
  defp newest?(changeset, episode, options) do
    at = Ash.Changeset.get_attribute(changeset, :happened_at)
    # A new entry is not written yet; a correction is not after itself.
    id = if changeset.action_type == :update, do: changeset.data.id

    JournalEntry
    |> Ash.Query.filter(
      episode_id == ^episode.id and kind == :diagnosis and is_nil(follows_id) and
        happened_at > ^at
    )
    |> then(&if(id, do: Ash.Query.filter(&1, id != ^id), else: &1))
    |> Ash.Query.limit(1)
    |> Ash.read!(options) == []
  end

  # The last day of a ruled-out episode: the day of the entry, and never
  # before the first day of the episode.
  defp last_day(changeset, episode) do
    day = day_of(changeset)
    if Date.compare(day, episode.started_on) == :lt, do: episode.started_on, else: day
  end

  # The certainty that the entry gives: the argument, or the one of its
  # diagnosis for a correction that gives none, or `confirmed`.
  defp certainty(changeset, options) do
    argument(changeset, :certainty) ||
      (changeset.action_type == :update && certainty_of(changeset.data, options)) ||
      :confirmed
  end

  defp rename(changeset, episode_id, condition_id, options) do
    with {:ok, %Episode{} = episode} <-
           Ash.get(Episode, episode_id, [not_found_error?: false] ++ options),
         {:ok, _episode} <-
           episode
           |> Ash.Changeset.for_update(:rename, %{condition_id: condition_id}, options)
           |> Ash.update() do
      changeset
    else
      # The episode was removed: the diagnosis is about no condition.
      {:ok, nil} -> changeset
      {:error, error} -> Ash.Changeset.add_error(changeset, error)
    end
  end

  # Whether no other diagnosis names the episode of this one.
  defp only_diagnosis?(entry, options) do
    JournalEntry
    |> Ash.Query.filter(
      episode_id == ^entry.episode_id and kind == :diagnosis and is_nil(follows_id) and
        id != ^entry.id
    )
    |> Ash.Query.limit(1)
    |> Ash.read!(options) == []
  end

  # The day of the entry in the time zone of the organisation.
  defp day_of(changeset) do
    Rescord.Accounts.local_date(
      changeset.tenant,
      Ash.Changeset.get_attribute(changeset, :happened_at)
    )
  end

  defp certainty_of(%{id: nil}, _options), do: nil

  defp certainty_of(entry, options) do
    Diagnosis
    |> Ash.Query.filter(entry_id == ^entry.id)
    |> Ash.read_one!(options)
    |> case do
      nil -> nil
      diagnosis -> diagnosis.certainty
    end
  end

  defp condition_of(entry, options) do
    Diagnosis
    |> Ash.Query.filter(entry_id == ^entry.id)
    |> Ash.read_one!(options)
    |> case do
      nil -> nil
      diagnosis -> diagnosis.condition_id
    end
  end

  defp episode_of_entry(id, options) do
    case Ash.get!(JournalEntry, id, [not_found_error?: false] ++ options) do
      nil -> nil
      entry -> entry.episode_id
    end
  end

  defp episode_of_prescription(nil, _options), do: nil

  defp episode_of_prescription(id, options) do
    case Ash.get!(Prescription, id, [not_found_error?: false] ++ options) do
      nil -> nil
      prescription -> episode_of_entry(prescription.entry_id, options)
    end
  end

  defp put(changeset, nil), do: changeset
  defp put(changeset, id), do: Ash.Changeset.force_change_attribute(changeset, :episode_id, id)

  defp argument(changeset, name) do
    case Ash.Changeset.fetch_argument(changeset, name) do
      {:ok, value} -> value
      :error -> nil
    end
  end

  defp options(changeset, context) do
    base = [
      actor: context.actor,
      tenant: changeset.tenant,
      context: Rescord.Correlation.context(changeset),
      authorize?: false
    ]

    case changeset.as_of do
      %DateTime{} = instant -> [as_of: instant] ++ base
      _not_set -> base
    end
  end
end
