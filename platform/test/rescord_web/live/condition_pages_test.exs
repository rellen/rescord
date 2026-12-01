defmodule RescordWeb.ConditionPagesTest do
  @moduledoc """
  Holds the pages of the conditions of a resident (ADR 0083): the section
  on the page of a resident, the form of a diagnosis, the filter of the
  journal with the card of a condition and what a member does with it, the
  button for a diagnosis from before, and the page Conditions with its
  counts. The tests find what a person finds (ADR 0107): the card of a
  condition is an article named by its condition.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest,
    only: [render_async: 1, render_change: 3, render_click: 3, render_submit: 3]

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Journal, Lists, Locations}

  doctest RescordWeb.ConditionComponents

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)

    {:ok, bumblefoot} =
      Lists.add_local_value(:condition, "Bumblefoot", actor: root, tenant: organisation)

    options = [actor: member, tenant: organisation]
    biscuit = resident!(lists, options)
    base = ~p"/o/#{organisation.short_name}/residents"

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     member: member,
     lists: lists,
     uri: lists.condition.respiratory_infection,
     bumblefoot: bumblefoot.id,
     options: options,
     today: Accounts.today(organisation),
     biscuit: biscuit,
     base: base,
     resident_path: "#{base}/#{biscuit.id}",
     path: "#{base}/#{biscuit.id}/journal",
     conditions_path: "#{base}/conditions",
     conn: sign_in(context.conn, member)}
  end

  defp diagnose!(context, condition_id, more \\ %{}) do
    %{kind: :diagnosis, condition_id: condition_id, resident_id: context.biscuit.id}
    |> Map.merge(more)
    |> Journal.write_entry!(context.options)
  end

  defp episodes(context, resident \\ nil) do
    {:ok, episodes} = Journal.episodes_of((resident || context.biscuit).id, context.options)
    episodes
  end

  # A member whose role has no power: the person reads, and changes nothing.
  defp reader!(context) do
    options = [actor: context.administrator, tenant: context.organisation]
    {:ok, role} = Accounts.define_role(%{name: "Reader", powers: []}, options)
    {membership, person} = member!(context.organisation, :member, context.administrator)
    {:ok, _member} = Accounts.set_member_role(membership, role.id, options)
    person
  end

  # The pages read with Cinder or after the first render.
  defp open(conn, path), do: conn |> visit(path) |> unwrap(&render_async/1)
  defp open_as(user, path), do: build_conn() |> sign_in(user) |> open(path)

  # The section of the page of a resident.
  defp conditions, do: main() |> region("Conditions")
  defp now, do: conditions() |> list("Conditions now")
  defp earlier, do: conditions() |> details(~r/earlier condition/)

  # The journal of a resident.
  defp new_entry, do: main() |> details("New journal entry")
  defp entry(name), do: main() |> region("Entries") |> article(name)
  defp choices, do: main() |> navigation("Conditions")
  defp card, do: main() |> article("Bumblefoot")

  defp iso(date), do: Date.to_iso8601(date)

  # The number of a row of a list of counts: the last word of the row.
  defp count(session, list, name) do
    text(session, list |> item(~r/^#{name}\b/)) |> String.split() |> List.last()
  end

  defp rows(session, list), do: length(all(session, list |> item(nil)))

  describe "the page of a resident" do
    test "says that no condition is recorded, with a link to record a diagnosis", context do
      session =
        context.conn
        |> open(context.resident_path)
        |> assert_has(conditions(), text: "No condition is recorded now.")

      assert href(session, conditions() |> link("Record a diagnosis")) ==
               "#{context.path}?new=diagnosis"

      assert href(session, conditions() |> link("Conditions of each resident")) ==
               context.conditions_path
    end

    test "shows what the resident has now, and what it had in a closed part", context do
      diagnose!(context, context.bumblefoot, %{
        onset_on: Date.add(context.today, -2),
        note: "Left hind foot."
      })

      diagnose!(context, context.uri, %{onset_on: Date.add(context.today, -30), chronic: true})
      [chronic, ongoing] = episodes(context) |> Enum.sort_by(& &1.started_on, Date)

      diagnose!(context, context.uri)
      {:ok, _resolved} = Journal.resolve_episode(chronic, %{}, context.options)

      session =
        context.conn
        |> open(context.resident_path)
        |> assert_has(now() |> item(~r/^Bumblefoot\b/), state: "info", text: "Ongoing")
        |> assert_has(now() |> item(~r/^Bumblefoot\b/), text: "2 days")
        |> assert_has(now() |> item(~r/^Bumblefoot\b/), text: "1 entry")
        |> refute_has(now(), text: "Respiratory infection")
        |> assert_has(conditions() |> details("1 earlier condition"))
        |> assert_has(
          earlier() |> list("Earlier conditions") |> item(~r/^Respiratory infection\b/),
          state: "ok",
          text: "Resolved"
        )
        |> assert_has(earlier() |> item(~r/^Respiratory infection\b/), text: "2 entries")

      assert href(session, now() |> link("Bumblefoot")) == "#{context.path}?episode=#{ongoing.id}"
    end

    test "has no link to record a diagnosis for a person who cannot write", context do
      diagnose!(context, context.bumblefoot, %{chronic: true})

      context
      |> reader!()
      |> open_as(context.resident_path)
      |> assert_has(now() |> item(~r/^Bumblefoot\b/), state: "info", text: "Chronic")
      |> refute_has(main() |> link("Record a diagnosis"))
    end
  end

  describe "the form of a diagnosis" do
    test "opens with the kind diagnosis from the link of the resident", context do
      session =
        context.conn
        |> open(context.path <> "?new=diagnosis")
        |> assert_has(new_entry() |> field("First day, if not the day of the entry"))
        |> assert_has(new_entry() |> field("Chronic: Biscuit keeps this condition"))

      assert open?(session, new_entry())
      assert value(session, new_entry() |> field("Kind")) == "Diagnosis"

      refute open?(open(context.conn, context.path), new_entry())
    end

    test "opens with another kind that the address names, and not with an unknown one",
         context do
      session = open(context.conn, context.path <> "?new=measurement")

      assert open?(session, new_entry())
      assert value(session, new_entry() |> field("Kind")) == "Measurement"

      refute open?(open(context.conn, context.path <> "?new=no-such-kind"), new_entry())
    end

    test "starts a condition with its first day and the mark for a chronic one", context do
      first = Date.add(context.today, -5)

      context.conn
      |> open(context.path <> "?new=diagnosis")
      |> within(new_entry(), fn form ->
        form
        |> select("Condition", option: "Bumblefoot")
        |> fill_in("First day, if not the day of the entry", with: iso(first))
        |> check("Chronic: Biscuit keeps this condition")
        |> fill_in("Note", with: "The vet saw it.")
      end)
      |> click(button("Write the entry"))
      |> unwrap(&render_async/1)
      |> assert_has(choices() |> link("Bumblefoot"))
      |> assert_has(entry(~r/^Diagnosis\b/) |> link("Bumblefoot"))

      assert [episode] = episodes(context)
      assert episode.started_on == first
      assert episode.chronic
    end

    test "says that a diagnosis joins the condition that the resident has now", context do
      diagnose!(context, context.bumblefoot)

      context.conn
      |> open(context.path <> "?new=diagnosis")
      |> refute_has(new_entry(), text: "This entry joins it.")
      |> within(new_entry(), &select(&1, "Condition", option: "Bumblefoot"))
      |> assert_has(new_entry(), text: "Biscuit has Bumblefoot since")
      |> assert_has(new_entry(), text: "This entry joins it.")
      |> refute_has(new_entry() |> field("First day, if not the day of the entry"))
      |> refute_has(new_entry() |> field("Chronic: Biscuit keeps this condition"))
      |> within(new_entry(), &select(&1, "Condition", option: "Respiratory infection"))
      |> refute_has(new_entry(), text: "This entry joins it.")
      |> assert_has(new_entry() |> field("First day, if not the day of the entry"))
    end

    test "says what is wrong with a first day after today", context do
      context.conn
      |> open(context.path <> "?new=diagnosis")
      |> within(new_entry(), fn form ->
        form
        |> select("Condition", option: "Bumblefoot")
        |> fill_in("First day, if not the day of the entry",
          with: context.today |> Date.add(1) |> iso()
        )
      end)
      |> click(button("Write the entry"))
      |> assert_has(main() |> alert(), text: "cannot be after today")

      assert episodes(context) == []
    end
  end

  describe "the journal of a resident with a condition" do
    setup context do
      diagnosis = diagnose!(context, context.bumblefoot, %{onset_on: Date.add(context.today, -4)})

      note =
        Journal.write_entry!(
          %{kind: :general, note: "Ate well.", resident_id: context.biscuit.id},
          context.options
        )

      [episode] = episodes(context)

      {:ok,
       diagnosis: diagnosis,
       note: note,
       episode: episode,
       filtered: "#{context.path}?episode=#{episode.id}"}
    end

    test "offers the conditions of the resident for a new entry", context do
      context.conn
      |> open(context.path)
      |> assert_has(new_entry() |> field("About the condition"), text: "Bumblefoot, since")
      |> within(new_entry(), fn form ->
        form
        |> select("Kind", option: "Examination")
        |> fill_in("What happened", with: "The sore is dry.")
        |> select("About the condition", option: "Bumblefoot, since", exact_option: false)
      end)
      |> click(button("Write the entry"))
      |> unwrap(&render_async/1)
      |> assert_has(entry(~r/^Examination\b/) |> link("Bumblefoot"))
      |> refute_has(entry(~r/^General\b/) |> link("Bumblefoot"))

      {:ok, entries} = Journal.entries(context.biscuit.id, context.options)
      written = Enum.find(entries, &(&1.note == "The sore is dry."))
      assert written.episode_id == context.episode.id
    end

    test "shows the entries about one condition, with its card", context do
      session =
        context.conn
        |> open(context.filtered)
        |> assert_has(main(), text: "The entries about Bumblefoot")
        |> assert_has(entry(~r/^Diagnosis\b/))
        |> refute_has(entry(~r/^General\b/))
        |> assert_has(card(), state: "info", text: "Ongoing")
        |> assert_has(card(), text: "4 days, and not over")

      assert attribute(session, choices() |> link("Bumblefoot"), "aria-current") == "true"
      assert attribute(session, choices() |> link("Each entry"), "aria-current") == nil

      # The form of a new entry has the condition of the page.
      assert value(session, new_entry() |> field("About the condition")) =~ "Bumblefoot, since"

      # The filter works with the medical history.
      context.conn
      |> open(context.filtered <> "&only=medical")
      |> assert_has(main(), text: "The entries about Bumblefoot")
      |> assert_has(entry(~r/^Diagnosis\b/))
    end

    test "shows each entry for a condition that is not of this resident", context do
      clover = resident!(context.lists, context.options, %{name: "Clover"})

      Journal.write_entry!(
        %{kind: :diagnosis, condition_id: context.uri, resident_id: clover.id},
        context.options
      )

      [other] = episodes(context, clover)

      for id <- [other.id, Ash.UUID.generate(), "not-an-id"] do
        context.conn
        |> open("#{context.path}?episode=#{id}")
        |> assert_has(main(), text: "Each entry, the newest first")
        |> refute_has(main() |> article("Respiratory infection"))
        |> refute_has(card())
        |> assert_has(entry(~r/^General\b/))
      end
    end

    test "marks the condition as resolved, opens it again and changes it", context do
      last = Date.add(context.today, -1)

      session =
        context.conn
        |> open(context.filtered)
        |> within(card() |> details("Mark as resolved"), fn form ->
          form |> fill_in("Last day", with: iso(last)) |> click_button("Mark as resolved")
        end)
        |> unwrap(&render_async/1)
        |> assert_has(card(), state: "ok", text: "Resolved")
        |> assert_has(card(), text: "4 days")
        |> refute_has(card() |> details("Mark as resolved"))

      assert [%{ended_on: ^last, state: :resolved}] = episodes(context)

      session =
        session
        |> within(card() |> details("Change this condition"), fn form ->
          form
          |> fill_in("First day", with: context.today |> Date.add(-9) |> iso())
          |> fill_in("Last day", with: iso(last))
          |> check("Chronic: the resident keeps this condition")
          |> fill_in("Note, such as the foot or the eye", with: "left hind foot")
          |> click_button("Save the change")
        end)
        |> unwrap(&render_async/1)
        |> assert_has(card(), text: "left hind foot")

      assert [%{chronic: true, note: "left hind foot"} = revised] = episodes(context)
      assert revised.started_on == Date.add(context.today, -9)

      session
      |> click(card() |> details("Open again") |> button("Open the condition again"))
      |> unwrap(&render_async/1)
      |> assert_has(card(), state: "info", text: "Chronic")
      |> assert_has(card() |> details("Mark as resolved"))

      assert [%{ended_on: nil}] = episodes(context)
    end

    test "says what is wrong with a last day before the first day", context do
      context.conn
      |> open(context.filtered)
      |> within(card() |> details("Mark as resolved"), fn form ->
        form
        |> fill_in("Last day", with: context.today |> Date.add(-10) |> iso())
        |> click_button("Mark as resolved")
      end)
      |> assert_has(main() |> alert(), text: "cannot be before the first day")

      assert [%{ended_on: nil}] = episodes(context)
    end

    test "is removed by an administrator, and its entries stay", context do
      context.conn
      |> open(context.filtered)
      |> refute_has(card() |> details("Remove this condition"))
      # The page of a member does not run the event either.
      |> unwrap(&render_click(&1, "remove_episode", %{}))
      |> assert_has(main() |> alert())

      assert [_episode] = episodes(context)

      context.administrator
      |> open_as(context.filtered)
      |> click(card() |> details("Remove this condition") |> button("Remove the condition"))
      |> unwrap(&render_async/1)
      |> assert_has(status(), text: "The condition is removed.")
      |> assert_has(entry(~r/^Diagnosis\b/))
      |> refute_has(entry(~r/^Diagnosis\b/) |> link("Bumblefoot"))

      assert episodes(context) == []
    end

    test "has no form for a person who cannot write, and the events change nothing", context do
      session =
        context
        |> reader!()
        |> open_as(context.filtered)
        |> assert_has(card())
        |> refute_has(new_entry())

      for part <- [
            "Mark as resolved",
            "Open again",
            "Change this condition",
            "Remove this condition"
          ] do
        refute_has(session, card() |> details(part))
      end

      session
      |> unwrap(&render_submit(&1, "resolve_episode", %{"episode" => %{"ended_on" => ""}}))
      |> unwrap(&render_submit(&1, "revise_episode", %{"episode" => %{"note" => "x"}}))
      |> unwrap(&render_click(&1, "reopen_episode", %{}))
      |> unwrap(&render_click(&1, "track", %{"entry_id" => context.diagnosis.id}))

      assert [%{ended_on: nil, note: nil}] = episodes(context)

      # An event with no map, and an event that the page does not know.
      session
      |> unwrap(&render_submit(&1, "resolve_episode", %{"episode" => "text"}))
      |> unwrap(&render_click(&1, "track", %{}))
      |> assert_has(card())
    end
  end

  describe "a diagnosis from before" do
    setup context do
      options = [actor: context.administrator, tenant: context.organisation]
      diagnosis = diagnose!(context, context.uri)
      [episode] = episodes(context)
      :ok = Journal.remove_episode(episode, options)
      {:ok, diagnosis: diagnosis}
    end

    test "starts its condition from the button", context do
      context.conn
      |> open(context.path)
      |> refute_has(choices())
      |> click(
        entry(~r/^Diagnosis\b/)
        |> details("Track this condition")
        |> button("Track this condition")
      )
      |> unwrap(&render_async/1)
      |> assert_has(choices() |> link("Respiratory infection"))
      |> refute_has(entry(~r/^Diagnosis\b/) |> details("Track this condition"))

      assert [episode] = episodes(context)
      assert episode.condition_id == context.uri
      assert episode.started_on == context.today
    end

    test "has no button for a person who cannot write", context do
      context
      |> reader!()
      |> open_as(context.path)
      |> assert_has(entry(~r/^Diagnosis\b/))
      |> refute_has(entry(~r/^Diagnosis\b/) |> details("Track this condition"))
    end
  end

  describe "the page Conditions" do
    setup context do
      clover = resident!(context.lists, context.options, %{name: "Clover", sex: :female})
      admin = [actor: context.administrator, tenant: context.organisation]
      shed = Locations.add_location!(%{name: "Shed B"}, admin)
      {:ok, _placement} = Locations.settle({:resident, context.biscuit.id}, shed.id, admin)

      diagnose!(context, context.bumblefoot, %{onset_on: Date.add(context.today, -3)})
      diagnose!(context, context.uri)

      Journal.write_entry!(
        %{kind: :diagnosis, condition_id: context.uri, resident_id: clover.id},
        context.options
      )

      {:ok, clover: clover, shed: shed}
    end

    defp now_part, do: main() |> region("Now")
    defp by_condition, do: now_part() |> list("By condition")
    defp by_location, do: now_part() |> list("By where the residents live now")
    defp started, do: main() |> region("New in each month")
    defp by_month, do: started() |> list("Conditions that started in each month")
    defp started_by_condition, do: started() |> list("The same conditions, by condition")
    defp each, do: main() |> region("Each condition")

    test "does not open for a user of another organisation, or with no sign-in", context do
      other = organisation!(context.root, "Other")
      {_, outsider} = member!(other, :administrator, context.root)

      build_conn() |> sign_in(outsider) |> visit(context.conditions_path) |> assert_path("/")
      build_conn() |> visit(context.conditions_path) |> assert_path("/")
    end

    test "has a link from the list of the residents", context do
      session = open(context.conn, context.base)
      assert href(session, main() |> link("Conditions")) == context.conditions_path
    end

    test "counts what the residents have now, by condition and by location", context do
      session =
        context.conn
        |> open(context.conditions_path)
        |> assert_has(now_part(), text: "2 residents in care have 3 ongoing conditions.")
        # A bar is a drawing that a screen reader does not read.
        |> within(by_condition(), &assert_has(&1, "li > data + svg[aria-hidden=true]"))

      assert count(session, by_condition(), "Respiratory infection") == "2"
      assert count(session, by_condition(), "Bumblefoot") == "1"
      assert count(session, by_location(), "Shed B") == "2"
      assert count(session, by_location(), "No location") == "1"

      assert href(session, by_location() |> link("Shed B")) ==
               "/o/#{context.organisation.short_name}/housing/#{context.shed.id}"
    end

    test "says so when no resident has a condition", context do
      for resident <- [context.biscuit, context.clover], episode <- episodes(context, resident) do
        {:ok, _resolved} = Journal.resolve_episode(episode, %{}, context.options)
      end

      context.conn
      |> open(context.conditions_path)
      |> assert_has(now_part(), text: "No resident in care has an ongoing condition.")
      |> refute_has(by_condition())
      |> refute_has(by_location())
    end

    test "counts the conditions that started in each month, for the time and the condition " <>
           "that the member chooses",
         context do
      session = open(context.conn, context.conditions_path)

      assert rows(session, by_month()) == 6
      assert count(session, started_by_condition(), "Respiratory infection") == "2"

      session = within(session, started(), &select(&1, "Time", option: "The last 12 months"))
      assert value(session, started() |> field("Time")) == "The last 12 months"
      assert rows(session, by_month()) == 12

      session =
        within(session, started(), fn form ->
          form
          |> select("Time", option: "The last 3 months")
          |> select("Condition", option: "Bumblefoot")
        end)
        |> refute_has(started_by_condition())

      assert rows(session, by_month()) == 3

      total =
        session
        |> names(by_month() |> item(nil))
        |> Enum.map(&(&1 |> String.split() |> List.last() |> String.to_integer()))
        |> Enum.sum()

      assert total == 1
    end

    test "reads only the values that it knows from the form", context do
      # A time that the form does not offer gives six months, and a condition
      # that is not in the list of the organisation gives each condition.
      session =
        context.conn
        |> open(context.conditions_path)
        |> unwrap(
          &render_change(&1, "count", %{
            "counts" => %{"months" => "9999", "condition_id" => Ash.UUID.generate()}
          })
        )
        |> assert_has(started_by_condition())

      assert rows(session, by_month()) == 6

      session =
        session
        |> unwrap(&render_change(&1, "count", %{"counts" => "text"}))
        |> unwrap(&render_change(&1, "count", %{}))
        |> unwrap(&render_click(&1, "no_such_event", %{}))

      assert rows(session, by_month()) == 6
    end

    test "lists each condition of each resident, with a link to its entries", context do
      [episode] = episodes(context, context.clover)

      session =
        context.conn
        |> open(context.conditions_path)
        |> assert_has(each() |> row(~r/^Clover\b/), text: "Respiratory infection")
        |> assert_has(each() |> row(~r/^Biscuit\b/), text: "Bumblefoot")
        |> assert_has(each() |> row(~r/^Biscuit\b/), text: "Not yet")

      assert href(session, each() |> link("Clover")) ==
               "#{context.base}/#{context.clover.id}/journal?episode=#{episode.id}"
    end

    test "reads as the person: a removed resident is in no count and no list", context do
      :ok =
        Rescord.Residents.remove_resident(context.clover,
          actor: context.administrator,
          tenant: context.organisation
        )

      context.conn
      |> open(context.conditions_path)
      |> assert_has(now_part(), text: "1 resident in care has 2 ongoing conditions.")
      |> refute_has(main(), text: "Clover")
    end
  end

  describe "how sure a diagnosis is (ADR 0131)" do
    test "the form asks suspected or confirmed, and offers ruled out for a condition now",
         context do
      diagnose!(context, context.bumblefoot)

      session =
        context.conn
        |> open(context.path <> "?new=diagnosis")
        |> within(new_entry(), &select(&1, "Condition", option: "Respiratory infection"))

      assert value(session, new_entry() |> field("How sure")) == "Confirmed"
      refute_has(session, new_entry() |> field("How sure"), text: "Ruled out")

      session
      |> within(new_entry(), &select(&1, "Condition", option: "Bumblefoot"))
      |> within(new_entry(), &select(&1, "How sure", option: "Ruled out"))
      |> assert_has(new_entry(), text: "This entry rules it out")
      |> within(new_entry(), &fill_in(&1, "Note", with: "Culture negative."))
      |> click(button("Write the entry"))
      |> unwrap(&render_async/1)

      assert [%{state: :ruled_out, ended_on: ended_on}] = episodes(context)
      assert ended_on == context.today
    end

    test "a suspected condition says so, and its card confirms it or rules it out", context do
      diagnose!(context, context.bumblefoot, %{certainty: :suspected})
      [episode] = episodes(context)
      filtered = "#{context.path}?episode=#{episode.id}"

      session =
        context.conn
        |> open(filtered)
        |> assert_has(card(), state: "info", text: "Suspected")
        |> assert_has(card() |> definition("How sure"), text: "Suspected")

      confirm = href(session, card() |> link("Confirm"))
      rule_out = href(session, card() |> link("Rule out"))
      assert confirm =~ "new=diagnosis"
      assert confirm =~ "certainty=confirmed"
      assert confirm =~ "condition=#{context.bumblefoot}"
      assert rule_out =~ "certainty=ruled_out"

      session =
        context.conn
        |> open(rule_out)
        |> assert_has(new_entry(), text: "This entry rules it out")

      assert value(session, new_entry() |> field("Condition")) == "Bumblefoot"
      assert value(session, new_entry() |> field("How sure")) == "Ruled out"

      session
      |> within(new_entry(), &fill_in(&1, "Note", with: "Culture negative."))
      |> click(button("Write the entry"))
      |> unwrap(&render_async/1)

      context.conn
      |> open(filtered)
      |> assert_has(card(), state: "none", text: "Ruled out")
      |> refute_has(card() |> details("Open again"))
      |> refute_has(card() |> link("Rule out"))
    end

    test "an address with a certainty or a condition that is not known starts as confirmed",
         context do
      session =
        context.conn
        |> open(
          context.path <> "?new=diagnosis&certainty=maybe&condition=#{Ecto.UUID.generate()}"
        )

      assert value(session, new_entry() |> field("How sure")) == "Confirmed"
      assert value(session, new_entry() |> field("Condition")) == "Choose"
    end

    test "the page Conditions counts no ruled-out condition, and filters on how sure", context do
      diagnose!(context, context.bumblefoot, %{certainty: :suspected})
      diagnose!(context, context.uri, %{certainty: :suspected})
      diagnose!(context, context.uri, %{certainty: :ruled_out})

      context.conn
      |> open(context.conditions_path)
      |> assert_has(main() |> region("Now"), text: "1 resident in care has 1 ongoing condition.")
      |> assert_has(main() |> region("Each condition") |> row(~r/Respiratory infection/),
        text: "Ruled out"
      )
      |> assert_has(main() |> region("Each condition") |> row(~r/Bumblefoot/), text: "Suspected")
    end
  end
end
