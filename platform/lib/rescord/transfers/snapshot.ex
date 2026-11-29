defmodule Rescord.Transfers.Snapshot do
  @moduledoc """
  The copy of a resident that a transfer holds (ADR 0042): plain data, with
  text keys, that does not change after the transfer.

  `build/3` reads the resident in the schema of the refuge that sends it,
  with the options of the caller, and returns a map:

    * `"facts"` - always: the name, the species, the sex, the date of
      birth, the desex status, the size class, the coat, the markings, the
      breeds, the colours, the temperaments, the identifiers, the arrival
      date and the status;
    * `"medical"` - always: each entry of a medical kind, the newest first,
      with its kind, its time, its note, its facts and its files (ADR 0043),
      and under `"about"` the name of the condition that it is about;
    * `"conditions"` - always (ADR 0083): each condition of the resident by
      its name, with its first day, its last day when it is over, the mark
      for a chronic condition, its certainty (ADR 0131) and its note. The
      ones that are not over are first. A copy of an earlier version of
      Rescord has no such key;
    * `"allergies"` - always (ADR 0133): each allergy and reaction of the
      resident, with its substance, its kind, the reaction, the mark for a
      severe one, its certainty and the day of the last reaction. The
      ruled-out ones are last. A copy of an earlier version of Rescord has
      no such key, and the page of the copy says that it does not say;
    * `"journal"` - with the part `:journal`: each other entry;
    * `"stay"` - with the part `:stay`: the arrival, the absence and the
      departure;
    * `"placements"` - with the part `:placements`: each change of the
      placement of the resident, with the name of the location;
    * `"relations"` - with the part `:relations`: the parents, the young,
      the families and the groups, by name;
    * `"photos"` - with the part `:photos` (ADR 0057): each photo of the
      resident with its caption, its date and its thumbnail, the albums
      with the photos of each, and the profile picture. A photo of a
      journal entry is the file of its entry, and the copy holds it once.

  `build/3` also returns the source of each file: its id, its key in the
  store, and its type. A thumbnail is a source by its key too: `build/3`
  reads it, because the copy states the size of each file and no record
  holds the size of a thumbnail, and the job of a transfer reads it again
  (ADR 0100). The copy names no key.

  `clean/1` rebuilds a copy that came from another server, with the keys
  and the types of values above alone, so a page that shows it meets
  nothing that it does not know.

  A date is ISO 8601 text, an instant is ISO 8601 text in UTC, a number is
  text, and a value of a list is its label. The copy names no id of the
  refuge that sends it, other than in the record of the transfer.
  """

  alias Rescord.{Journal, Locations, Photos, Residents, Storage}

  @parts [:journal, :stay, :placements, :relations, :photos]

  @doc "The parts that a sender can add to the facts and the medical history."
  @spec parts() :: [atom]
  def parts, do: @parts

  @doc """
  The copy of a resident with the parts `parts`, or `:error` when the
  options can read no such resident.
  """
  @spec build(String.t(), [atom], keyword) :: {:ok, map, [map]} | :error
  def build(resident_id, parts, opts) do
    with {:ok, %{} = resident} <- Residents.resident_with_facts(resident_id, opts),
         {:ok, entries} <- Journal.entries(resident_id, opts),
         {:ok, episodes} <- Journal.episodes_of(resident_id, opts),
         {:ok, allergies} <- Journal.allergies_of(resident_id, opts) do
      {medical, other} = Enum.split_with(entries, &Journal.medical?(&1.kind))
      included = if :journal in parts, do: entries, else: medical
      {:ok, files_of} = Journal.attachments_of(Enum.map(included, & &1.id), opts)
      entry = &entry(&1, Map.get(files_of, &1.id, []))

      {photos, photo_sources} =
        if :photos in parts, do: photos(resident_id, opts), else: {nil, []}

      copy =
        %{
          "facts" => facts(resident),
          "medical" => Enum.map(medical, entry),
          "conditions" => Enum.map(episodes, &condition/1),
          "allergies" => Enum.map(allergies, &allergy/1),
          "taken_at" => DateTime.to_iso8601(DateTime.utc_now())
        }
        |> put_part(:journal in parts, "journal", fn -> Enum.map(other, entry) end)
        |> put_part(:stay in parts, "stay", fn -> stay(resident) end)
        |> put_part(:placements in parts, "placements", fn -> placements(resident_id, opts) end)
        |> put_part(:relations in parts, "relations", fn -> relations(resident_id, opts) end)
        |> put_part(:photos in parts, "photos", fn -> photos end)

      sources =
        for {_entry_id, attachments} <- files_of, attachment <- attachments do
          %{
            "id" => attachment.id,
            "key" => attachment.key,
            "content_type" => attachment.content_type
          }
        end

      # A photo of a journal entry is a file of its entry too: one source.
      {:ok, copy, Enum.uniq_by(sources ++ photo_sources, & &1["id"])}
    else
      _no_resident -> :error
    end
  end

  @doc """
  Each file that a copy names, one time: the files of its entries, its
  photos and their thumbnails, each with `"id"`, `"content_type"` and
  `"size"`.
  """
  @spec files(map) :: [map]
  def files(copy) do
    of_entries =
      for entry <- List.wrap(copy["medical"]) ++ List.wrap(copy["journal"]),
          file <- entry["files"] || [],
          do: file

    photos = photos_of(copy)
    thumbnails = for %{"thumbnail" => %{} = thumbnail} <- photos, do: thumbnail

    Enum.uniq_by(of_entries ++ photos ++ thumbnails, & &1["id"])
  end

  @doc """
  The copy with `size` as the size of each place that names the file
  `file_id`: a file of an entry, or a photo (issue 34).

      iex> copy = %{"journal" => [%{"files" => [%{"id" => "a", "size" => 9}]}], "photos" => [%{"id" => "a", "size" => 9, "thumbnail" => nil}]}
      iex> Rescord.Transfers.Snapshot.put_file_size(copy, "a", 4)
      %{"journal" => [%{"files" => [%{"id" => "a", "size" => 4}]}], "photos" => [%{"id" => "a", "size" => 4, "thumbnail" => nil}]}
  """
  @spec put_file_size(term, String.t(), non_neg_integer) :: term
  def put_file_size(%{"id" => file_id, "size" => _old} = file, file_id, size),
    do: %{file | "size" => size}

  def put_file_size(%{} = map, file_id, size),
    do: Map.new(map, fn {key, value} -> {key, put_file_size(value, file_id, size)} end)

  def put_file_size(list, file_id, size) when is_list(list),
    do: Enum.map(list, &put_file_size(&1, file_id, size))

  def put_file_size(other, _file_id, _size), do: other

  @doc "The photos of a copy, the newest first, or `[]` for a copy with no such part."

  @spec photos_of(map) :: [map]
  def photos_of(%{"photos" => %{"photos" => photos}}) when is_list(photos), do: photos
  def photos_of(_copy), do: []

  defp put_part(copy, true, key, value), do: Map.put(copy, key, value.())
  defp put_part(copy, false, _key, _value), do: copy

  defp facts(resident) do
    %{
      "name" => resident.name,
      "species" => label(resident.species),
      "sex" => text(resident.sex),
      "born_on" => date(resident.born_on),
      "born_on_estimated" => resident.born_on_estimated,
      "desex_status" => text(resident.desex_status),
      "size_class" => label(resident.size_class),
      "coat" => label(resident.coat),
      "markings" => resident.markings,
      "breeds" => Enum.map(resident.resident_breeds, &label(&1.breed)),
      "colours" => Enum.map(resident.resident_colours, &label(&1.colour)),
      "temperaments" => Enum.map(resident.resident_temperaments, &label(&1.temperament)),
      "identifiers" =>
        Enum.map(resident.identifiers, &%{"kind" => label(&1.kind), "value" => &1.value}),
      "arrived_on" => date(resident.arrival && resident.arrival.arrived_on),
      "status" => text(resident.status)
    }
  end

  defp entry(entry, attachments) do
    %{
      "kind" => text(entry.kind),
      "at" => DateTime.to_iso8601(entry.happened_at),
      "note" => entry.note,
      "about" => about(entry),
      "facts" => entry_facts(entry),
      "files" =>
        Enum.map(
          attachments,
          &%{
            "id" => &1.id,
            "name" => &1.name,
            "content_type" => &1.content_type,
            "size" => &1.size
          }
        )
    }
  end

  # The name of the condition that an entry is about, or nil.
  defp about(%{episode: %{condition: condition}}), do: label(condition)
  defp about(_entry), do: nil

  defp condition(episode) do
    %{
      "condition" => label(episode.condition),
      "started_on" => date(episode.started_on),
      "ended_on" => date(episode.ended_on),
      "chronic" => episode.chronic,
      "certainty" => text(episode.certainty),
      "note" => episode.note
    }
  end

  defp allergy(allergy) do
    %{
      "substance" => allergy.substance,
      "category" => text(allergy.category),
      "reaction" => allergy.reaction,
      "severe" => allergy.severe,
      "certainty" => text(allergy.certainty),
      "last_reacted_on" => date(allergy.last_reacted_on)
    }
  end

  defp entry_facts(%{measurement: %{} = m}) do
    %{
      "measure_kind" => label(m.measure_kind),
      "value" => m.value && Decimal.to_string(Decimal.normalize(m.value), :normal),
      "unit" => label(m.unit)
    }
  end

  defp entry_facts(%{diagnosis: %{} = d}),
    do: %{"condition" => label(d.condition), "certainty" => text(d.certainty)}

  defp entry_facts(%{procedure: %{} = p}), do: %{"procedure" => label(p.procedure_kind)}

  defp entry_facts(%{vaccination: %{} = v}),
    do: %{"vaccine" => v.vaccine, "next_due_on" => date(v.next_due_on)}

  defp entry_facts(%{prescription: %{} = p}) do
    %{
      "medication" => p.medication,
      "dose" => p.dose,
      "route" => text(p.route),
      "starts_on" => date(p.starts_on),
      "ends_on" => date(p.ends_on),
      "course" => p.course && text(p.course)
    }
  end

  defp entry_facts(%{dose: %{} = d}) do
    medication = if match?(%{medication: _}, d.prescription), do: d.prescription.medication
    %{"medication" => medication, "amount" => d.amount}
  end

  defp entry_facts(_entry), do: %{}

  defp stay(resident) do
    %{
      "arrival" =>
        resident.arrival &&
          %{
            "kind" => text(resident.arrival.kind),
            "on" => date(resident.arrival.arrived_on),
            "note" => resident.arrival.note
          },
      "absence" =>
        resident.absence &&
          %{
            "reason" => resident.absence.reason,
            "expected_back_on" => date(resident.absence.expected_back_on)
          },
      "departure" =>
        resident.departure &&
          %{
            "kind" => text(resident.departure.kind),
            "on" => date(resident.departure.departed_on),
            "note" => resident.departure.note
          }
    }
  end

  defp placements(resident_id, opts) do
    {:ok, tree} = Locations.tree(opts)

    names =
      Map.new(Locations.flat(tree), fn {node, _depth} ->
        {node.location.id, node.location.name}
      end)

    for change <- Locations.changes(resident_id, opts) do
      %{
        "at" => DateTime.to_iso8601(change.at),
        "kind" => text(change.kind),
        "location" => Map.get(names, change.record.location_id, "A location that is closed")
      }
    end
  end

  defp relations(resident_id, opts) do
    case Residents.relations(resident_id, opts) do
      nil ->
        %{}

      relations ->
        %{
          "parents" =>
            Enum.map(relations.parents, &%{"role" => text(&1.role), "name" => &1.parent.name}),
          "young" => Enum.map(relations.young, & &1.resident.name),
          "families" => Enum.map(relations.families, & &1.family.name),
          "groups" =>
            Enum.map(relations.groups, fn {_membership, group} -> Residents.group_name(group) end)
        }
    end
  end

  # The photos of a resident, its albums and its profile picture, and the
  # sources of the files. A photo has the id of its file: the id of the
  # attachment for a photo of a journal entry, so that the copy holds the
  # file once, and the id of the photo record for each other photo.
  defp photos(resident_id, opts) do
    with {:ok, items} <- Photos.photos_of(resident_id, opts),
         {:ok, albums} <- Photos.albums(resident_id, opts),
         {:ok, profile} <- Photos.profile_photo(resident_id, opts) do
      files = Enum.map(items, &photo_file/1)
      thumbnails = Map.new(files, &{&1.id, thumbnail(&1.thumbnail_key)})

      copy = %{
        "photos" =>
          for {item, file} <- Enum.zip(items, files) do
            %{
              "id" => file.id,
              "caption" => item.caption,
              "taken_on" => date(item.taken_on),
              "content_type" => file.content_type,
              "size" => file.size,
              "thumbnail" =>
                case thumbnails[file.id] do
                  {id, type, size, _key} ->
                    %{"id" => id, "content_type" => type, "size" => size}

                  nil ->
                    nil
                end
            }
          end,
        "albums" =>
          for album <- albums do
            %{
              "name" => album.name,
              "photos" =>
                for(
                  {item, file} <- Enum.zip(items, files),
                  album.id in item.album_ids,
                  do: file.id
                )
            }
          end,
        "profile" => profile && (profile.attachment_id || profile.id)
      }

      sources =
        Enum.map(files, &%{"id" => &1.id, "key" => &1.key, "content_type" => &1.content_type}) ++
          for {_photo_id, {id, type, _size, key}} <- thumbnails do
            %{"id" => id, "key" => key, "content_type" => type}
          end

      {copy, sources}
    else
      _refused -> {%{"photos" => [], "albums" => [], "profile" => nil}, []}
    end
  end

  defp photo_file(%{attachment: %{} = attachment}) do
    Map.take(attachment, [:id, :key, :thumbnail_key, :content_type, :size])
  end

  defp photo_file(%{photo: photo}) do
    Map.take(photo, [:id, :key, :thumbnail_key, :content_type, :size])
  end

  # The thumbnail of a photo, with an id of its own in the copy, its type,
  # its size and its key, or `nil` for an old photo of the journal that has
  # none, and for one that the store does not give: the page of the copy
  # then shows the photo. The copy states the size of each file, so the
  # thumbnail is read here; the job of the transfer reads it again by its
  # key (ADR 0100).
  defp thumbnail(key) when is_binary(key) do
    with {:ok, bytes} <- Storage.get_named(key),
         "image/" <> _ = type <- Journal.file_type(bytes) do
      {Ecto.UUID.generate(), type, byte_size(bytes), key}
    else
      _no_thumbnail -> nil
    end
  end

  defp thumbnail(_none), do: nil

  defp label(%{label: label}), do: to_string(label)
  defp label(_none), do: nil

  defp date(%Date{} = date), do: Date.to_iso8601(date)
  defp date(_none), do: nil

  defp text(nil), do: nil
  defp text(value) when is_atom(value), do: Atom.to_string(value)
  defp text(value), do: to_string(value)

  @doc """
  A copy from another server, rebuilt with the keys and the types of
  `build/3` alone: text, a date or an instant that parses, a boolean, or a
  list of those. Each other value is dropped. Returns `:error` for a value
  that is not a map with facts.
  """
  @spec clean(term) :: {:ok, map} | :error
  def clean(%{"facts" => %{} = facts} = copy) do
    cleaned =
      %{
        "facts" => clean_facts(facts),
        "medical" => clean_list(copy["medical"], &clean_entry/1),
        "taken_at" => instant(copy["taken_at"])
      }
      |> maybe(
        "conditions",
        copy,
        &clean_list(&1, fn condition -> clean_condition(condition) end)
      )
      |> maybe("allergies", copy, &clean_list(&1, fn allergy -> clean_allergy(allergy) end))
      |> maybe("journal", copy, &clean_list(&1, fn entry -> clean_entry(entry) end))
      |> maybe("stay", copy, &clean_stay/1)
      |> maybe(
        "placements",
        copy,
        &clean_list(&1, fn p -> pick(p, ~w(kind location), at: ["at"]) end)
      )
      |> maybe("relations", copy, &clean_relations/1)
      |> maybe("photos", copy, &clean_photos/1)

    {:ok, cleaned}
  end

  def clean(_other), do: :error

  defp clean_facts(facts) do
    facts
    |> pick(~w(name species sex desex_status size_class coat markings status),
      dates: ~w(born_on arrived_on)
    )
    |> Map.merge(%{
      "born_on_estimated" => facts["born_on_estimated"] == true,
      "breeds" => strings(facts["breeds"]),
      "colours" => strings(facts["colours"]),
      "temperaments" => strings(facts["temperaments"]),
      "identifiers" => clean_list(facts["identifiers"], &pick(&1, ~w(kind value)))
    })
  end

  defp clean_entry(%{} = entry) do
    entry
    |> pick(~w(kind note about), at: ["at"])
    |> Map.put(
      "facts",
      pick(
        if(is_map(entry["facts"]), do: entry["facts"], else: %{}),
        ~w(measure_kind value unit condition procedure vaccine medication dose route amount),
        dates: ~w(starts_on ends_on next_due_on)
      )
      |> keep_certainty(entry["facts"])
      |> keep_course(entry["facts"])
    )
    |> Map.put("files", clean_list(entry["files"], &clean_file/1))
  end

  defp clean_entry(_other), do: nil

  # A condition with no name or no first day says nothing: it is dropped.
  defp clean_condition(%{} = condition) do
    case pick(condition, ~w(condition note), dates: ~w(started_on ended_on)) do
      %{"condition" => name, "started_on" => from} = cleaned
      when is_binary(name) and is_binary(from) ->
        cleaned
        |> Map.put("chronic", condition["chronic"] == true)
        |> keep_certainty(condition)

      _incomplete ->
        nil
    end
  end

  defp clean_condition(_other), do: nil

  # The certainty of a condition or a diagnosis (ADR 0131), when it is one
  # of the three that Rescord knows. A copy of an earlier server has none.
  @certainties ~w(suspected confirmed ruled_out)

  defp keep_certainty(cleaned, %{"certainty" => certainty}) when certainty in @certainties,
    do: Map.put(cleaned, "certainty", certainty)

  defp keep_certainty(cleaned, _source), do: cleaned

  # An allergy with no substance, or with a certainty that Rescord does not
  # know, says nothing that a page can trust: it is dropped. A kind that
  # Rescord does not know is "other".
  @categories ~w(medication vaccine food environment other)

  defp clean_allergy(%{"substance" => substance, "certainty" => certainty} = allergy)
       when is_binary(substance) and substance != "" and certainty in @certainties do
    allergy
    |> pick(~w(substance reaction), dates: ~w(last_reacted_on))
    |> Map.merge(%{
      "category" =>
        if(allergy["category"] in @categories, do: allergy["category"], else: "other"),
      "severe" => allergy["severe"] == true,
      "certainty" => certainty
    })
  end

  defp clean_allergy(_other), do: nil

  # Whether a prescription is a short course or long-term (ADR 0132).
  defp keep_course(cleaned, %{"course" => course}) when course in ~w(short long_term),
    do: Map.put(cleaned, "course", course)

  defp keep_course(cleaned, _source), do: cleaned

  defp clean_file(%{"id" => id, "size" => size} = file) when is_integer(size) and size >= 0 do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> file |> pick(~w(name content_type)) |> Map.merge(%{"id" => id, "size" => size})
      :error -> nil
    end
  end

  defp clean_file(_other), do: nil

  # The photos, each with an id that no other photo has, and the albums
  # and the profile picture, which name photos of the copy alone.
  defp clean_photos(%{} = part) do
    photos = part["photos"] |> clean_list(&clean_photo/1) |> Enum.uniq_by(& &1["id"])
    ids = MapSet.new(photos, & &1["id"])
    known = fn id -> is_binary(id) and MapSet.member?(ids, id) end

    %{
      "photos" => photos,
      "albums" =>
        clean_list(part["albums"], fn
          %{"name" => name} = album when is_binary(name) ->
            %{
              "name" => string(name),
              "photos" => album["photos"] |> List.wrap() |> Enum.filter(known) |> Enum.uniq()
            }

          _other ->
            nil
        end),
      "profile" => if(known.(part["profile"]), do: part["profile"])
    }
  end

  defp clean_photos(_other), do: %{"photos" => [], "albums" => [], "profile" => nil}

  defp clean_photo(%{} = photo) do
    with %{"id" => id, "size" => size, "content_type" => type} <- clean_image(photo) do
      photo
      |> pick(~w(caption), dates: ~w(taken_on))
      |> Map.merge(%{
        "id" => id,
        "size" => size,
        "content_type" => type,
        "thumbnail" => clean_image(photo["thumbnail"])
      })
    end
  end

  defp clean_photo(_other), do: nil

  # The id, the type and the size of a photo or a thumbnail, or `nil` for
  # one that is no image.
  defp clean_image(%{"id" => id, "size" => size, "content_type" => "image/" <> _ = type})
       when is_integer(size) and size >= 0 do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> %{"id" => id, "size" => size, "content_type" => String.slice(type, 0, 100)}
      :error -> nil
    end
  end

  defp clean_image(_other), do: nil

  defp clean_stay(%{} = stay) do
    for key <- ~w(arrival absence departure), into: %{} do
      value =
        case stay[key] do
          %{} = part -> pick(part, ~w(kind note reason), dates: ~w(on expected_back_on))
          _none -> nil
        end

      {key, value}
    end
  end

  defp clean_stay(_other), do: nil

  defp clean_relations(%{} = relations) do
    %{
      "parents" => clean_list(relations["parents"], &pick(&1, ~w(role name))),
      "young" => strings(relations["young"]),
      "families" => strings(relations["families"]),
      "groups" => strings(relations["groups"])
    }
  end

  defp clean_relations(_other), do: nil

  defp maybe(cleaned, key, copy, clean) do
    if Map.has_key?(copy, key), do: Map.put(cleaned, key, clean.(copy[key])), else: cleaned
  end

  defp clean_list(list, clean) when is_list(list),
    do: list |> Enum.take(5000) |> Enum.map(clean) |> Enum.reject(&is_nil/1)

  defp clean_list(_other, _clean), do: []

  # The text values of `keys`, the dates of `:dates` and the instants of
  # `:at`, each when it has the right type, and else `nil`.
  defp pick(map, keys, opts \\ [])

  defp pick(%{} = map, keys, opts) do
    texts = Map.new(keys, &{&1, string(map[&1])})
    dates = Map.new(Keyword.get(opts, :dates, []), &{&1, date_text(map[&1])})
    instants = Map.new(Keyword.get(opts, :at, []), &{&1, instant(map[&1])})
    texts |> Map.merge(dates) |> Map.merge(instants)
  end

  defp pick(_other, _keys, _opts), do: nil

  defp string(text) when is_binary(text), do: String.slice(text, 0, 2000)
  defp string(_other), do: nil

  defp strings(list) when is_list(list), do: list |> Enum.map(&string/1) |> Enum.reject(&is_nil/1)
  defp strings(_other), do: []

  defp date_text(text) when is_binary(text) do
    case Date.from_iso8601(text) do
      {:ok, _date} -> text
      _bad -> nil
    end
  end

  defp date_text(_other), do: nil

  defp instant(text) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, _instant, _offset} -> text
      _bad -> nil
    end
  end

  defp instant(_other), do: nil
end
