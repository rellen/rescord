defmodule RescordWeb.Features.AccessibilityTest do
  @moduledoc """
  Holds each kind of page to the rules of accessibility, in a real browser
  (ADR 0090).

  A page test reads the markup that the server writes. It does not see the
  colours that the stylesheet gives, the names that the browser computes,
  what a script adds, or where the focus of the keyboard is. This test asks
  the browser, on the screen of a phone and on a wide screen, in the light
  and in the dark scheme:

    * no page breaks a rule of axe-core for WCAG 2.0, 2.1 and 2.2 at the
      levels A and AA, or one of its best practices;
    * each page has one `main`, one site header, one site footer, a skip
      link as the first stop of the Tab key, one `h1`, headings in order, a
      language, and a title of its own that ends with the name of the site;
    * a form with its errors, the open menu, the open filter of a list and
      a notice keep the rules;
    * with the text spacing of WCAG 1.4.12, no page is wider than a small
      phone;
    * the focus stays in the row of a button that a press replaces, goes
      to the heading of the list when the row leaves it, and goes to the
      heading of a new live page;
    * the menu of a phone closes when the Tab key leaves it.
    * a person weighs a group and marks chosen tasks done with the keyboard
      (issue 39).
    * the keyboard shortcuts work, stay out of a field, and stay off for a
      person who turned them off (issue 40).

  axe-core finds only a part of the problems of a page. A new kind of
  control still needs a person who uses it with the keyboard.

  `RescordWeb.PagesFixtures` makes the refuge and names its pages. Add a new
  page there. The test creates an organisation, so it does not run beside
  others (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.FeatureCase, async: false
  use RescordWeb.Roles, browser: true

  @moduletag :tmp_dir

  # The pages that a person with no session reads. The last one is the page
  # of an error.
  @open ~w(/ /sign-in /sign-in/sent /colophon /accessibility /no-such-page)

  @phone %{width: 360, height: 780}
  @small %{width: 320, height: 640}
  @wide %{width: 1280, height: 800}

  defp day, do: main() |> heading("Tasks of the day")
  defp record, do: main() |> details("Record a measurement")
  defp group_record, do: main() |> details("Record for the group")
  defp shortcuts, do: dialog("Keyboard shortcuts")

  defp focused(session, locator), do: within(session, locator, &assert_has(&1, ":scope:focus"))

  defp invalid(session, locator),
    do: within(session, locator, &assert_has(&1, ":scope[aria-invalid=true]"))

  setup %{tmp_dir: tmp_dir} do
    refuge =
      RescordWeb.PagesFixtures.refuge!(
        tmp_dir,
        "the.first.administrator@wattle-creek.example.org"
      )

    flush_emails()
    {:ok, refuge}
  end

  for {name, viewport, scheme} <- [
        {"a phone in the light scheme", @phone, :light},
        {"a small phone in the dark scheme", @small, :dark},
        {"a wide screen in the light scheme", @wide, :light},
        {"a wide screen in the dark scheme", @wide, :dark}
      ] do
    @tag browser_context_opts: [
           viewport: viewport,
           color_scheme: scheme,
           has_touch: viewport.width < 1000
         ]
    # A sweep of every page writes a trace too big to stop in the 2 seconds
    # of phoenix_test_playwright 0.19.0 (issue 52, H7); its failure names the
    # page and the rule.
    @tag trace: false
    @tag timeout: 300_000
    test "each page keeps the rules on #{name}", %{conn: session, pages: pages} = context do
      open = Enum.flat_map(@open, &problems(visit(session, &1), &1 <> ", with no session"))

      session =
        sign_in_as_administrator(
          session,
          context,
          "#{unquote(scheme)}.#{unquote(viewport.width)}"
        )

      signed_in = Enum.flat_map(pages, &problems(visit(session, &1), &1))

      assert open ++ signed_in == [], Enum.join(open ++ signed_in, "\n\n")
    end
  end

  for {name, viewport, scheme} <- [
        {"a phone in the light scheme", @phone, :light},
        {"a wide screen in the dark scheme", @wide, :dark}
      ] do
    @tag browser_context_opts: [
           viewport: viewport,
           color_scheme: scheme,
           has_touch: viewport.width < 1000
         ]
    test "the pages of a root user keep the rules on #{name}", %{conn: session} do
      address = "root.#{unquote(scheme)}.#{unquote(viewport.width)}@wattle-creek.example.org"
      root = root!(address)
      Rescord.UsageFixtures.usage!(root)
      # A result of each scope, so that the page of the checks has its tables.
      Rescord.Health.run_check(Rescord.Health.Checks.Clock)
      # A fault, so that the page of the faults has its table, and a page of one.
      fault = Rescord.FaultsFixtures.fault!("A page did not open")

      session = sign_in_with_link(session, address)

      found =
        Enum.flat_map(
          ~w(/root /root/ruby /root/usage /root/privacy /root/health /root/faults /root/push) ++
            ["/root/faults/#{fault.id}"],
          &problems(visit(session, &1), &1)
        )

      assert found == [], Enum.join(found, "\n\n")
    end
  end

  @tag browser_context_opts: [viewport: @phone, has_touch: true]
  test "a form with its errors, the open menu, an open filter, a notice and the shortcuts keep the rules",
       %{conn: session, home: home} = context do
    session = sign_in_as_administrator(session, context, "states")

    errors =
      session
      |> visit("#{home}/tools/dose")
      |> assert_connected()
      |> fill_in("Weight", with: "1,095")
      |> fill_in("Dose", with: "0.2", exact: true)
      |> click_button("Calculate")
      |> invalid(main() |> group("Body weight") |> field("Weight"))
      |> problems("a form with its errors")

    menu =
      session
      |> visit("#{home}/residents")
      |> assert_connected()
      |> click_button("Menu")
      |> problems("the open menu")

    # The choices of a filter of Cinder (ADR 0087).
    filter =
      session
      |> visit("#{home}/residents")
      |> assert_connected()
      # On a phone the button "Filters" opens them (ADR 0153).
      |> click_button("Filters")
      |> click("#residents-filter-sex-button")
      |> assert_has("#residents-filter-sex-button[aria-expanded=true]")
      |> problems("the open filter")

    notice =
      session
      |> visit("#{home}/settings")
      |> assert_connected()
      |> click_button("Save the days ahead")
      |> assert_has(status())
      |> problems("a notice")

    # The list of the keyboard shortcuts (issue 40).
    shortcuts =
      session
      |> visit("#{home}/tasks")
      |> assert_connected()
      |> click_button("Keyboard shortcuts")
      |> assert_has(shortcuts())
      |> problems("the list of the shortcuts")

    # A row chosen, with the bar of the chosen tasks (ADR 0137).
    chosen =
      session
      |> visit("#{home}/tasks")
      |> assert_connected()
      |> click("tbody input[data-key=selection_checkbox_class]:not([disabled])")
      |> assert_has(main() |> region("Chosen tasks"), text: "1 task chosen")
      |> problems("a row chosen")

    # A resident chosen, with the forms of the bar open.
    resident =
      session
      |> visit("#{home}/residents")
      |> assert_connected()
      |> click("input[aria-label='Choose Clover']")
      |> assert_has(main() |> region("Chosen residents"), text: "1 resident chosen")
      # The bar sticks to the foot of the screen. At the foot of the page it
      # stands below the list, so it lies over no row and no box.
      |> evaluate("window.scrollTo(0, document.documentElement.scrollHeight)")
      |> problems("a resident chosen")

    # My view, saved and open, with the line of the view (ADR 0137).
    view =
      session
      |> visit("#{home}/residents?sex=female")
      |> assert_connected()
      |> click("#saved-view > summary")
      |> click_button("Save this view")
      |> assert_has(main(), text: "This is your view.")
      |> click("#forget-view > summary")
      |> problems("a saved view")

    found = errors ++ menu ++ filter ++ notice ++ shortcuts ++ chosen ++ resident ++ view
    assert found == [], Enum.join(found, "\n\n")
  end

  @tag browser_context_opts: [viewport: @small]
  @tag trace: false
  @tag timeout: 300_000
  test "with the text spacing of WCAG 1.4.12, no page is wider than a small phone",
       %{conn: session, pages: pages} = context do
    session = sign_in_as_administrator(session, context, "spacing")

    wide =
      for page <- pages, reduce: [] do
        wide ->
          session
          |> visit(page)
          |> assert_has(main() |> heading(level: 1))
          |> evaluate(spaced(), fn
            0 -> :ok
            more -> send(self(), {:wide, "#{page} is #{more}px wider than the screen"})
          end)

          receive do
            {:wide, words} -> [words | wide]
          after
            0 -> wide
          end
      end

    assert wide == [], Enum.join(Enum.reverse(wide), "\n")
  end

  @tag browser_context_opts: [viewport: @phone]
  test "the focus stays in the row of a button that a press replaces",
       %{conn: session, home: home} = context do
    session
    |> sign_in_as_administrator(context, "focus.row")
    |> visit("#{home}/tasks")
    |> assert_connected()
    |> evaluate("""
    Array.from(document.querySelectorAll("tbody button"))
      .find((button) => button.innerText.trim() === "Done").focus()
    """)
    |> press("tbody button:focus", "Enter")
    |> focused(main() |> button(~r/^Open again the task /))
  end

  @tag browser_context_opts: [viewport: @phone]
  @long_hutch "The companions of the long hutch · Rescord"

  test "the focus goes to the heading of a new live page",
       %{conn: session, home: home} = context do
    session
    |> sign_in_as_administrator(context, "focus.page")
    |> visit("#{home}/groups")
    |> assert_connected()
    |> evaluate(~s|document.querySelector("main a[data-phx-link=redirect]").focus()|)
    |> press("main a:focus", "Enter")
    |> assert_has(main() |> heading(level: 1), text: "The companions of the long hutch")
    |> focused(main() |> heading(level: 1))
    |> evaluate(title_after_navigation(@long_hutch), fn title ->
      assert title == @long_hutch
    end)
  end

  # A task of an earlier day that is still open is in the list of today,
  # and leaves it when it is done. LiveView then puts the next task in its
  # row, so a second press would act on that task (ADR 0111).
  @tag browser_context_opts: [viewport: @phone]
  test "the focus goes to the heading of the list when the row of its button leaves it",
       %{conn: session, home: home, organisation: organisation, root: root} = context do
    yesterday = organisation |> Rescord.Accounts.today() |> Date.add(-1) |> Date.to_iso8601()
    {:ok, due_at} = Rescord.Accounts.local_instant(organisation, "#{yesterday}T09:00")

    Rescord.Tasks.plan_task!(%{title: "Clean the water bottles", due_at: due_at},
      actor: root,
      tenant: organisation
    )

    session
    |> sign_in_as_administrator(context, "focus.gone")
    |> visit("#{home}/tasks")
    |> assert_connected()
    |> evaluate("""
    document.querySelector("button[aria-label='Done with the task Clean the water bottles']").focus()
    """)
    |> press("tbody button:focus", "Enter")
    |> focused(day())
    |> refute_has("tbody button:focus")
  end

  # A person who weighs one resident after another opens the form, types,
  # and goes on with the next value (ADR 0111).
  @tag browser_context_opts: [viewport: @wide]
  test "a form that a person opens takes the focus, and Ctrl+Enter sends it from a note",
       %{conn: session, pages: pages} = context do
    measurements = Enum.find(pages, &(&1 =~ ~r{/residents/[^/]+/measurements$}))

    session
    |> sign_in_as_administrator(context, "focus.form")
    |> visit(measurements)
    |> assert_connected()
    |> evaluate(~s|document.querySelector("#record > summary").focus()|)
    |> press("#record > summary", "Enter")
    |> focused(record() |> field("What was measured"))
    |> select("What was measured", option: "Weight")
    |> fill_in("Value", with: "1110")
    |> fill_in("Note", with: "After breakfast")
    |> press("#measurement textarea", "Control+Enter")
    |> assert_has(status(), text: "The measurement is recorded.")
    |> focused(record() |> field("Value"))
  end

  # A number field dropped the comma, so "1,2" was 12 (ADR 0111). Now the
  # journal refuses it, and the field says so and has the focus.
  @tag browser_context_opts: [viewport: @phone]
  test "a refused form gives the focus to its first wrong field",
       %{conn: session, pages: pages} = context do
    measurements = Enum.find(pages, &(&1 =~ ~r{/residents/[^/]+/measurements$}))

    session
    |> sign_in_as_administrator(context, "focus.problem")
    |> visit(measurements)
    |> assert_connected()
    |> evaluate(~s|document.querySelector("#record > summary").click()|)
    |> select("What was measured", option: "Weight")
    |> fill_in("Value", with: "1,2")
    |> press("#measurement input[name='measurement[value]']", "Enter")
    |> focused(record() |> field("Value"))
    |> invalid(record() |> field("Value"))
    |> assert_has(record(), text: "Value is invalid")
  end

  # Weighing the members of a group (issue 39): the form opens on the first
  # value, Tab twice goes past the note to the next value, and Enter saves.
  # The keys are counted, as the assessment of ADR 0111 counted them.
  @tag browser_context_opts: [viewport: @wide]
  test "a person weighs a group with the keyboard, in few keys",
       %{conn: session, pages: pages} = context do
    path = Enum.find(pages, &(&1 =~ ~r{/groups/[^/]+/measurements$}))

    session =
      session
      |> sign_in_as_administrator(context, "focus.group")
      |> visit(path)
      |> assert_connected()
      |> evaluate(~s|document.querySelector("#record > summary").focus()|)
      |> press("#record > summary", "Enter")
      |> within(group_record(), &assert_has(&1, "input[data-start]:focus"))

    # The two companions of the long hutch.
    rows = 2

    session =
      evaluate(
        session,
        ~s|document.querySelectorAll("#group-measurement fieldset").length|,
        fn count ->
          assert count == rows
        end
      )

    keys =
      List.flatten([
        Enum.intersperse(List.duplicate(~w(9 0 0), rows), ~w(Tab Tab)),
        "Enter"
      ])

    session =
      Enum.reduce(keys, session, fn key, session -> press(session, ":focus", key) end)

    # The Enter on the summary, and the keys of the rows.
    assert 1 + length(keys) < 30

    session
    |> assert_has(status(), text: "Recorded 2 measurements.")
    |> within(group_record(), &assert_has(&1, "input[data-start]:focus"))
  end

  # Marking chosen tasks done (issue 39): each checkbox says which task it
  # chooses, the bar of the chosen tasks says how many (ADR 0137), and after
  # the press the focus goes to the heading of the list.
  @tag browser_context_opts: [viewport: @wide]
  test "a person chooses tasks with the keyboard and marks them done with one press",
       %{conn: session, home: home, organisation: organisation, root: root} = context do
    {:ok, due_at} =
      Rescord.Accounts.local_instant(
        organisation,
        "#{Date.to_iso8601(Rescord.Accounts.today(organisation))}T23:30"
      )

    for title <- ["Brush Clover", "Brush Sir Reginald"] do
      Rescord.Tasks.plan_task!(%{title: title, due_at: due_at}, actor: root, tenant: organisation)
    end

    session
    |> sign_in_as_administrator(context, "focus.chosen")
    |> visit("#{home}/tasks")
    |> assert_connected()
    |> assert_has(main() |> field("Choose all on this page"))
    |> evaluate(~s|document.querySelector("input[aria-label='Choose Brush Clover']").focus()|)
    |> press("input[aria-label='Choose Brush Clover']", "Space")
    |> evaluate(
      ~s|document.querySelector("input[aria-label='Choose Brush Sir Reginald']").focus()|
    )
    |> press(":focus", "Space")
    |> assert_has(main() |> region("Chosen tasks"), text: "2 tasks chosen")
    |> evaluate(
      ~s|document.querySelector("section[data-variant='chosen'] [phx-click=complete_chosen]").focus()|
    )
    |> press(":focus", "Enter")
    |> assert_has(status(), text: "Marked 2 tasks done.")
    |> focused(day())
  end

  # The shortcuts (issue 40): `n` opens the form of a new record, Escape
  # closes it, `g` then `r` goes to the residents, `/` goes to the search,
  # and `?` opens the list.
  @tag browser_context_opts: [viewport: @wide]
  test "the keyboard shortcuts open a form, close it, go to a page and open the list",
       %{conn: session, home: home} = context do
    session
    |> sign_in_as_administrator(context, "keys.on")
    |> visit("#{home}/tasks")
    |> assert_connected()
    |> press("body", "n")
    |> assert_has("details[open] form :focus")
    # A letter in a field is typed, and is no shortcut.
    |> press(":focus", "g")
    |> assert_has("details[open] form :focus")
    |> press(":focus", "Escape")
    |> assert_has("summary:focus", text: "New task")
    |> refute_has("summary:focus + form")
    |> press("body", "?")
    |> focused(shortcuts() |> button("Close"))
    |> press(":focus", "Escape")
    |> refute_has(shortcuts())
    # The browser opens and closes the dialog (`commandfor`, ADR 0145).
    |> press("body", "?")
    |> press(":focus", "Enter")
    |> refute_has(shortcuts())
    |> press("body", "g")
    |> press("body", "r")
    # The "g" in the field of the new task is a word not sent (issue 48).
    |> assert_has(dialog("Leave this page?"))
    |> click_button("Leave without sending it")
    |> assert_has(main() |> heading(level: 1), text: "Residents", exact: true)
    |> press("body", "/")
    |> assert_has("input[data-key=search_input_class]:focus")
  end

  @tag browser_context_opts: [viewport: @wide]
  test "the letter shortcuts do nothing for a person who turned them off",
       %{conn: session, home: home} = context do
    session = sign_in_as_administrator(session, context, "keys.off")
    user = Rescord.Accounts.user_by_email!("keys.off@wattle-creek.example.org", authorize?: false)
    {:ok, _off} = Rescord.Accounts.set_keyboard_shortcuts(user, false, actor: user)

    session
    |> visit("#{home}/tasks")
    |> assert_connected()
    |> assert_has("main[data-shortcuts=off]")
    |> press("body", "n")
    |> refute_has("details[open] form :focus")
    |> press("body", "?")
    |> refute_has(shortcuts())
  end

  @tag browser_context_opts: [viewport: @phone]
  test "the menu of a phone closes when the Tab key leaves it",
       %{conn: session, home: home} = context do
    session
    |> sign_in_as_administrator(context, "focus.menu")
    |> visit(home)
    |> assert_connected()
    |> evaluate(~s|document.querySelector("[popovertarget=site-menu]").focus()|)
    |> press("[popovertarget=site-menu]", "Enter")
    |> evaluate(~s|document.getElementById("site-menu").matches(":popover-open")|, fn open ->
      assert open
    end)
    |> evaluate("""
    Array.from(document.querySelectorAll("#site-menu :is(a[href], button)")).at(-1).focus()
    """)
    |> press("#site-menu :focus", "Tab")
    |> evaluate(~s|document.getElementById("site-menu").matches(":popover-open")|, fn open ->
      refute open
    end)
  end

  # LiveView can put the title of a new live page after its h1, so a read
  # of the title right after the h1 can find the title of the page before.
  # The script waits up to 5 seconds for the title, and gives the title
  # that the page has then.
  defp title_after_navigation(title) do
    """
    (async () => {
      for (let i = 0; document.title !== #{Jason.encode!(title)} && i < 100; i++) {
        await new Promise((done) => setTimeout(done, 50));
      }
      return document.title;
    })()
    """
  end

  # An address gets few sign-in links in a while (ADR 0020), so each test
  # signs in as an administrator of its own.
  defp sign_in_as_administrator(session, %{organisation: organisation, root: root}, name) do
    address = "#{name}@wattle-creek.example.org"
    member!(organisation, :administrator, root, address)
    flush_emails()
    sign_in_with_link(session, address)
  end

  # What the page that the session shows breaks, each in words that start
  # with the name of the page. An empty list is a page that keeps the rules.
  defp problems(session, name) do
    session = evaluate(session, A11yAudit.JS.axe_core() <> "; true")

    evaluate(session, audit(), fn result -> send(self(), {:audit, result}) end)

    receive do
      {:audit, %{"axe" => axe, "own" => own}} ->
        rules =
          try do
            axe |> A11yAudit.Results.from_json() |> A11yAudit.Assertions.assert_no_violations()
            []
          rescue
            error in ExUnit.AssertionError -> [error.message]
          end

        Enum.map(rules ++ own, &"#{name}: #{&1}")
    after
      0 -> raise "the browser gave no result for #{name}"
    end
  end

  # Waits for the socket of a live page, opens each closed part, runs
  # axe-core, and then our own checks of what axe-core does not ask.
  defp audit do
    """
    (async () => {
      const live = document.querySelector("[data-phx-main]");
      for (let i = 0; live && !live.classList.contains("phx-connected") && i < 100; i++) {
        await new Promise((done) => setTimeout(done, 50));
      }

      document.querySelectorAll("details").forEach((details) => { details.open = true; });
      await new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));

      const axeResult = await axe.run(document, {
        runOnly: {
          type: "tag",
          values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa", "best-practice"]
        },
        resultTypes: ["violations"]
      });

      const own = [];
      const count = (what, list, wanted) => {
        if (list.length !== wanted) own.push(`the page has ${list.length} ${what}, and not ${wanted}`);
      };
      const shown = (element) => element.getClientRects().length > 0;
      // A header or a footer of the page, and not of a part of it.
      const ofPage = (selector) => Array.from(document.querySelectorAll(selector))
        .filter((element) => !element.parentElement.closest("article, aside, main, nav, section"));

      count("main", Array.from(document.querySelectorAll("main")), 1);
      count("site header", ofPage("header"), 1);
      count("site footer", ofPage("footer"), 1);

      const first = document.querySelector("a[href], button, input, select, textarea, summary");
      if (!first || first.getAttribute("href") !== "#main" || !document.getElementById("main")) {
        own.push("the first stop of the Tab key is not a link to main");
      }

      const headings = Array.from(document.querySelectorAll("h1, h2, h3, h4, h5, h6"))
        .filter(shown).map((heading) => Number(heading.tagName[1]));
      count("h1", headings.filter((level) => level === 1), 1);
      headings.forEach((level, index) => {
        if (index > 0 && level > headings[index - 1] + 1) {
          own.push(`a heading of level ${level} follows one of level ${headings[index - 1]}`);
        }
      });

      const navs = Array.from(document.querySelectorAll("nav"));
      const names = navs.map((nav) => nav.getAttribute("aria-label") ||
        document.getElementById(nav.getAttribute("aria-labelledby"))?.innerText);
      if (names.some((name) => !name) || new Set(names).size !== names.length) {
        own.push(`the nav elements do not each have a name of their own: ${names.join(", ")}`);
      }

      if (!document.documentElement.lang) own.push("the document has no language");

      const title = document.title;
      if (!title.endsWith(" · Rescord") || title === "Rescord · Rescord") {
        own.push(`the title "${title}" is not a title of the page and the name of the site`);
      }

      return { axe: axeResult, own };
    })()
    """
  end

  # How many pixels the page is wider than the screen, with the text
  # spacing that WCAG 1.4.12 names and each closed part open.
  defp spaced do
    """
    (async () => {
      // A sheet of the script, not a <style> element: the policy of the page
      // refuses an inline style (ADR 0115).
      const sheet = new CSSStyleSheet();
      sheet.replaceSync(`* { line-height: 1.5 !important; letter-spacing: 0.12em !important;
        word-spacing: 0.16em !important; } p { margin-block-end: 2em !important; }`);
      document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
      if (getComputedStyle(document.body).letterSpacing === "normal") {
        throw new Error("the text spacing of WCAG 1.4.12 did not apply");
      }

      const live = document.querySelector("[data-phx-main]");
      for (let i = 0; live && !live.classList.contains("phx-connected") && i < 100; i++) {
        await new Promise((done) => setTimeout(done, 50));
      }

      document.querySelectorAll("details").forEach((details) => { details.open = true; });
      await new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));

      const root = document.documentElement;
      return Math.max(0, root.scrollWidth - root.clientWidth);
    })()
    """
  end
end
