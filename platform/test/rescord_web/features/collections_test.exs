defmodule RescordWeb.Features.CollectionsTest do
  @moduledoc """
  Uses the controls of a collection of Cinder in a real browser, with the
  keyboard, and reads what they say to a screen reader (ADR 0017 and
  ADR 0087).

  `RescordWeb.CinderTest` holds the selectors of `cinder_tables.ts` to the
  markup of Cinder. This test holds what only a browser shows: that the
  button of a choice filter follows its list, that the arrow keys keep the
  list open and the focus in it, that Enter and Escape give the focus back
  to the button, and that the status region says a new result.

  The test creates an organisation, so it does not run beside others (see
  `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.FeatureCase, async: false
  use RescordWeb.Roles, browser: true

  import Rescord.ResidentsFixtures

  @button "#residents-filter-sex-button"
  @list "#residents-filter-sex-options"

  defp residents, do: main() |> table("Residents")
  defp pages, do: main() |> navigation("Pages")

  # The rows of the residents, below the row of the headings.
  defp rows(session, count),
    do: within(session, residents(), &assert_has(&1, "tbody tr", count: count))

  # Where the focus is: the id of the element, or the value of a choice.
  @focus """
  (() => {
    const active = document.activeElement;
    return active.id || active.value || active.tagName;
  })()
  """

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_member, user} = member!(organisation, :member, root)
    lists = lists!(organisation, root)
    options = [actor: root, tenant: organisation]

    # More residents than one page holds, and one female among them.
    for number <- 1..26, do: resident!(lists, options, %{name: "Resident #{number}"})
    resident!(lists, options, %{name: "Clover", sex: :female})

    # The email of the invitation is not what the test looks at.
    flush_emails()

    {:ok, page: "/o/#{organisation.short_name}/residents", address: to_string(user.email)}
  end

  test "a choice filter says its state and its choice, and works from the keyboard",
       %{conn: session, page: page, address: address} do
    session =
      session
      |> sign_in_with_link(address)
      |> visit(page)
      |> assert_connected()
      |> rows(25)

    # The button says the filter, the choice, and that its list is closed.
    session
    |> assert_has(
      ~s|#{@button}[aria-expanded="false"][aria-controls="#{String.trim_leading(@list, "#")}"]|
    )
    |> assert_has(main() |> button("Sex: Any sex"))

    # Enter opens the list, and the button says so. The list is a group
    # of radio buttons with the name of the filter.
    session
    |> press(@button, "Enter")
    |> assert_has(~s|#{@button}[aria-expanded="true"]|)
    |> assert_has(~s|#{@list}[role="radiogroup"][aria-label="Sex"]|)

    # An arrow key chooses the next choice. The rows follow, the list stays
    # open, and the focus stays on the choice.
    session
    |> press("#{@list} input:checked", "ArrowDown")
    |> assert_has(~s|#{@button}[aria-label="Sex: Female"][aria-expanded="true"]|)
    |> rows(1)
    # The name of a row starts with its box, "Choose Clover" (ADR 0137).
    |> assert_has(residents() |> row(~r/^Choose Clover\b/))
    |> evaluate(@focus, fn focus -> assert focus == "female" end)

    # The status region says the new result.
    assert_has(session, "[data-cinder-status][role=status]", text: "1 result")

    # Enter closes the list, and the focus goes to the button.
    session
    |> press("#{@list} input:checked", "Enter")
    |> assert_has(~s|#{@button}[aria-expanded="false"]|)
    |> evaluate(@focus, fn focus -> assert "#" <> focus == @button end)

    # Escape closes it too.
    session
    |> press(@button, "Enter")
    |> assert_has(~s|#{@button}[aria-expanded="true"]|)
    |> press("#{@list} input:checked", "Escape")
    |> assert_has(~s|#{@button}[aria-expanded="false"]|)
    |> evaluate(@focus, fn focus -> assert "#" <> focus == @button end)

    # The button that clears the filter says which filter, and the one that
    # clears the search says no word twice.
    session
    |> assert_has(main() |> button("Clear filter: Sex"))
    |> fill_in("Search", with: "Clo")
    |> assert_has(main() |> button("Clear search"))
  end

  test "a choice with the mouse closes the list and gives the focus to the button",
       %{conn: session, page: page, address: address} do
    session
    |> sign_in_with_link(address)
    |> visit(page)
    |> assert_connected()
    |> rows(25)
    |> click(@button)
    |> assert_has(~s|#{@button}[aria-expanded="true"]|)
    |> click("#{@list} label", "Female")
    |> assert_has(~s|#{@button}[aria-label="Sex: Female"][aria-expanded="false"]|)
    |> rows(1)
    |> evaluate(@focus, fn focus -> assert "#" <> focus == @button end)
  end

  @tag browser_context_opts: [viewport: %{width: 360, height: 780}, has_touch: true]
  test "a phone shows the search, and a button that opens the other filters",
       %{conn: session, page: page, address: address} do
    toggle = ~s|button[aria-controls="residents-more-filters"]|

    session
    |> sign_in_with_link(address)
    |> visit(page)
    |> assert_connected()
    |> assert_has(~s|#{toggle}[aria-expanded="false"]|, text: "Filters")
    |> refute_has(@button)
    |> click(toggle)
    |> assert_has(~s|#{toggle}[aria-expanded="true"]|)
    # Two short filters share a line.
    |> evaluate(
      """
      (() => {
        const top = (id) => document.getElementById(id).getBoundingClientRect().top;
        return top("residents-filter-sex-button") === top("residents-filter-status-button");
      })()
      """,
      fn same_line -> assert same_line end
    )
    |> click(@button)
    |> click("#{@list} label", "Female")
    |> rows(1)
    # The part stays open after the patch, and the button counts the filter.
    |> assert_has(~s|#{toggle}[aria-expanded="true"]|, text: "(1)")
    |> assert_has(main() |> button("Clear filters"))
    # A closed part still says that a filter is on, and can clear it.
    |> click(toggle)
    |> refute_has(@button)
    |> assert_has(~s|#{toggle}[aria-expanded="false"]|, text: "(1)")
    |> click(main() |> button("Clear filters"))
    |> rows(25)
  end

  # The smallest common tablet.
  @tag browser_context_opts: [viewport: %{width: 744, height: 1133}, has_touch: true]
  test "a tablet shows the search and the three filters in one row",
       %{conn: session, page: page, address: address} do
    session
    |> sign_in_with_link(address)
    |> visit(page)
    |> assert_connected()
    |> assert_has(main() |> button("Species: Any species"))
    |> evaluate(
      """
      [...document.querySelectorAll('#residents-filters [data-key="filter_input_wrapper_class"]')]
        .map(field => Math.round(field.getBoundingClientRect().top))
      """,
      fn tops ->
        assert length(tops) == 4
        assert tops |> Enum.uniq() |> length() == 1
      end
    )
  end

  # How high the block of the search and the filters is.
  @height ~S|Math.round(document.querySelector('[data-key="filter_container_class"]').getBoundingClientRect().height)|

  for {device, width} <- [{"desktop", 1280}, {"tablet", 768}, {"phone", 360}] do
    @tag browser_context_opts: [viewport: %{width: width, height: 800}]
    test "a filter that is on makes the block no taller on a #{device}",
         %{conn: session, page: page, address: address} do
      session = session |> sign_in_with_link(address) |> visit(page) |> assert_connected()
      me = self()
      evaluate(session, @height, &send(me, {:height, &1}))
      assert_received {:height, height}

      session
      |> visit("#{page}?sex=female&search=Resident")
      |> assert_connected()
      |> assert_has(main() |> button("Clear filters"))
      |> evaluate(@height, fn now -> assert now == height end)
      # It clears the filters, and keeps the search.
      |> click(main() |> button("Clear filters"))
      |> rows(25)
      |> assert_has(main() |> button("Clear search"))
    end
  end

  # The tops of the parts that the selector names, each one once.
  defp tops(selector) do
    """
    [...new Set([...document.querySelectorAll('#{selector}')]
      .map(part => Math.round(part.getBoundingClientRect().top)))]
    """
  end

  @tag browser_context_opts: [viewport: %{width: 1024, height: 768}]
  test "a small desktop shows the filters of the expenses in one row",
       %{conn: session, page: page, address: address} do
    session
    |> sign_in_with_link(address)
    |> visit(String.replace_suffix(page, "residents", "expenses"))
    |> assert_connected()
    |> assert_has(main() |> button("State: Any state"))
    |> evaluate(
      tops(~s|#expenses-filters [data-key="filter_input_wrapper_class"]|),
      fn tops -> assert length(tops) == 1 end
    )
  end

  @tag browser_context_opts: [viewport: %{width: 360, height: 780}, has_touch: true]
  test "a phone shows the two dates of a filter on one line",
       %{conn: session, page: page, address: address} do
    session
    |> sign_in_with_link(address)
    |> visit(String.replace_suffix(page, "residents", "expenses"))
    |> assert_connected()
    |> click_button("Filters")
    |> assert_has("#expenses-filters input[type=date]", count: 2)
    |> evaluate(tops("#expenses-filters input[type=date]"), fn tops ->
      assert length(tops) == 1
    end)
  end

  test "the table, the pages and the drawings say what they are",
       %{conn: session, page: page, address: address} do
    session =
      session
      |> sign_in_with_link(address)
      |> visit(page)
      |> assert_connected()
      |> rows(25)

    # The table has the name of the page, and the pages are a landmark.
    session
    |> assert_has(residents())
    |> within(pages(), &assert_has(&1, ~s([aria-current="page"]), text: "1"))
    |> assert_has(pages() |> button("Next page"))
    |> assert_has(~s|button[aria-label="Show 25 per page"][aria-expanded="false"]|)

    # Nothing is said for the first result of the page.
    session
    |> evaluate(
      ~s|document.querySelector("[data-cinder-status]")?.textContent ?? ""|,
      fn said -> assert said == "" end
    )

    # The next page: the marks are there again, and the region says it.
    session
    |> click(~s|button[title="Next page"]|)
    |> rows(2)
    |> within(pages(), &assert_has(&1, ~s([aria-current="page"]), text: "2"))
    |> assert_has("[data-cinder-status][role=status]", text: "Page 2 of 2")
    |> assert_has(residents())

    # No drawing of Cinder is left for a screen reader to read.
    session
    |> evaluate(
      ~s|document.querySelectorAll('[data-key="container_class"] svg:not([aria-hidden="true"])').length|,
      fn count -> assert count == 0 end
    )
  end
end
