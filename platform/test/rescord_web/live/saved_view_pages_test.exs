defmodule RescordWeb.SavedViewPagesTest do
  @moduledoc """
  Holds the saved view of a list on its page (issue 49, ADR 0137):

    * a bare address opens with the member's view, and reads the list
      once, as the address of the view does;
    * an address with a filter, or with `view`, stays as it is;
    * a change on the page that leaves no filter adds `view=all`;
    * a member saves the view of the address and removes it;
    * the tasks keep the day, and a view never holds it.

  The tests find what a person finds (ADR 0107). Each test creates an
  organisation, so the tests do not run beside others (see
  `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest,
    only: [assert_patch: 1, element: 2, render_async: 1, render_change: 2]

  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures

  alias Rescord.{Accounts, Tasks}

  setup context do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)
    lists = lists!(organisation, root)
    options = [actor: member, tenant: organisation]

    {:ok,
     organisation: organisation,
     member: member,
     options: options,
     admin: [actor: administrator, tenant: organisation],
     clover: resident!(lists, options, %{name: "Clover", sex: :female}),
     basil: resident!(lists, options, %{name: "Basil", sex: :male}),
     residents: ~p"/o/#{organisation.short_name}/residents",
     tasks: ~p"/o/#{organisation.short_name}/tasks",
     conn: sign_in(context.conn, member)}
  end

  defp open(conn, path), do: conn |> visit(path) |> unwrap(&render_async/1)

  defp row_of(name), do: main() |> row(~r/^#{name}\b/)

  defp my_view, do: main() |> details("My view")

  # The reads of the residents that the page runs while `fun` runs.
  defp reads_of_residents(fun) do
    test = self()
    handler = "reads-#{System.unique_integer([:positive])}"

    :telemetry.attach(
      handler,
      [:ash, :residents, :read, :start],
      fn _event, _measure, metadata, _config ->
        if metadata.resource == Rescord.Residents.Resident, do: send(test, {:read, handler})
      end,
      nil
    )

    try do
      fun.()
    after
      :telemetry.detach(handler)
    end

    count(handler, 0)
  end

  defp count(handler, n) do
    receive do
      {:read, ^handler} -> count(handler, n + 1)
    after
      0 -> n
    end
  end

  describe "the residents" do
    test "a bare address opens with the view, and the list is read once", context do
      Accounts.save_view!(:residents, %{"sex" => "male"}, context.options)

      context.conn
      |> open(context.residents)
      |> assert_path(context.residents, query_params: %{"sex" => "male"})
      |> assert_has(row_of("Basil"))
      |> refute_has(row_of("Clover"))
      |> assert_has(main(), text: "This is your view.")
      |> assert_has(my_view(), text: "Sex: Male.")

      bare = reads_of_residents(fn -> open(context.conn, context.residents) end)
      direct = reads_of_residents(fn -> open(context.conn, context.residents <> "?sex=male") end)

      assert direct > 0
      assert bare == direct
    end

    test "an address with a filter, or with view, stays as it is", context do
      Accounts.save_view!(:residents, %{"sex" => "male"}, context.options)

      context.conn
      |> open(context.residents <> "?search=clo")
      |> assert_path(context.residents, query_params: %{"search" => "clo"})
      |> assert_has(row_of("Clover"))
      |> refute_has(main(), text: "This is your view.")

      context.conn
      |> open(context.residents <> "?view=all")
      |> assert_path(context.residents, query_params: %{"view" => "all"})
      |> assert_has(row_of("Clover"))
      |> assert_has(row_of("Basil"))
    end

    test "a member with no view gets the whole list at a bare address", context do
      context.conn
      |> open(context.residents)
      |> assert_path(context.residents)
      |> assert_has(row_of("Clover"))
      |> assert_has(row_of("Basil"))
      |> refute_has(my_view(), text: "Remove my view")
    end

    test "a filter cleared on the page gives the whole list", context do
      Accounts.save_view!(:residents, %{"sex" => "male"}, context.options)

      context.conn
      |> open(context.residents)
      |> unwrap(fn view ->
        view
        |> element("#residents-filter-form")
        |> render_change(%{"filters" => %{"sex" => ""}})

        # Cinder writes the sort of the query, a name of the collection, so
        # the address holds the list and needs no view=all.
        path = assert_patch(view)
        refute path =~ "sex="
        render_async(view)
      end)
      |> assert_has(row_of("Clover"))
      |> assert_has(row_of("Basil"))
      |> refute_has(main(), text: "This is your view.")
    end

    test "shows the whole list from the line of the view", context do
      Accounts.save_view!(:residents, %{"sex" => "male"}, context.options)

      context.conn
      |> open(context.residents)
      |> click(main() |> link("Show the whole list"))
      |> unwrap(&render_async/1)
      |> assert_path(context.residents, query_params: %{"view" => "all"})
      |> assert_has(row_of("Clover"))
    end

    test "a member saves the view of the address, and removes it", context do
      context.conn
      |> open(context.residents <> "?sex=female&page=1")
      |> within(my_view(), &click(&1, button("Save this view")))
      |> assert_has(status(), text: "The view is saved.")
      |> assert_has(my_view(), text: "Sex: Female.")
      |> assert_has(main(), text: "This is your view.")

      assert {:ok, %{params: %{"sex" => "female"}}} =
               Accounts.saved_view(:residents, context.options)

      # Another member keeps the whole list.
      assert {:ok, nil} = Accounts.saved_view(:residents, context.admin)

      context.conn
      |> open(context.residents)
      |> assert_path(context.residents, query_params: %{"sex" => "female"})
      |> within(my_view() |> details("Remove my view"), &click(&1, button("Remove my view")))
      |> assert_has(status(), text: "Your view is removed.")
      |> refute_has(main(), text: "This is your view.")

      assert {:ok, nil} = Accounts.saved_view(:residents, context.options)

      context.conn
      |> open(context.residents)
      |> assert_path(context.residents)
    end
  end

  describe "the tasks" do
    setup context do
      past = DateTime.add(DateTime.utc_now(), -60, :second)

      Tasks.plan_task!(
        %{title: "Hay for the goats", due_at: past, assignee_ids: [context.member.id]},
        context.options
      )

      Tasks.plan_task!(%{title: "Water the pens", due_at: past}, context.options)

      Accounts.save_view!(
        :tasks,
        %{"who" => "me", "priority" => "normal", "day" => "2026-01-01"},
        context.options
      )

      :ok
    end

    defp task_row(title), do: region("Tasks of the day") |> row(~r/^#{title}\b/)

    test "a bare address opens with the view, which holds no day", context do
      context.conn
      |> open(context.tasks)
      |> assert_path(context.tasks, query_params: %{"who" => "me", "priority" => "normal"})
      |> assert_has(task_row("Hay for the goats"))
      |> refute_has(task_row("Water the pens"))
      |> assert_has(main() |> details("My view"), text: "Who: Given to me. Priority: Normal.")
    end

    test "a filter cleared on the page adds view=all, so the whole list stays", context do
      context.conn
      |> open(context.tasks)
      |> unwrap(fn view ->
        view
        |> element("#tasks-filter-form")
        |> render_change(%{"filters" => %{"who" => "", "priority" => ""}})

        # Cinder writes the sort of the query, which a view of the tasks
        # does not keep: the tasks have no sort of a person.
        path = assert_patch(view)
        assert path =~ "view=all"
        refute path =~ "who="
        render_async(view)
      end)
      |> assert_has(task_row("Hay for the goats"))
      |> assert_has(task_row("Water the pens"))
      |> refute_has(main(), text: "This is your view.")
    end

    test "keeps the day of the address", context do
      tomorrow = context.organisation |> Accounts.today() |> Date.add(1) |> Date.to_iso8601()

      context.conn
      |> open(context.tasks <> "?day=" <> tomorrow)
      |> assert_path(context.tasks,
        query_params: %{"day" => tomorrow, "who" => "me", "priority" => "normal"}
      )
    end

    test "the status of a new task shows after the view applies", context do
      context.conn
      |> open(context.tasks <> "?view=all")
      |> within(main() |> details("New task"), fn session ->
        session
        |> fill_in("What to do", with: "Brush the ponies")
        |> click_button("Plan the task")
      end)
      |> unwrap(&render_async/1)
      |> assert_has(status(), text: "The task is added.")
    end
  end
end
