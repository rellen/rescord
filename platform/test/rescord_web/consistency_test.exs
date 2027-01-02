defmodule RescordWeb.ConsistencyTest do
  @moduledoc """
  Holds each kind of page to the rules of "One way for each pattern of a
  page" in AGENTS.md (issue 35), so that a person who learnt one page knows
  the next one (WCAG 3.2.3 and 3.2.4):

    * no element asks with `data-confirm`, the dialog of the browser;
    * each danger button is the last button of a confirm step;
    * a breadcrumb is the one of `<.header>`, with a list, and there is one
      at most;
    * a page below a page of the menu has a breadcrumb;
    * each submit button of `main` is in the `<footer>` of its form, or in
      a row of a table or a list.

  The rules are about the markup that the server writes, so the test reads
  it after the collections of Cinder have loaded: the pages of the
  organisation as its administrator, and the pages under `/root` as a root
  user.
  It needs no browser. `RescordWeb.PagesFixtures` makes the refuge and
  names its pages: a new page there is held here too. The test creates an
  organisation, so it does not run beside others (see
  `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Rescord.AccountsFixtures, only: [sign_in: 2]

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    refuge = RescordWeb.PagesFixtures.refuge!(tmp_dir, "consistency@wattle-creek.example.org")
    {:ok, refuge}
  end

  test "each page keeps the rules of one way for each pattern", context do
    problems =
      for {conn, pages} <- visits(context),
          path <- pages,
          problem <-
            path |> html(conn) |> LazyHTML.from_document() |> problems(path, context.home),
          do: problem

    assert problems == [], Enum.join(problems, "\n")
  end

  # Issue 48: a form in which a person types keeps the words through a
  # render, and after LiveView connects again. Each form of `main` with a
  # text field has an id and `phx-change`, and two mounts draw the same
  # ids. Each one draws again the words that its change event sent. A form
  # with `data-draft="none"` says why in a comment; a filter of a collection
  # is of Cinder.
  test "each form keeps what a person typed", context do
    problems =
      for {conn, pages} <- visits(context),
          path <- pages,
          live?(path, conn),
          problem <- draft_problems(path, conn),
          do: problem

    assert problems == [], Enum.join(problems, "\n")
  end

  # The pages of an organisation as its administrator, and the pages of the
  # server as a root user.
  defp visits(context) do
    [
      {sign_in(build_conn(), context.administrator), context.pages},
      {sign_in(build_conn(), context.root), RescordWeb.PagesFixtures.root_pages!(context.root)}
    ]
  end

  defp live?(path, conn), do: conn |> get(path) |> html_response(200) =~ "data-phx-main"

  defp draft_problems(path, conn) do
    {:ok, view, _html} = live(conn, path)
    render_async(view)
    document = view |> render() |> LazyHTML.from_fragment()
    forms = typed_forms(document)

    {:ok, again, _html} = live(conn, path)
    render_async(again)
    ids_again = again |> render() |> LazyHTML.from_fragment() |> typed_forms() |> Enum.map(&id/1)

    shape =
      for form <- forms,
          problem = shape_problem(form, ids_again),
          problem != nil,
          do: "#{path} #{problem}"

    kept =
      for form <- forms,
          id(form) && change(form),
          problem = kept_problem(view, form),
          problem != nil,
          do: "#{path} #{problem}"

    shape ++ kept
  end

  @text ~S|textarea, input:not([type]), input[type="text"], input[type="search"], | <>
          ~S|input[type="email"], input[type="url"], input[type="tel"]|

  # The forms of `main` with a text field, but a filter of Cinder and a form
  # that keeps no draft.
  defp typed_forms(document) do
    for form <- LazyHTML.query(document, "main form"),
        count(form, @text) > 0,
        change(form) != "filter_change",
        attribute(form, "data-draft") != "none",
        do: form
  end

  defp shape_problem(form, ids_again) do
    cond do
      is_nil(id(form)) -> "has a form with a text field and no id"
      is_nil(change(form)) -> "has the form #{id(form)} with no phx-change"
      id(form) not in ids_again -> "draws the form #{id(form)} with another id at a new mount"
      true -> nil
    end
  end

  # The page draws again the words of a change of each text field.
  defp kept_problem(view, form) do
    fields = LazyHTML.query(form, @text) |> Enum.filter(&attribute(&1, "name"))
    typed = Map.new(fields, &{attribute(&1, "name"), words(&1)})
    params = typed |> URI.encode_query() |> Plug.Conn.Query.decode()

    view |> element("form##{id(form)}") |> render_change(params)

    drawn = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("form##{id(form)}")

    lost =
      for {name, words} <- typed,
          field = drawn |> LazyHTML.query(~s([name="#{name}"])) |> Enum.at(0),
          value(field) != words,
          do: name

    if lost != [], do: "loses what a person typed in #{Enum.join(lost, ", ")} of #{id(form)}"
  end

  defp words(field) do
    cond do
      attribute(field, "type") == "email" -> "kim@example.org"
      attribute(field, "type") == "url" -> "https://example.org/words"
      attribute(field, "inputmode") in ["decimal", "numeric"] -> "12.5"
      true -> "Words of a test"
    end
  end

  defp value(nil), do: nil

  defp value(field) do
    if LazyHTML.tag(field) == ["textarea"],
      do: field |> LazyHTML.text() |> String.trim_leading("\n"),
      else: attribute(field, "value")
  end

  defp id(form), do: attribute(form, "id")
  defp change(form), do: attribute(form, "phx-change")
  defp attribute(node, name), do: node |> LazyHTML.attribute(name) |> List.first()

  # The markup of a page, after a live page has connected and Cinder has
  # read its rows.
  defp html(path, conn) do
    response = get(conn, path)
    body = html_response(response, 200)

    if body =~ "data-phx-main" do
      {:ok, view, _html} = live(conn, path)
      render_async(view)
      render(view)
    else
      body
    end
  end

  defp problems(document, path, home) do
    [
      {count(document, "[data-confirm]") == 0, "asks with data-confirm"},
      {count(document, ~s([data-variant="danger"])) ==
         count(document, ~s(details [data-variant="danger"])),
       "has a danger button outside a confirm step"},
      {count(document, ~s(nav[aria-label="Breadcrumb"])) ==
         count(document, ~s(nav[aria-label="Breadcrumb"] > ol)),
       "has a breadcrumb that is not the one of the header"},
      {count(document, ~s(nav[aria-label="Breadcrumb"])) <= 1, "has more than one breadcrumb"},
      {not below_the_menu?(path, home) or count(document, ~s(nav[aria-label="Breadcrumb"])) == 1,
       "is below a page of the menu and has no breadcrumb"},
      {loose_submits(document) == [],
       "has a submit button that is not in the footer of its form: " <>
         Enum.join(loose_submits(document), ", ")},
      {own_alerts(document) == [],
       "has an alert that does not come from <.problems>: " <>
         Enum.join(own_alerts(document), ", ")}
    ]
    |> Enum.reject(&elem(&1, 0))
    |> Enum.map(fn {_kept, words} -> "#{path} #{words}" end)
  end

  defp count(document, selector), do: document |> LazyHTML.query(selector) |> Enum.count()

  # Each alert of `main` is drawn by `<.problems>`, with its icon (issue 35).
  # A notice of the state of Ruby, or of its last test, is an alert of its own,
  # named by its id: it says where Ruby stands, and no form was refused. The
  # warning of an allergy is a `div`: it warns, and refuses nothing.
  @state_alerts ~w(ruby-stopped ruby-offline ruby-problem test-result)

  defp own_alerts(document) do
    document
    |> LazyHTML.query(~s(main p[role="alert"], main span[role="alert"]))
    |> Enum.filter(&(count(&1, "svg") == 0))
    |> Enum.map(&(&1 |> LazyHTML.attribute("id") |> List.first()))
    |> Enum.reject(&(&1 in @state_alerts))
    |> Enum.map(&(&1 || "an alert with no id"))
  end

  # The ids of the forms of `main` with a submit button outside their
  # footer. A form in a row of a table or a list has no footer.
  defp loose_submits(document) do
    in_rows =
      MapSet.new(
        LazyHTML.query(document, "main td form, main li form"),
        &LazyHTML.to_html/1
      )

    for form <- LazyHTML.query(document, "main form"),
        not MapSet.member?(in_rows, LazyHTML.to_html(form)),
        count(form, ~s(button[type="submit"])) !=
          count(form, ~s(footer button[type="submit"])) +
            count(form, ~s(noscript button[type="submit"])),
        do: form |> LazyHTML.attribute("id") |> List.first() || "a form with no id"
  end

  # A page of an organisation two steps or more below its first page, such
  # as `residents/<id>`: the menu has the first step. And each page under
  # `/root`, which the menu has as one page.
  defp below_the_menu?("/root/" <> _rest, _home), do: true

  defp below_the_menu?(path, home) do
    case String.split(URI.parse(path).path, home <> "/", parts: 2) do
      ["", rest] -> rest |> String.split("/", trim: true) |> length() >= 2
      _other -> false
    end
  end
end
