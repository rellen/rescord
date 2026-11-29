defmodule RescordWeb.DraftPagesTest do
  @moduledoc """
  Holds the events of the drafts on a page (issue 48, `RescordWeb.Drafts`):
  a form keeps what a person typed, and an event that names an assign that
  is not a form, a name the page does not have, or too many drafts changes
  nothing. The tests find what a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest, only: [render: 1, render_hook: 3]

  import Rescord.AccountsFixtures

  alias Rescord.Inventory

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    options = [actor: administrator, tenant: organisation]
    {:ok, supplier} = Inventory.add_supplier(%{name: "Hay Barn"}, options)

    {:ok,
     administrator: administrator,
     supplier: supplier,
     suppliers: ~p"/o/#{organisation.short_name}/inventory/suppliers"}
  end

  defp open(context),
    do: build_conn() |> sign_in(context.administrator) |> visit(context.suppliers)

  test "a form of an assign keeps the words of its change event", context do
    context
    |> open()
    |> unwrap(fn view ->
      render_hook(view, "draft:@form", %{
        "supplier" => %{"name" => "Seed Shed", "note" => "Shut on Mondays"},
        "_target" => ["supplier", "note"]
      })

      render(view)
    end)
    |> then(fn session ->
      assert value(session, main() |> field("Name")) == "Seed Shed"
      assert value(session, main() |> field("Note")) == "Shut on Mondays"
      session
    end)
  end

  test "a form keyed by its id keeps the words of its change event", context do
    id = "change-#{context.supplier.id}"

    context
    |> open()
    |> unwrap(fn view ->
      render_hook(view, "draft:" <> id, %{"change" => %{"name" => "Hay Barn and Feed"}})
      render(view)
    end)
    |> then(fn session ->
      assert value(session, main() |> field("Name of Hay Barn")) == "Hay Barn and Feed"

      session
    end)
  end

  test "an event for an assign that is not a form, or that the page lacks, changes nothing",
       context do
    session = open(context)

    for event <- ["draft:@current_user", "draft:@organisation", "draft:@no_such_form", "draft:@"] do
      session
      |> unwrap(fn view ->
        render_hook(view, event, %{"name" => "Mallory", "email" => "mallory@example.org"})
        render(view)
      end)
      |> assert_has(main() |> heading(level: 1), text: "Suppliers")
      |> refute_has(main(), text: "Mallory")
    end
  end

  test "an id that is too long, or a draft past the most, is not kept", context do
    session = open(context)

    session
    |> unwrap(fn view ->
      render_hook(view, "draft:" <> String.duplicate("x", 201), %{"a" => "b"})

      for n <- 1..60, do: render_hook(view, "draft:form-#{n}", %{"a" => "b"})

      render_hook(view, "draft:change-#{context.supplier.id}", %{
        "change" => %{"name" => "Past the most"}
      })

      render(view)
    end)
    |> then(fn session ->
      assert value(session, main() |> field("Name of Hay Barn")) == "Hay Barn"
      session
    end)
    |> assert_has(main() |> heading(level: 1), text: "Suppliers")
  end
end
