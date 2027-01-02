defmodule RescordWeb.Features.PhoneTest do
  @moduledoc """
  Holds the pages to the rules of a phone, in a real browser (ADR 0061).

  A page test reads the markup, and the markup does not say how wide a page
  is, how high a button is, or if a menu is open. This test gives the
  browser the screen of a phone, and asks the browser:

    * no page is wider than a screen of 320px, and nothing in a page
      scrolls sideways;
    * each thing that a finger presses is 44px high or more, and the text
      of each control is 16px or more;
    * the site menu is closed at first, opens from its button, says the
      part that the page is in, and closes on the Escape key;
    * a table is a list of cards: the buttons of a row are in view, and a
      cell says its column;
    * on a wide screen the menu is in the page, in two rows.

  `RescordWeb.PagesFixtures` makes the refuge and names its pages. Add a new
  page there.

  The test creates an organisation, so it does not run beside others (see
  `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.FeatureCase, async: false
  use RescordWeb.Roles, browser: true

  @address "an.administrator.with.a.long.address@wattle-creek-refuge.example.org"

  # The least screen that WCAG 1.4.10 asks for, and a common phone.
  @small [viewport: %{width: 320, height: 640}, has_touch: true]
  @phone [viewport: %{width: 360, height: 780}, has_touch: true]

  # The receipts of an expense are files of the store.
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    refuge = RescordWeb.PagesFixtures.refuge!(tmp_dir, @address)

    # The email of the invitation is not what the test looks at.
    flush_emails()

    {:ok, refuge}
  end

  # A sweep of every page writes a trace too big to stop in time (issue 52).
  @tag trace: false
  @tag browser_context_opts: @small
  test "no page is wider than a small phone, and each control is large enough",
       %{conn: session, pages: pages} do
    session = sign_in_with_link(session, @address)

    for page <- pages do
      session
      |> visit(page)
      |> assert_has(main() |> heading(level: 1))
      |> evaluate(problems(), fn problems ->
        assert problems == [], "#{page} on a phone: #{Enum.join(problems, "; ")}"
      end)
    end
  end

  @tag browser_context_opts: @small
  test "the pages of a root user fit a small phone", %{conn: session} do
    address = "a.root.user.with.a.long.address@wattle-creek-refuge.example.org"
    root = root!(address)

    provider =
      Rescord.RubyFixtures.provider!(root, %{name: "Anthropic, for the whole server"})

    Rescord.Ruby.ScriptedModel.script([{:error, %{status: 401}}])
    {:ok, _provider} = Rescord.Ruby.test_provider(provider, actor: root)

    Rescord.RubyFixtures.provider!(root, %{
      name: "The server in the feed shed",
      kind: :openai_compatible,
      model: "a-model-with-a-long-name-of-its-own:32b-instruct",
      base_url: "https://llm.a-long-name-of-a-server.example.org/v1"
    })

    Rescord.UsageFixtures.usage!(root)
    fault = Rescord.FaultsFixtures.fault!("A page with a long name did not open for a member")

    session = sign_in_with_link(session, address)

    pages = [
      "/root",
      "/root/ruby",
      "/root/usage",
      "/root/privacy",
      "/root/push",
      "/root/health",
      "/root/faults",
      "/root/faults/#{fault.id}",
      "/root/ruby/new",
      "/root/ruby/new?kind=openai_compatible",
      "/root/ruby/#{provider.id}"
    ]

    for page <- pages do
      session
      |> visit(page)
      |> assert_has(main() |> heading(level: 1))
      |> evaluate(problems(), fn problems ->
        assert problems == [], "#{page} on a phone: #{Enum.join(problems, "; ")}"
      end)
    end

    # The list is a card for each provider, and a cell says its column.
    session
    |> visit("/root/ruby")
    |> assert_connected()
    |> assert_has(main() |> region("Providers") |> row(~r/^Anthropic, for the whole server\b/),
      text: "Ends in -key"
    )
    |> evaluate(
      """
      (() => {
        const row = document.querySelector("#providers tbody tr");
        const cells = row.querySelectorAll("td");
        return cells[1].getBoundingClientRect().top >= cells[0].getBoundingClientRect().bottom;
      })()
      """,
      fn stacked -> assert stacked, "the cells of a provider are side by side" end
    )
  end

  @tag browser_context_opts: @small
  test "the settings of the assistant fit a small phone, where Ruby stands in each place",
       %{conn: session, home: home, root: root, organisation: organisation} do
    offer = fn values ->
      root
      |> Rescord.RubyFixtures.provider!(values)
      |> Rescord.Ruby.change_provider!(%{offered: true}, actor: root)
    end

    # The refuge has Ruby on for its own pages: this test starts from a
    # server that offers nothing.
    {:ok, _settings} =
      Rescord.Ruby.save_settings(%{enabled: false}, actor: root, tenant: organisation)

    for provider <- Rescord.Ruby.providers!(actor: root),
        do: Rescord.Ruby.change_provider!(provider, %{offered: false}, actor: root)

    # An address of its own: an address gets few sign-in links in a while.
    address = "another.administrator.with.a.long.address@wattle-creek-refuge.example.org"
    member!(organisation, :administrator, root, address)
    flush_emails()
    session = sign_in_with_link(session, address)

    fits = fn locator, opts ->
      session
      |> visit("#{home}/settings/ruby")
      |> assert_has(locator, opts)
      |> evaluate(problems(), fn problems ->
        assert problems == [],
               "the settings of Ruby with #{inspect(opts)}: #{Enum.join(problems, "; ")}"
      end)
    end

    where = main() |> region("Where the records go")
    place = "https://llm.a-long-name-of-a-server.example.org/v1"

    shed =
      offer.(%{
        name: "The server in the feed shed",
        kind: :openai_compatible,
        model: "a-model",
        base_url: place
      })

    # One provider, and Ruby off.
    fits.(where, text: "Records go to the model at the address")

    {:ok, _settings} =
      Rescord.Ruby.save_settings(
        %{enabled: true, provider_id: shed.id, agreed_to: "address:" <> place},
        actor: root,
        tenant: organisation
      )

    # Ruby on, with the day of the agreement.
    fits.(where, text: "agreed to this place on")

    Rescord.Ruby.change_provider!(
      shed,
      %{base_url: "https://another-long-name-of-a-server.example.org/v1"},
      actor: root
    )

    # The place changed: the words of it, and the button that agrees.
    where |> button("Agree, and turn Ruby on") |> fits.([])

    offer.(%{name: "Anthropic, for the whole server of the refuges"})

    # Two providers: a choice, each with its place.
    where
    |> group("The service of Ruby")
    |> field("Anthropic, for the whole server of the refuges")
    |> fits.([])
  end

  @tag browser_context_opts: @phone
  test "the site menu opens from the bar, marks the part of the page, and closes",
       %{conn: session, home: home} do
    session
    |> sign_in_with_link(@address)
    |> visit("#{home}/residents")
    |> assert_connected()
    # The bar is one line: the name of the site and the button.
    |> evaluate("document.querySelector('header').getBoundingClientRect().height", fn height ->
      assert height <= 60, "the site bar is #{height}px high on a phone"
    end)
    |> refute_menu_open()
    |> click_button("Menu")
    |> assert_menu_open()
    |> current("Residents")
    |> assert_has(site(), text: @address)
    # Each link of the open menu is in the screen, and as high as a finger.
    |> evaluate(
      """
      Array.from(document.querySelectorAll("#site-menu a")).filter((link) => {
        const box = link.getBoundingClientRect();
        return box.height < 43.5 || box.left < 0 || box.right > window.innerWidth;
      }).map((link) => link.innerText)
      """,
      fn links -> assert links == [], "links of the menu that a finger misses" end
    )
    # The parts are in groups, each under its name, with its links side by
    # side, and no button More (ADR 0148).
    |> evaluate(
      """
      (() => {
        const box = (element) => element.getBoundingClientRect();
        const link = (words) => box(Array.from(document.querySelectorAll("#site-menu a"))
          .find((a) => a.innerText.trim() === words));
        const name = box(document.querySelector("#menu-animals"));
        return {
          beside: link("Residents").top === link("Groups").top,
          above: name.bottom <= link("Residents").top,
          settings: link("Settings").height,
          more: box(document.querySelector("[popovertarget=site-more]")).height
        };
      })()
      """,
      fn menu ->
        assert menu["beside"], "Residents and Groups are not side by side"
        assert menu["above"], "the name of a group is not above its links"
        assert menu["settings"] > 0, "the parts of the organisation do not show"
        assert menu["more"] == 0, "the button More shows on a phone"
      end
    )
    |> press("body", "Escape")
    |> refute_menu_open()
    # The bar stays at the top of the screen when the page scrolls.
    |> evaluate(
      """
      (async () => {
        document.querySelector("main").style.minHeight = "3000px";
        window.scrollTo(0, 1500);
        await new Promise((done) => requestAnimationFrame(done));
        return document.querySelector("header").getBoundingClientRect().top;
      })()
      """,
      fn top -> assert top == 0, "the site bar scrolled away" end
    )
    # A link of the menu goes to its page.
    |> click_button("Menu")
    |> click(site() |> link("Tasks"))
    |> assert_has(main() |> heading(level: 1), text: "Tasks", exact: true)
    |> assert_connected()
    # The menu of the new page is closed, and marks the new part.
    |> refute_menu_open()
    |> evaluate(
      "document.querySelector('#site-menu a[aria-current]').innerText.trim()",
      fn part ->
        assert part == "Tasks"
      end
    )
  end

  @tag browser_context_opts: @phone
  test "a table is a list of cards on a phone", %{conn: session, home: home} do
    session
    |> sign_in_with_link(@address)
    |> visit("#{home}/tasks")
    |> assert_connected()
    # The first cell is the checkbox that chooses the task (ADR 0127), and
    # the title is beside it.
    |> assert_has("tbody td:first-child input[type=checkbox]")
    |> assert_has("tbody td:nth-child(2)", text: "Give Sir Reginald his evening medication")
    |> evaluate(
      """
      (() => {
        const row = document.querySelector("tbody tr");
        const done = Array.from(row.querySelectorAll("button"))
          .find((button) => button.innerText.trim() === "Done").getBoundingClientRect();
        const label = getComputedStyle(row.querySelector("[data-label=Who]"), "::before");
        return {
          // The button of the last column is in the screen.
          in_view: done.left >= 0 && done.right <= window.innerWidth,
          // Each cell is a line of the card, below the cell before it.
          stacked: row.querySelector("td:nth-child(3)").getBoundingClientRect().top >=
            row.querySelector("td:nth-child(2)").getBoundingClientRect().bottom,
          // The checkbox is on the line of the title.
          beside: row.querySelector("td:nth-child(1)").getBoundingClientRect().top <
            row.querySelector("td:nth-child(2)").getBoundingClientRect().bottom,
          // The header row is the line of the box that chooses each row of
          // the page (ADR 0137), which says so.
          header: document.querySelector("thead").getBoundingClientRect().height,
          all: getComputedStyle(document.querySelector("thead th:first-child"), "::after").content,
          // What a finger presses to choose a row is 44px square.
          box: Math.min(...["width", "height"].map((side) =>
            row.querySelector("td:nth-child(1) input").getBoundingClientRect()[side])),
          label: label.content
        };
      })()
      """,
      fn card ->
        assert card["in_view"], "the button Done is outside the screen"
        assert card["stacked"], "the cells of a task are side by side"
        assert card["beside"], "the checkbox of a task is not beside its title"
        assert card["header"] >= 43.5, "the line of Choose all is #{card["header"]}px high"
        assert card["all"] =~ "Choose all on this page"
        assert card["box"] >= 43.5, "the box that chooses a task is #{card["box"]}px"
        assert card["label"] =~ "Who"
      end
    )
    # The sort of a table of Cinder is in its header, so that header stays.
    |> visit("#{home}/residents")
    |> assert_connected()
    |> assert_has("[data-key=th_class] [phx-click]", text: "Name")
    |> evaluate(
      "document.querySelector('[data-key=th_class] [phx-click]').getBoundingClientRect().height",
      fn height -> assert height >= 43.5, "the sort control is #{height}px high" end
    )
  end

  # The bar of the chosen rows (ADR 0137) on the least screen.
  @tag browser_context_opts: @small
  test "the bar of chosen tasks fits a small phone, under the flash and after the last row",
       %{conn: session, home: home, organisation: organisation, root: root} do
    {:ok, due_at} =
      Rescord.Accounts.local_instant(
        organisation,
        "#{Date.to_iso8601(Rescord.Accounts.today(organisation))}T23:00"
      )

    for pen <- 1..8 do
      Rescord.Tasks.plan_task!(%{title: "Muck out pen #{pen}", due_at: due_at},
        actor: root,
        tenant: organisation
      )
    end

    session
    |> sign_in_with_link(@address)
    |> visit("#{home}/tasks")
    |> assert_connected()
    |> click("input[aria-label='Choose Muck out pen 1']")
    |> click("input[aria-label='Choose Muck out pen 2']")
    |> assert_has(main() |> region("Chosen tasks"), text: "2 tasks chosen")
    # A press on one row while the bar shows: its status shows too.
    |> click(main() |> button("Take the task Muck out pen 3"))
    |> assert_has(status(), text: "The task Muck out pen 3 is yours.")
    |> assert_has(main() |> region("Chosen tasks"), text: "2 tasks chosen")
    |> evaluate(
      """
      (() => {
        const root = document.documentElement;
        const box = (selector) => document.querySelector(selector).getBoundingClientRect();
        const bar = box("section[data-variant='chosen']");
        const flash = box("[data-flash]");
        const pressed = Array.from(document.querySelectorAll("section[data-variant='chosen'] button"))
          .map((button) => button.getBoundingClientRect());
        window.scrollTo(0, root.scrollHeight);
        const last = box("#day-tasks tbody tr:last-child");
        const end = box("section[data-variant='chosen']");
        return {
          wider: root.scrollWidth - root.clientWidth,
          inside: bar.left >= 0 && bar.right <= root.clientWidth,
          foot: window.innerHeight - bar.bottom,
          flash: bar.top - flash.bottom,
          lowest: Math.min(...pressed.map((button) => button.height)),
          rows: new Set(pressed.map((button) => Math.round(button.top))).size,
          last: end.top - last.bottom
        };
      })()
      """,
      fn bar ->
        assert bar["wider"] == 0, "the page scrolls sideways by #{bar["wider"]}px"
        assert bar["inside"], "the bar is wider than the screen"
        assert bar["foot"] >= 0 and bar["foot"] <= 1, "the bar is #{bar["foot"]}px above the foot"
        assert bar["flash"] >= 0, "the flash covers the bar by #{-bar["flash"]}px"
        assert bar["lowest"] >= 43.5, "a button of the bar is #{bar["lowest"]}px high"
        assert bar["rows"] == 2, "the bar has its buttons in #{bar["rows"]} rows"
        assert bar["last"] >= 0, "the bar covers the last row by #{-bar["last"]}px"
      end
    )
    # The bar of the residents opens the form of a move above itself.
    |> visit("#{home}/residents")
    |> assert_connected()
    |> click("input[aria-label='Choose Clover']")
    |> assert_has(main() |> region("Chosen residents"), text: "1 resident chosen")
    |> click("#chosen-move > summary")
    |> evaluate(
      """
      (() => {
        const root = document.documentElement;
        const bar = document.querySelector("section[data-variant='chosen']").getBoundingClientRect();
        const form = document.querySelector("#move-chosen").getBoundingClientRect();
        return {
          wider: root.scrollWidth - root.clientWidth,
          // A person reaches the whole form: it is in the page, and the
          // bar keeps the height of its token.
          inside: form.left >= 0 && form.right <= root.clientWidth && form.top + window.scrollY >= 0,
          // --chosen-bar on a phone: two rows of 44px, the gap, the padding
          // and the border.
          high: bar.height - (2 * 44 + 24 + 2),
          above: bar.top - form.bottom
        };
      })()
      """,
      fn move ->
        assert move["wider"] == 0, "the page scrolls sideways by #{move["wider"]}px"
        assert move["inside"], "the form of the move is outside the page"
        assert move["high"] <= 1, "the bar is #{move["high"]}px higher than its token"
        assert move["above"] >= 0, "the form of the move covers the bar"
      end
    )
  end

  @tag browser_context_opts: [viewport: %{width: 1280, height: 800}]
  test "on a wide screen the menu is in the page, in two rows",
       %{conn: session, home: home} do
    session
    |> sign_in_with_link(@address)
    |> visit("#{home}/tasks")
    |> assert_connected()
    |> current("Tasks")
    |> evaluate(
      """
      (() => {
        const box = (selector) => document.querySelector(selector).getBoundingClientRect();
        const root = document.documentElement;
        return {
          button: box("button[popovertarget]").width,
          account: box("#site-menu > ul:last-of-type").bottom,
          parts: box("#site-menu > ul:first-of-type").top,
          bar: box("header").height,
          ruled: Array.from(document.querySelectorAll("footer li")).filter(
            (item) => getComputedStyle(item).borderBottomWidth !== "0px").length,
          wider: root.scrollWidth - root.clientWidth
        };
      })()
      """,
      fn menu ->
        assert menu["button"] == 0, "the button Menu shows on a wide screen"
        assert menu["account"] <= menu["parts"], "the account is not above the parts"
        assert menu["bar"] <= 120, "the site bar is #{menu["bar"]}px high: a row wrapped"
        assert menu["wider"] == 0
        # One link of the footer is a button, which makes no rows of them.
        assert menu["ruled"] == 0, "#{menu["ruled"]} links of the footer have a rule under them"
      end
    )
    # The parts of the organisation are under the button More (ADR 0148),
    # whose list opens below it, in the screen.
    |> refute_more_open()
    |> click_button("More")
    |> assert_more_open()
    |> evaluate(
      """
      (() => {
        const box = (selector) => document.querySelector(selector).getBoundingClientRect();
        const list = box("#site-more");
        const button = box("[popovertarget=site-more]");
        return {
          below: list.top - button.bottom,
          inside: list.left >= 0 && list.right <= window.innerWidth
        };
      })()
      """,
      fn more ->
        assert more["below"] >= -1, "the list of More covers its button"
        assert more["below"] <= 8, "the list of More is #{more["below"]}px below its button"
        assert more["inside"], "the list of More is wider than the screen"
      end
    )
    # The Tab key that leaves the list closes it (ADR 0111).
    |> evaluate("Array.from(document.querySelectorAll('#site-more a')).at(-1).focus()")
    |> press("#site-more :focus", "Tab")
    |> refute_more_open()
    # A part under More is marked on its link, and on the button.
    |> click_button("More")
    |> click(site() |> link("Members"))
    |> assert_has(main() |> heading(level: 1), text: "Members")
    |> assert_connected()
    |> refute_more_open()
    |> evaluate(
      "getComputedStyle(document.querySelector('[popovertarget=site-more]')).fontWeight",
      fn weight -> assert weight == "600", "the button More does not mark its part" end
    )
  end

  defp assert_more_open(session), do: more_open(session, true)
  defp refute_more_open(session), do: more_open(session, false)

  defp more_open(session, open?) do
    evaluate(session, "document.querySelector('#site-more').matches(':popover-open')", fn open ->
      assert open == open?, "the list of More is #{if open, do: "open", else: "closed"}"
    end)
  end

  defp site, do: banner() |> navigation("Site")

  # The link of the part of the site that the page is in.
  defp current(session, part),
    do: within(session, site() |> link(part), &assert_has(&1, ":scope[aria-current]"))

  defp assert_menu_open(session), do: menu_open(session, true)
  defp refute_menu_open(session), do: menu_open(session, false)

  defp menu_open(session, open?) do
    evaluate(session, "document.querySelector('#site-menu').matches(':popover-open')", fn open ->
      assert open == open?, "the site menu is #{if open, do: "open", else: "closed"}"
    end)
  end

  # What a page breaks of the rules of a phone, in words, with each closed
  # part of the page open. An empty list is a page that keeps the rules.
  defp problems do
    """
    (() => {
      document.querySelectorAll("details").forEach((details) => { details.open = true; });
      // The filters of a collection that a button opens (ADR 0153).
      document.querySelectorAll("[data-key='filter_inputs_class'] > button[aria-expanded]")
        .forEach((button) => button.setAttribute("aria-expanded", "true"));

      const problems = [];
      const root = document.documentElement;
      const say = (element) => {
        const words = (element.innerText || element.value || "").trim().slice(0, 30);
        return `${element.tagName.toLowerCase()}${element.id ? "#" + element.id : ""} "${words}"`;
      };
      const pressed = "button, a[data-variant], summary, select, textarea, " +
        "input:not([type=hidden], [type=checkbox], [type=radio], [type=file]), " +
        "label:has(> input[type=checkbox], > input[type=radio])";
      const typed = "select, textarea, input:not([type=hidden], [type=checkbox], [type=radio])";

      if (root.scrollWidth > root.clientWidth) {
        problems.push(`the page is ${root.scrollWidth}px wide`);
      }

      // What is inside a box that hides its overflow does not make the page wider.
      const hidden = (element) => {
        for (let box = element.parentElement; box; box = box.parentElement) {
          if (getComputedStyle(box).overflowX !== "visible") return true;
        }
        return false;
      };

      for (const element of document.querySelectorAll("body *")) {
        const box = element.getBoundingClientRect();
        if (box.width === 0 || box.height === 0) continue;

        const style = getComputedStyle(element);

        if (box.right > root.clientWidth + 1 && style.position !== "fixed" && !hidden(element)) {
          problems.push(`${say(element)} ends at ${Math.round(box.right)}px`);
        }

        if (["auto", "scroll"].includes(style.overflowX) &&
            element.scrollWidth > element.clientWidth + 1) {
          problems.push(`${say(element)} scrolls sideways`);
        }

        if (element.matches(pressed) && box.height < 43.5) {
          problems.push(`${say(element)} is ${Math.round(box.height)}px high`);
        }

        if (element.matches(typed) && parseFloat(style.fontSize) < 16) {
          problems.push(`the text of ${say(element)} is ${style.fontSize}`);
        }
      }

      return problems;
    })()
    """
  end
end
