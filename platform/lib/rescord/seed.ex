defmodule Rescord.Seed do
  @moduledoc """
  The sample refuge (issue 51): one organisation with made-up records and
  a history of some weeks, for development, for a trial server and for the
  pictures of the documentation.

      Rescord.Seed.plant(short_name: "wattle-creek", admin: "you@example.org")

  Options:

    * `:short_name`: required. A short name that exists is refused with
      `{:error, :short_name_taken}`, so the seed never writes into a real
      refuge.
    * `:name`: "Wattle Creek Animal Rescue (sample)".
    * `:admin`: the address of the administrator: a user who exists, or a
      new user made with `Ash.Seed`, who signs in with a link as each
      person does. With none, a made-up address in `.invalid`.
    * `:member`: the address of the member, made-up in `.invalid` when left
      out.
    * `:time_zone`: "Australia/Brisbane". `:locale`: "en-AU".
    * `:history`: true. With false, the refuge holds the records of today
      alone, as the evaluation of Ruby needs (`Rescord.Ruby.Eval.Seed`).

  Each record is made up. No email goes: the members are made with
  `Ash.Seed`, not with an invitation, and each made-up address ends in
  `.invalid`, which no mail server takes. Nothing removes the organisation.

  ## The records of today

  Five residents (Biscuit and Juniper the goats, Clover the guinea pig,
  Pepper the rabbit and Maple the dog), a barn with a goat pen inside it, a
  small animal room and two kennels, the tasks of yesterday, today and
  tomorrow (one of today done, one of yesterday late), weights, the
  meloxicam of the two goats, a note, and three items of the inventory:
  meloxicam that expires soon, hay below its reorder level, and pellets.

  ## The history

  Each part is a function of its own:

    * Willow, a cat with a litter of three kittens born in care 12 weeks
      ago, with their family and their parent links, and their weight each
      week;
    * Rusty, a dog that left 20 days ago, adopted out;
    * the group "Goat herd";
    * the housing as of the first day, and a move: Maple went from the
      intake kennel to Kennel 1 30 days ago;
    * more weights of Biscuit since she came;
    * a diagnosis of Willow 25 days ago that started a condition, which
      ended 10 days ago, and the doses of the meloxicam of Biscuit;
    * two routines, the feeds of each day and a weekly clean, and their
      tasks of the last 28 days: most done, some skipped with a reason, two
      done late;
    * the lots of the inventory received 60 and 20 days ago, and the use
      of the hay;
    * four expenses with GST, approved, submitted and declined;
    * two comments on a journal entry.

  The seed writes from the oldest day forward. The local values of the
  lists come first, as of the first day, because a record that names a
  value as of a day needs that value on that day. Each temporal record is
  then written through its domain, as the administrator, with `as_of:`
  the instant of its day (ADR 0012). The tasks are not temporal, and an
  action finishes a task only now, so the tasks of the past are made with
  `Ash.Seed`, each with its `finished_at` on its day. The days count back
  from `Rescord.Accounts.today/1` of the refuge, so the sample is always
  of this week.
  """

  # The seed uses the interface of each domain, as a page does.
  use Boundary,
    top_level?: true,
    deps: [
      Rescord.Accounts,
      Rescord.Comments,
      Rescord.Expenses,
      Rescord.Inventory,
      Rescord.Journal,
      Rescord.Lists,
      Rescord.Locations,
      Rescord.Residents,
      Rescord.Tasks
    ]

  alias Rescord.{
    Accounts,
    Comments,
    Expenses,
    Inventory,
    Journal,
    Lists,
    Locations,
    Residents,
    Tasks
  }

  alias Rescord.Accounts.{Member, User}

  # The first day of the history, in days before today.
  @first_day 100

  @typedoc """
  What `plant/1` gives: the organisation, its day, the user of each member
  by the key of the role, the residents by name with the day that each
  came, the tasks of today's records by key, the ids of the local values
  of the lists by list and name, and the records of the history.
  """
  @type t :: %{
          organisation: Ash.Resource.record(),
          today: Date.t(),
          members: %{administrator: Ash.Resource.record(), member: Ash.Resource.record()},
          residents: %{String.t() => Ash.Resource.record()},
          arrived: %{String.t() => Date.t()},
          tasks: %{atom => Ash.Resource.record()},
          values: %{atom => %{String.t() => Ecto.UUID.t()}},
          history: map
        }

  # Each resident of today's records: the name, the species, the sex, the
  # days since it came.
  @residents [
    {"Biscuit", "Goat", :female, 40},
    {"Juniper", "Goat", :male, 20},
    {"Clover", "Guinea pig", :female, 12},
    {"Pepper", "Rabbit", :male, 3},
    {"Maple", "Dog", :female, 90}
  ]

  # Each task of today's records: the key, the day from today, the time,
  # the title, the kind, the residents it is about, the note.
  @tasks [
    {:check_fence, -1, ~T[15:00:00], "Check the paddock fence", "Clean", [], nil},
    {:feed_goats, 0, ~T[07:00:00], "Feed the goats", "Feed", ["Biscuit", "Juniper"], nil},
    {:meloxicam_biscuit, 0, ~T[08:00:00], "Give Biscuit her meloxicam", "Medicate", ["Biscuit"],
     "0.5 ml by mouth, with food."},
    {:weigh_clover, 0, ~T[12:00:00], "Weigh Clover", "Weigh", ["Clover"],
     "She was 780 g last week."},
    {:clean_hutch, 0, ~T[16:00:00], "Clean the rabbit hutch", "Clean", ["Pepper"], nil},
    {:evening_feed, 0, ~T[17:30:00], "Evening feed", "Feed", [], nil},
    {:feed_goats_tomorrow, 1, ~T[07:00:00], "Feed the goats", "Feed", ["Biscuit", "Juniper"],
     nil},
    {:vet_maple, 1, ~T[10:00:00], "Vet visit for Maple", "Medicate", ["Maple"],
     "Dr Nguyen comes at 10. No food for Maple after midnight."}
  ]

  # The local values of the lists that the records name.
  @values %{
    species: ["Goat", "Guinea pig", "Rabbit", "Dog", "Cat"],
    task_kind: ["Feed", "Medicate", "Weigh", "Clean"],
    measure_kind: ["Weight"],
    unit: ["kg", "g", "mL", "bale", "bag"],
    item_category: ["Medication", "Feed"],
    condition: ["Cat flu"],
    expense_category: ["Vet care", "Feed", "Supplies"]
  }

  @doc """
  Plants the sample refuge. `{:error, :short_name_taken}` when an
  organisation has the short name already: then nothing is written.
  """
  @spec plant(keyword) :: {:ok, t} | {:error, :short_name_taken}
  def plant(options) do
    short_name = Keyword.fetch!(options, :short_name)

    case Accounts.organisation_by_short_name(short_name, authorize?: false) do
      {:ok, nil} -> {:ok, plant_new(short_name, options)}
      {:ok, _organisation} -> {:error, :short_name_taken}
    end
  end

  @doc "As `plant/1`, and raises when the short name is taken."
  @spec plant!(keyword) :: t
  def plant!(options) do
    case plant(options) do
      {:ok, seed} -> seed
      {:error, :short_name_taken} -> raise ArgumentError, "the short name is taken"
    end
  end

  defp plant_new(short_name, options) do
    history? = Keyword.get(options, :history, true)

    organisation =
      Accounts.create_organisation!(
        %{
          name: Keyword.get(options, :name, "Wattle Creek Animal Rescue (sample)"),
          short_name: short_name,
          time_zone: Keyword.get(options, :time_zone, "Australia/Brisbane"),
          locale: Keyword.get(options, :locale, "en-AU")
        },
        # No person makes this organisation: a command does.
        authorize?: false
      )

    members = members!(organisation, short_name, options)
    admin = [actor: members.administrator, tenant: organisation]
    today = Accounts.today(organisation)

    # The instant of a day before today, at a time of that day, as the
    # option of a write. With no history, each record is written now.
    at = fn days, time ->
      if history?,
        do: [as_of: Accounts.local_instant(organisation, Date.add(today, -days), time)],
        else: []
    end

    seed = %{
      organisation: organisation,
      today: today,
      members: members,
      admin: admin,
      at: at,
      history?: history?
    }

    values = values!(seed)
    seed = Map.put(seed, :values, values)

    residents = residents!(seed)
    places = house!(seed, residents)
    entries = journal!(seed, residents)
    tasks = tasks!(seed, residents)
    stock = stock!(seed, places)

    history =
      if history?, do: history!(seed, residents, places, entries, stock), else: %{}

    %{
      organisation: organisation,
      today: today,
      members: members,
      residents: residents,
      arrived:
        Map.new(@residents, fn {name, _kind, _sex, days} -> {name, Date.add(today, -days)} end),
      tasks: tasks,
      values: values,
      history: history
    }
  end

  # The administrator and the member. The administrator is the user of the
  # address when one exists.
  defp members!(organisation, short_name, options) do
    roles = Accounts.roles!(tenant: organisation, authorize?: false)

    for key <- [:administrator, :member], into: %{} do
      role = Enum.find(roles, &(&1.key == key))
      user = user!(Keyword.get(options, admin_or_member(key)) || "#{key}@#{short_name}.invalid")
      Ash.Seed.seed!(Member, %{user_id: user.id, role_id: role.id}, tenant: organisation)
      {key, user}
    end
  end

  defp admin_or_member(:administrator), do: :admin
  defp admin_or_member(:member), do: :member

  defp user!(address) do
    case Accounts.user_by_email(address, authorize?: false) do
      {:ok, %User{} = user} -> user
      {:ok, nil} -> Ash.Seed.seed!(User, %{email: address})
    end
  end

  # The local values of the lists, as of the first day.
  defp values!(seed) do
    for {list, names} <- @values, into: %{} do
      {list,
       for name <- names, into: %{} do
         {:ok, value} =
           Lists.add_local_value(list, name, seed.at.(@first_day, ~T[08:00:00]) ++ seed.admin)

         {name, value.id}
       end}
    end
  end

  defp residents!(seed) do
    for {name, kind, sex, days} <- @residents, into: %{} do
      {name,
       Residents.register_resident!(
         %{
           name: name,
           species_id: seed.values.species[kind],
           sex: sex,
           arrival_kind: :surrender,
           arrived_on: Date.add(seed.today, -days)
         },
         seed.at.(days, ~T[09:00:00]) ++ seed.admin
       )}
    end
  end

  # The places, as of the first day, and who lives in each from the day
  # that it came. Maple came to the intake kennel, and moved to Kennel 1
  # 30 days ago (`history!/5`).
  defp house!(seed, residents) do
    first = seed.at.(@first_day, ~T[08:30:00]) ++ seed.admin
    barn = Locations.add_location!(%{name: "Barn"}, first)
    pen = Locations.add_location!(%{name: "Goat pen", capacity: 2, parent_id: barn.id}, first)
    room = Locations.add_location!(%{name: "Small animal room", capacity: 6}, first)
    kennel = Locations.add_location!(%{name: "Kennel 1", capacity: 1}, first)

    intake =
      if seed.history?, do: Locations.add_location!(%{name: "Intake kennel", capacity: 1}, first)

    for {name, place, days} <- [
          {"Biscuit", pen, 40},
          {"Juniper", pen, 20},
          {"Clover", room, 12},
          {"Pepper", room, 3},
          {"Maple", if(seed.history?, do: intake, else: kennel), 90}
        ] do
      Locations.place!(
        %{location_id: place.id, resident_id: residents[name].id},
        seed.at.(days, ~T[09:30:00]) ++ seed.admin
      )
    end

    %{barn: barn, pen: pen, room: room, kennel: kennel, intake: intake}
  end

  # The journal of today's records: weights, the prescriptions of the
  # goats, and a note. The times are days back from now.
  defp journal!(seed, residents) do
    now = DateTime.utc_now()
    ago = &DateTime.add(now, -&1, :day)
    weight = seed.values.measure_kind["Weight"]
    units = seed.values.unit

    entries = [
      {:biscuit_12, "Biscuit",
       %{
         kind: :measurement,
         measure_kind_id: weight,
         value: "12",
         unit_id: units["kg"],
         happened_at: ago.(30)
       }},
      {:biscuit_14, "Biscuit",
       %{
         kind: :measurement,
         measure_kind_id: weight,
         value: "14",
         unit_id: units["kg"],
         happened_at: ago.(2)
       }},
      {:clover_780, "Clover",
       %{
         kind: :measurement,
         measure_kind_id: weight,
         value: "780",
         unit_id: units["g"],
         happened_at: ago.(6)
       }},
      {:meloxicam_biscuit, "Biscuit",
       %{
         kind: :prescription,
         medication: "Meloxicam",
         dose: "0.5 ml by mouth once a day, with food",
         route: :oral,
         starts_on: Date.add(seed.today, -5),
         ends_on: Date.add(seed.today, 9),
         happened_at: ago.(5)
       }},
      {:meloxicam_juniper, "Juniper",
       %{
         kind: :prescription,
         medication: "Meloxicam",
         dose: "0.3 ml by mouth once a day, with food",
         route: :oral,
         starts_on: Date.add(seed.today, -1),
         ends_on: Date.add(seed.today, 6),
         happened_at: ago.(1)
       }},
      {:clover_note, "Clover",
       %{kind: :behaviour, note: "Eating well and very chatty at hay time.", happened_at: ago.(3)}}
    ]

    for {key, name, facts} <- entries, into: %{} do
      {key, write!(seed, residents[name], facts)}
    end
  end

  # A journal entry, written as of the instant when it happened.
  defp write!(seed, resident, facts) do
    as_of = if seed.history?, do: [as_of: facts.happened_at], else: []
    Journal.write_entry!(Map.put(facts, :resident_id, resident.id), as_of ++ seed.admin)
  end

  defp tasks!(seed, residents) do
    tasks =
      for {key, day, time, title, kind, about, note} <- @tasks, into: %{} do
        {key,
         Tasks.plan_task!(
           %{
             title: title,
             note: note,
             due_at: Accounts.local_instant(seed.organisation, Date.add(seed.today, day), time),
             kind_id: seed.values.task_kind[kind],
             resident_ids: Enum.map(about, &residents[&1].id)
           },
           seed.admin
         )}
      end

    # One task of today is done, so that a question about what is left has
    # something to leave out. The task of yesterday is still due: late.
    %{tasks | feed_goats: Tasks.complete_task!(tasks.feed_goats, %{}, seed.admin)}
  end

  # The items of the inventory, each with one lot: received 60 days ago
  # for the feed, and 20 days ago for the medication, in the history.
  defp stock!(seed, places) do
    for {key, name, category, unit, reorder, quantity, expires_in, place, days} <- [
          {:meloxicam, "Meloxicam oral suspension", "Medication", "mL", nil, 30, 10, :room, 20},
          {:hay, "Lucerne hay", "Feed", "bale", 10, if(seed.history?, do: 12, else: 4), nil,
           :barn, 60},
          {:pellets, "Rabbit pellets", "Feed", "bag", 2, 5, 200, :room, 60}
        ],
        into: %{} do
      opts = seed.at.(days, ~T[10:00:00]) ++ seed.admin

      item =
        Inventory.add_item!(
          %{
            name: name,
            category_id: seed.values.item_category[category],
            unit_id: seed.values.unit[unit],
            reorder_level: reorder
          },
          opts
        )

      received =
        if seed.history?,
          do: %{happened_at: Keyword.fetch!(opts, :as_of)},
          else: %{}

      lot =
        Inventory.receive_lot!(
          Map.merge(received, %{
            item_id: item.id,
            quantity: quantity,
            expires_on: expires_in && Date.add(seed.today, expires_in),
            location_id: places[place].id
          }),
          opts
        )

      {key, %{item: item, lot: lot, location: places[place]}}
    end
  end

  defp history!(seed, residents, places, entries, stock) do
    litter = litter!(seed)
    rusty = rusty!(seed)
    herd = herd!(seed, residents)
    move = maple_moves!(seed, residents, places)
    weights = biscuit_weights!(seed, residents)
    condition = cat_flu!(seed, litter.willow)
    doses = doses!(seed, entries.meloxicam_biscuit)
    routines = routines!(seed, residents)
    hay = hay!(seed, stock.hay)
    expenses = expenses!(seed)
    comments = comments!(seed, entries.biscuit_14)

    %{
      litter: litter,
      rusty: rusty,
      herd: herd,
      move: move,
      weights: weights,
      condition: condition,
      doses: doses,
      routines: routines,
      hay: hay,
      expenses: expenses,
      comments: comments
    }
  end

  # Willow came in kitten 98 days ago, and her litter was born in care 84
  # days ago: a family, a parent link for each kitten, and a weight of
  # each kitten each week for 12 weeks.
  defp litter!(seed) do
    cat = seed.values.species["Cat"]

    cat_room =
      Locations.add_location!(%{name: "Cat room", capacity: 4}, at(seed, 98, 8) ++ seed.admin)

    willow =
      Residents.register_resident!(
        %{
          name: "Willow",
          species_id: cat,
          sex: :female,
          arrival_kind: :stray,
          arrived_on: Date.add(seed.today, -98),
          arrival_note: "Found in kitten behind the feed store."
        },
        at(seed, 98, 9) ++ seed.admin
      )

    Locations.place!(
      %{location_id: cat_room.id, resident_id: willow.id},
      at(seed, 98, 10) ++ seed.admin
    )

    born = Date.add(seed.today, -84)

    kittens =
      for {name, sex} <- [{"Fig", :male}, {"Olive", :female}, {"Sage", :female}] do
        kitten =
          Residents.register_resident!(
            %{
              name: name,
              species_id: cat,
              sex: sex,
              born_on: born,
              arrival_kind: :born_in_care,
              arrived_on: born
            },
            at(seed, 84, 9) ++ seed.admin
          )

        Locations.place!(
          %{location_id: cat_room.id, resident_id: kitten.id},
          at(seed, 84, 10) ++ seed.admin
        )

        kitten
      end

    family_opts = at(seed, 84, 11) ++ seed.admin
    {:ok, family} = Residents.name_family("Willow's litter", family_opts)

    for resident <- [willow | kittens] do
      Residents.add_to_family!(%{resident_id: resident.id, family_id: family.id}, family_opts)
    end

    for kitten <- kittens do
      Residents.record_parent!(
        %{resident_id: kitten.id, parent_id: willow.id, role: :mother},
        family_opts
      )
    end

    # About 100 g at birth, and about 110 g more each week.
    weights =
      for {kitten, index} <- Enum.with_index(kittens),
          week <- 0..11 do
        days = 84 - week * 7
        grams = 100 + week * 110 + index * 15

        write!(seed, kitten, %{
          kind: :measurement,
          measure_kind_id: seed.values.measure_kind["Weight"],
          value: to_string(grams),
          unit_id: seed.values.unit["g"],
          happened_at:
            Accounts.local_instant(seed.organisation, Date.add(seed.today, -days), ~T[11:00:00])
        })
      end

    %{willow: willow, kittens: kittens, family: family, room: cat_room, weights: weights}
  end

  # Rusty came 70 days ago, and left 20 days ago, adopted out. A departure
  # has no kind for an adoption (docs/domain.md): it is a transfer out,
  # and the note says so.
  defp rusty!(seed) do
    kennel =
      Locations.add_location!(%{name: "Kennel 2", capacity: 1}, at(seed, 70, 8) ++ seed.admin)

    rusty =
      Residents.register_resident!(
        %{
          name: "Rusty",
          species_id: seed.values.species["Dog"],
          sex: :male,
          arrival_kind: :surrender,
          arrived_on: Date.add(seed.today, -70)
        },
        at(seed, 70, 9) ++ seed.admin
      )

    Locations.place!(
      %{location_id: kennel.id, resident_id: rusty.id},
      at(seed, 70, 10) ++ seed.admin
    )

    departure =
      Residents.record_departure!(
        %{
          resident_id: rusty.id,
          kind: :transfer_out,
          departed_on: Date.add(seed.today, -20),
          note: "Adopted by a family in town."
        },
        at(seed, 20, 14) ++ seed.admin
      )

    %{resident: rusty, kennel: kennel, departure: departure}
  end

  # The goats, as a group from the day that Juniper came.
  defp herd!(seed, residents) do
    Residents.form_group!(
      %{name: "Goat herd", resident_ids: [residents["Biscuit"].id, residents["Juniper"].id]},
      at(seed, 20, 12) ++ seed.admin
    )
  end

  # Maple moved from the intake kennel to Kennel 1 30 days ago.
  defp maple_moves!(seed, residents, places) do
    {:ok, placement} =
      Locations.settle(
        {:resident, residents["Maple"].id},
        places.kennel.id,
        at(seed, 30, 10) ++ seed.admin
      )

    placement
  end

  # Biscuit's weight each week or so since she came, between the two of
  # today's records.
  defp biscuit_weights!(seed, residents) do
    for {days, kilos} <- [{38, "11.6"}, {23, "12.4"}, {16, "13.0"}, {9, "13.6"}] do
      write!(seed, residents["Biscuit"], %{
        kind: :measurement,
        measure_kind_id: seed.values.measure_kind["Weight"],
        value: kilos,
        unit_id: seed.values.unit["kg"],
        happened_at:
          Accounts.local_instant(seed.organisation, Date.add(seed.today, -days), ~T[11:00:00])
      })
    end
  end

  # Willow had cat flu: a diagnosis 25 days ago starts the condition, and
  # it ended 10 days ago (ADR 0083).
  defp cat_flu!(seed, willow) do
    diagnosis =
      write!(seed, willow, %{
        kind: :diagnosis,
        condition_id: seed.values.condition["Cat flu"],
        onset_on: Date.add(seed.today, -25),
        note: "Sneezing and runny eyes. Eating less.",
        happened_at:
          Accounts.local_instant(seed.organisation, Date.add(seed.today, -25), ~T[15:00:00])
      })

    {:ok, episode} = Journal.episode(diagnosis.episode_id, seed.admin)

    resolved =
      Journal.resolve_episode!(
        episode,
        %{ended_on: Date.add(seed.today, -10)},
        at(seed, 10, 16) ++ seed.admin
      )

    %{diagnosis: diagnosis, episode: resolved}
  end

  # The doses of the meloxicam of Biscuit from the day after it started to
  # yesterday (ADR 0122). The prescription is written at its instant 5 days
  # ago, so a dose on its first day could come before it.
  defp doses!(seed, prescription_entry) do
    {:ok, %{prescription: prescription}} =
      Journal.entry_with_facts(prescription_entry.id, seed.admin)

    for days <- 4..1//-1 do
      write!(seed, %{id: prescription_entry.resident_id}, %{
        kind: :dose,
        prescription_id: prescription.id,
        amount: "0.5 mL",
        happened_at:
          Accounts.local_instant(seed.organisation, Date.add(seed.today, -days), ~T[08:10:00])
      })
    end
  end

  # Two routines, and their tasks of the last 28 days: most done, three
  # skipped with a reason, and two done hours late, so that the care
  # calendar has some colour (ADR 0116).
  defp routines!(seed, residents) do
    feeds =
      Tasks.start_routine!(
        %{
          title: "Feed the residents",
          kind_id: seed.values.task_kind["Feed"],
          pattern: :daily,
          times: [~T[07:00:00], ~T[17:30:00]],
          starts_on: seed.today
        },
        seed.admin
      )

    clean =
      Tasks.start_routine!(
        %{
          title: "Clean the small animal room",
          kind_id: seed.values.task_kind["Clean"],
          pattern: :weekly,
          weekdays: [1],
          times: [~T[09:00:00]],
          starts_on: seed.today
        },
        seed.admin
      )

    skipped = %{
      {4, ~T[17:30:00]} => "A storm: the evening feed was given early",
      {11, ~T[07:00:00]} => "The feed came late, and the next shift fed",
      {19, ~T[17:30:00]} => "Nobody was on for the evening"
    }

    late = MapSet.new([{8, ~T[07:00:00]}, {15, ~T[17:30:00]}])

    users = [seed.members.administrator, seed.members.member]

    feed_tasks =
      for days <- 28..1//-1, time <- [~T[07:00:00], ~T[17:30:00]] do
        past_task!(
          seed,
          feeds,
          days,
          time,
          skipped[{days, time}],
          MapSet.member?(late, {days, time}),
          Enum.at(users, rem(days, 2))
        )
      end

    mondays =
      for days <- 28..1//-1,
          Date.day_of_week(Date.add(seed.today, -days)) == 1,
          do: days

    clean_tasks =
      for days <- mondays do
        task = past_task!(seed, clean, days, ~T[09:00:00], nil, false, seed.members.member)

        Ash.Seed.seed!(
          Tasks.TaskSubject,
          %{task_id: task.id, resident_id: residents["Clover"].id},
          tenant: seed.organisation
        )

        task
      end

    %{feeds: feeds, clean: clean, tasks: feed_tasks ++ clean_tasks}
  end

  defp past_task!(seed, routine, days, time, skip_reason, late?, user) do
    due_at = Accounts.local_instant(seed.organisation, Date.add(seed.today, -days), time)
    after_minutes = if late?, do: 5 * 60, else: 20

    Ash.Seed.seed!(
      Tasks.Task,
      %{
        title: routine.title,
        kind_id: routine.kind_id,
        due_at: due_at,
        routine_id: routine.id,
        state: if(skip_reason, do: :skipped, else: :done),
        skip_reason: skip_reason,
        finished_at: DateTime.add(due_at, after_minutes, :minute),
        finished_by_id: user.id
      },
      tenant: seed.organisation
    )
  end

  # Two bales of hay a week from the barn since the first lot came, and a
  # second lot 20 days ago. It ends below its reorder level of 10.
  # The first movement of a lot is written now (`Inventory.Changes.FirstStock`),
  # so each later movement is written now too, with the instant when it
  # happened: the stock as of a past instant would have no lot yet.
  defp hay!(seed, hay) do
    second =
      Inventory.receive_stock!(
        %{
          lot_id: hay.lot.id,
          location_id: hay.location.id,
          quantity: 6,
          happened_at:
            Accounts.local_instant(seed.organisation, Date.add(seed.today, -20), ~T[10:00:00])
        },
        seed.admin
      )

    uses =
      for days <- [56, 52, 49, 45, 42, 38, 35, 31, 28, 24, 21, 17, 14, 10] do
        instant =
          Accounts.local_instant(seed.organisation, Date.add(seed.today, -days), ~T[07:15:00])

        Inventory.use_stock!(
          %{lot_id: hay.lot.id, location_id: hay.location.id, quantity: 1, happened_at: instant},
          seed.admin
        )
      end

    %{received: second, uses: uses}
  end

  # Four expenses with GST: two approved, one submitted, one declined
  # (ADR 0082, ADR 0089). No receipt.
  defp expenses!(seed) do
    Accounts.set_organisation_tax_name!(seed.organisation, "GST",
      actor: seed.members.administrator
    )

    categories = seed.values.expense_category
    on = &Date.add(seed.today, -&1)

    vet =
      Expenses.record_expense!(
        %{
          paid_by: :organisation,
          amount: "186.00",
          tax: "16.91",
          incurred_on: on.(25),
          payee: "Northside Vet Clinic",
          description: "Consult and eye drops for Willow",
          category_id: categories["Vet care"]
        },
        seed.admin
      )

    feed =
      Expenses.record_expense!(
        %{
          paid_by: :organisation,
          amount: "264.00",
          tax: "24.00",
          incurred_on: on.(20),
          payee: "Valley Produce",
          description: "Six bales of lucerne hay",
          category_id: categories["Feed"]
        },
        seed.admin
      )

    member = [actor: seed.members.member, tenant: seed.organisation]

    submitted =
      Expenses.submit_expense!(
        %{
          paid_by: :member,
          amount: "38.50",
          tax: "3.50",
          incurred_on: on.(3),
          payee: "Corner Hardware",
          description: "A new latch for the goat pen",
          category_id: categories["Supplies"]
        },
        member
      )

    declined =
      Expenses.submit_expense!(
        %{
          paid_by: :member,
          amount: "22.00",
          tax: "2.00",
          incurred_on: on.(12),
          payee: "Pet Barn",
          description: "Cat toys",
          category_id: categories["Supplies"]
        },
        member
      )
      |> Expenses.decline_expense!("The refuge has toys from the last appeal.", seed.admin)

    %{vet: vet, feed: feed, submitted: submitted, declined: declined}
  end

  # Two comments on the newest weight of Biscuit (ADR 0106).
  defp comments!(seed, entry) do
    member = [actor: seed.members.member, tenant: seed.organisation]

    {:ok, first} =
      Comments.write(
        {:journal_entry, entry.id},
        %{body: "She has put on 2 kg in a month. Is that too fast?", told_ids: []},
        member
      )

    {:ok, second} =
      Comments.write(
        {:journal_entry, entry.id},
        %{body: "It is fine for her age. The vet looks at her next week.", told_ids: []},
        seed.admin
      )

    [first, second]
  end

  defp at(seed, days, hour), do: seed.at.(days, Time.new!(hour, 0, 0))
end
