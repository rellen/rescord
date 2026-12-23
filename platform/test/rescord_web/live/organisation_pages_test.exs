defmodule RescordWeb.OrganisationPagesTest do
  @moduledoc """
  Holds the pages of the organisations and of the root user: who can open
  each page, and what each role sees and can do on it. The tests find what
  a person finds (ADR 0107).

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest,
    only: [
      element: 2,
      live: 2,
      render_async: 1,
      render_change: 2,
      render_click: 3,
      render_submit: 3
    ]

  import Rescord.AccountsFixtures
  import Swoosh.TestAssertions

  alias Rescord.Accounts

  setup do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root)
    {_, member} = member!(organisation, :member, administrator)

    # The emails of those invitations are not what a test looks at. A job
    # sends each one (ADR 0067), so the jobs run here.
    send_invitations()
    flush_emails()

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     member: member,
     settings: ~p"/o/#{organisation.short_name}/settings",
     members: ~p"/o/#{organisation.short_name}/members"}
  end

  defp flush_emails do
    receive do
      {:email, _email} -> flush_emails()
    after
      0 -> :ok
    end
  end

  defp role_with_key(context, key) do
    {:ok, roles} = Accounts.roles(tenant: context.organisation, authorize?: false)
    Enum.find(roles, &(&1.key == key))
  end

  # The key of the role of the member with an address.
  defp role_key_of(context, address) do
    [member] =
      Accounts.members!(tenant: context.organisation, authorize?: false, load: [:email, :role])
      |> Enum.filter(&(to_string(&1.email) == address))

    member.role.key
  end

  # The pages read with Cinder, after the first render.
  defp open(conn, user, path), do: conn |> sign_in(user) |> visit(path) |> unwrap(&render_async/1)

  defp starts(words), do: ~r/^#{Regex.escape(to_string(words))}\b/

  defp organisations, do: main() |> region("Organisations")
  defp new_organisation, do: organisations() |> form("New organisation")
  defp roots, do: main() |> region("Root users")
  defp member_row(user), do: main() |> row(starts(user.email))
  defp invite, do: main() |> region("Invite a person")

  defp save(session, part, fields, button) do
    within(session, part, fn form ->
      fields
      |> Enum.reduce(form, fn {label, value}, form -> fill_in(form, label, with: value) end)
      |> click_button(button)
    end)
  end

  describe "the home page" do
    test "lists the organisations of a member, and no link to the root page", context do
      session =
        context.conn
        |> sign_in(context.member)
        |> visit(~p"/")
        |> refute_has(navigation("Site") |> link("Root"))

      assert href(session, main() |> link("Wattle Creek")) ==
               ~p"/o/#{context.organisation.short_name}"
    end

    test "tells a user with no organisation that they have none", context do
      context.conn
      |> sign_in(user!())
      |> visit(~p"/")
      |> assert_has(main(), text: "You are not a member of an organisation")
      |> refute_has(main() |> link("Wattle Creek"))
    end

    test "gives a root user each organisation and the root page", context do
      session =
        context.conn
        |> sign_in(context.root)
        |> visit(~p"/")
        |> assert_has(main() |> link("Wattle Creek"))

      assert href(session, navigation("Site") |> link("Root")) == ~p"/root"
    end
  end

  describe "the mark of the site (ADR 0151)" do
    test "stays in the organisation of the page", context do
      short = context.organisation.short_name

      for user <- [context.root, context.member] do
        session = open(context.conn, user, ~p"/o/#{short}/tasks")

        assert href(session, navigation("Site") |> link("Rescord")) == ~p"/o/#{short}"
      end
    end

    test "leads to the first page of the server from a page with no organisation", context do
      session = context.conn |> sign_in(context.root) |> visit(~p"/")

      assert href(session, navigation("Site") |> link("Rescord")) == ~p"/"
    end

    test "leaves a member the way to another organisation, and root the link Root", context do
      short = context.organisation.short_name
      others = navigation("Site") |> link("Your organisations")

      session = open(context.conn, context.member, ~p"/o/#{short}")
      assert href(session, others) == ~p"/"

      context.conn
      |> open(context.root, ~p"/o/#{short}")
      |> refute_has(others)
    end
  end

  describe "the root page" do
    test "opens only for a root user", context do
      for user <- [context.administrator, context.member, user!()] do
        context.conn |> sign_in(user) |> visit(~p"/root") |> assert_path("/")
      end

      context.conn |> visit(~p"/root") |> assert_path("/")

      context.conn
      |> open(context.root, ~p"/root")
      |> assert_has(organisations() |> row(~r/^Wattle Creek\b/))
    end

    test "reads the filter of the organisations from the address (ADR 0084)", context do
      organisation!(context.root, "Ironbark Flat")

      context.conn
      |> open(context.root, "/root?name=iron")
      |> assert_has(organisations() |> row(~r/^Ironbark Flat\b/))
      |> refute_has(organisations() |> row(~r/^Wattle Creek\b/))

      context.conn
      |> open(context.root, "/root?name=nowhere")
      |> assert_has(organisations(), text: "No organisation matches the filter.")

      # A parameter that names no field changes nothing.
      context.conn
      |> open(context.root, "/root?colour=tan&page=x")
      |> assert_has(organisations() |> row(~r/^Wattle Creek\b/))
      |> assert_has(organisations() |> row(~r/^Ironbark Flat\b/))
    end

    test "says which version of Rescord the server runs", context do
      context.conn
      |> open(context.root, ~p"/root")
      |> assert_has(main(), text: "This server runs Rescord #{Mix.Project.config()[:version]}.")
    end

    test "the forms of the root page come before their lists", context do
      {:ok, view, _html} = build_conn() |> sign_in(context.root) |> live(~p"/root")
      html = render_async(view)
      position = fn text -> html |> :binary.match(text) |> elem(0) end

      assert position.(~s(id="new-organisation")) < position.("<table")
      assert position.(~s(id="new-root")) < position.(~s(id="root-#{context.root.id}"))
    end

    test "closes each open page of a user who gets or loses the root grant", context do
      other = root!()
      plain = user!()
      topic = fn user -> RescordWeb.UserAuth.socket_id(user.id) end
      RescordWeb.Endpoint.subscribe(topic.(other))
      RescordWeb.Endpoint.subscribe(topic.(plain))

      # The open pages of a root user who is one no more lose that grant.
      step = "Revoke the root role of #{other.email}"

      session =
        context.conn
        |> open(context.root, ~p"/root")
        |> click(roots() |> item(starts(other.email)) |> details(step) |> button(step))

      assert_receive %Phoenix.Socket.Broadcast{event: "disconnect", topic: topic_other}
      assert topic_other == topic.(other)

      save(
        session,
        roots() |> form("Make a user a root user"),
        [{"Email address of the user", to_string(plain.email)}],
        "Make a root user"
      )

      assert_receive %Phoenix.Socket.Broadcast{event: "disconnect", topic: topic_plain}
      assert topic_plain == topic.(plain)
    end

    test "creates an organisation, and says what is wrong with a short name", context do
      fields = fn short ->
        [
          {"Name", "Banksia"},
          {"Short name, for the address of its pages", short},
          {"Time zone, for example Australia/Brisbane", "Australia/Perth"}
        ]
      end

      context.conn
      |> open(context.root, ~p"/root")
      |> save(new_organisation(), fields.("Banksia Road"), "Add the organisation")
      |> assert_has(main() |> alert(), text: "Short name")
      |> save(new_organisation(), fields.("banksia-road"), "Add the organisation")
      |> unwrap(&render_async/1)
      |> assert_has(organisations() |> row(~r/^Banksia\b/), text: "banksia-road")

      assert {:ok, %{name: "Banksia", time_zone: "Australia/Perth"}} =
               Accounts.organisation_by_short_name("banksia-road", actor: context.root)
    end

    test "offers the time zones, and refuses a zone that is not one", context do
      context.conn
      |> open(context.root, ~p"/root")
      |> within(
        new_organisation(),
        &assert_has(&1, "datalist option[value='Australia/Brisbane']")
      )
      |> save(
        new_organisation(),
        [
          {"Name", "Banksia"},
          {"Short name, for the address of its pages", "banksia-road"},
          {"Time zone, for example Australia/Brisbane", "Perth"}
        ],
        "Add the organisation"
      )
      |> assert_has(main() |> alert(), text: "Time zone is not a time zone that Rescord knows")

      assert {:ok, nil} = Accounts.organisation_by_short_name("banksia-road", actor: context.root)
    end

    test "offers the languages and regions, with the default chosen, and creates with one",
         context do
      locale = "Language and region, for the forms of a date, a time and a number"

      session =
        context.conn
        |> open(context.root, ~p"/root")
        |> assert_has(new_organisation() |> field(locale), text: "English (United States)")

      assert value(session, new_organisation() |> field(locale)) == "English (Australia)"

      session
      |> within(new_organisation(), fn form ->
        form
        |> fill_in("Name", with: "Banksia")
        |> fill_in("Short name, for the address of its pages", with: "banksia-road")
        |> fill_in("Time zone, for example Australia/Brisbane", with: "Australia/Perth")
        |> select(locale, option: "English (New Zealand)")
        |> click_button("Add the organisation")
      end)
      |> unwrap(&render_async/1)
      |> assert_has(organisations() |> row(~r/^Banksia\b/))
      # A locale that the form did not offer is refused.
      |> unwrap(
        &render_submit(&1, "create_organisation", %{
          "organisation" => %{
            "name" => "Correa",
            "short_name" => "correa-lane",
            "time_zone" => "Australia/Perth",
            "locale" => "fr"
          }
        })
      )
      |> assert_has(main() |> alert(), text: "Locale is not a language and region")

      assert {:ok, %{locale: "en-NZ"}} =
               Accounts.organisation_by_short_name("banksia-road", actor: context.root)

      assert {:ok, nil} = Accounts.organisation_by_short_name("correa-lane", actor: context.root)
    end

    test "makes a user a root user, and says so for an address with no user", context do
      user = user!()
      new_root = roots() |> form("Make a user a root user")

      context.conn
      |> open(context.root, ~p"/root")
      |> save(new_root, [{"Email address of the user", unique_address()}], "Make a root user")
      |> assert_has(alert(), text: "No user has the address")
      |> save(
        new_root,
        [{"Email address of the user", to_string(user.email)}],
        "Make a root user"
      )
      |> assert_has(status(), text: "is a root user now")

      assert length(Accounts.roots!(authorize?: false)) == 2
    end
  end

  describe "the pages of an organisation" do
    test "open for its members and for a root user, with what each one is there", context do
      path = ~p"/o/#{context.organisation.short_name}"

      for {user, words} <- [
            {context.member, "Your role in this organisation: Member."},
            {context.administrator, "Your role in this organisation: Administrator."},
            {context.root, "You are a root user"}
          ] do
        context.conn
        |> open(user, path)
        |> assert_has(main() |> heading(level: 1), text: "Wattle Creek")
        |> assert_has(main(), text: words)
      end
    end

    test "do not open for a user of another organisation, and look like no page", context do
      other = organisation!(context.root, "Other")
      {_, outsider} = member!(other, :administrator, context.root)

      for path <- [
            ~p"/o/#{context.organisation.short_name}",
            ~p"/o/#{context.organisation.short_name}/members",
            ~p"/o/no-such-refuge"
          ] do
        context.conn |> sign_in(outsider) |> visit(path) |> assert_path("/")
        context.conn |> visit(path) |> assert_path("/")
      end
    end

    test "move to each other over the open socket, from the menu and the parts (ADR 0099)",
         context do
      short = context.organisation.short_name
      session = open(context.conn, context.root, ~p"/o/#{short}")
      parts = navigation("Other pages")

      # A link is live when it has the attribute of a live link of LiveView.
      live? = fn link -> LazyHTML.attribute(link, "data-phx-link") == ["redirect"] end

      for {links, least} <- [
            {all(session, navigation("Site") |> link(~r/./)), 12},
            {all(session, parts |> link(~r/./)), 7}
          ] do
        # Sign out is the one link of the menu of a root user that is no
        # page.
        others = Enum.reject(links, live?)

        assert length(links) >= least
        assert Enum.map(others, &visible_text/1) -- ["Sign out"] == []
      end

      session
      |> click(parts |> link("See the routines"))
      |> assert_path(~p"/o/#{short}/routines")
    end
  end

  describe "the settings page" do
    test "shows the time zone to a member, with no form", context do
      zone = main() |> region("Time zone")

      context.conn
      |> open(context.member, context.settings)
      |> assert_has(zone |> definition("Time zone"), text: "Australia/Brisbane")
      |> assert_has(zone |> definition("Today here"))
      |> refute_has(zone |> form(nil))
      # An event that the page did not offer is refused.
      |> unwrap(&render_submit(&1, "save", %{"settings" => %{"time_zone" => "Australia/Perth"}}))
      |> assert_has(main() |> alert())

      assert Accounts.time_zone_of(Rescord.Accounts.Organisation.schema(context.organisation)) ==
               "Australia/Brisbane"
    end

    test "lets an administrator change the time zone, and says when a zone is not one", context do
      zone = main() |> region("Time zone")
      label = "Time zone, for example Australia/Brisbane"

      context.conn
      |> open(context.administrator, context.settings)
      |> save(zone, [{label, "Perth"}], "Save the time zone")
      |> assert_has(main() |> alert(), text: "Time zone is not a time zone that Rescord knows")
      |> save(zone, [{label, "Australia/Perth"}], "Save the time zone")
      |> assert_has(status(), text: "The time zone is Australia/Perth now.")
      |> assert_has(zone |> definition("Time zone"), text: "Australia/Perth")
    end
  end

  describe "the language and region, on the settings page" do
    defp locale_part, do: main() |> region("Language and region")
    defp example(term), do: locale_part() |> definition(term)

    defp save_locale(session, option) do
      within(session, locale_part(), fn form ->
        form
        |> select("Language and region", option: option)
        |> click_button("Save the language and region")
      end)
    end

    test "are English (Australia) at first, and a member reads them with no form", context do
      context.conn
      |> open(context.member, context.settings)
      |> assert_has(example("Language and region"), text: "English (Australia)")
      |> assert_has(example("A date"), text: "16 November 2026")
      |> assert_has(example("A time of day"), text: "6:30 pm")
      |> assert_has(example("A number"), text: "1,234,567.5")
      |> refute_has(locale_part() |> form(nil))
      # An event that the page did not offer is refused.
      |> unwrap(&render_submit(&1, "save_locale", %{"locale" => %{"locale" => "en-US"}}))
      |> assert_has(main() |> alert())

      assert {:ok, %{locale: "en-AU"}} =
               Accounts.organisation_by_short_name(context.organisation.short_name,
                 actor: context.root
               )
    end

    test "an administrator changes them, and the pages have the forms of the new ones",
         context do
      today = Accounts.today(context.organisation)
      chosen = locale_part() |> field("Language and region")

      session =
        context.conn
        |> open(context.administrator, context.settings)
        # A locale that the form did not offer is refused.
        |> unwrap(&render_submit(&1, "save_locale", %{"locale" => %{"locale" => "fr"}}))
        |> assert_has(main() |> alert(), text: "Locale is not a language and region")

      assert value(session, chosen) == "English (Australia)"

      session =
        session
        |> save_locale("English (United States)")
        |> assert_has(status(), text: "The language and region are English (United States) now.")
        |> assert_has(example("Language and region"), text: "English (United States)")
        |> assert_has(example("A date"), text: "November 16, 2026")
        |> assert_has(example("A time of day"), text: "6:30 PM")
        # The date of today, which is another part of the page, follows too.
        |> assert_has(main() |> definition("Today here"),
          text: Calendar.strftime(today, "%B %-d, %Y")
        )

      assert value(session, chosen) == "English (United States)"

      # The document names the language and region, for a screen reader.
      html =
        context.conn
        |> sign_in(context.administrator)
        |> get(context.settings)
        |> html_response(200)

      assert html =~ ~r/<html[^>]* lang="en-US"/

      session
      |> save_locale("English (United Kingdom)")
      |> assert_has(example("A time of day"), text: "18:30")
      |> assert_has(main() |> definition("Today here"),
        text: Calendar.strftime(today, "%-d %B %Y")
      )
    end

    test "the pages of another organisation keep the forms of that one", context do
      {:ok, _organisation} =
        Accounts.set_organisation_locale(context.organisation, "en-US", actor: context.root)

      other = organisation!(context.root, "Other")
      {_, person} = member!(other, :member, context.root)

      context.conn
      |> open(person, ~p"/o/#{other.short_name}/settings")
      |> assert_has(example("A date"), text: "16 November 2026")

      context.conn
      |> open(context.member, context.settings)
      |> assert_has(example("A date"), text: "November 16, 2026")
    end
  end

  describe "the paper of the reports, on the settings page" do
    defp paper_part, do: main() |> region("Paper of the reports")

    test "is A4 at first, and a member reads it with no form", context do
      context.conn
      |> open(context.member, context.settings)
      |> within(paper_part(), &assert_has(&1, "strong", text: "A4", exact: true))
      |> refute_has(paper_part() |> form(nil))
      # An event that the page did not offer is refused.
      |> unwrap(&render_submit(&1, "save_paper", %{"paper" => %{"size" => "us_letter"}}))
      |> assert_has(main() |> alert())

      assert {:ok, %{paper_size: :a4}} =
               Accounts.organisation_by_short_name(context.organisation.short_name,
                 actor: context.root
               )
    end

    test "an administrator changes it, and a paper that the form did not offer is refused",
         context do
      chosen = paper_part() |> field("Paper of a report")

      session =
        context.conn
        |> open(context.administrator, context.settings)
        |> assert_has(chosen, text: "US Letter")

      assert value(session, chosen) == "A4"

      session =
        session
        |> unwrap(&render_submit(&1, "save_paper", %{"paper" => %{"size" => "a3"}}))
        |> assert_has(main() |> alert())
        |> within(paper_part(), fn form ->
          form
          |> select("Paper of a report", option: "US Letter")
          |> click_button("Save the paper")
        end)
        |> assert_has(status(), text: "A report is on US Letter now.")
        |> within(paper_part(), &assert_has(&1, "strong", text: "US Letter", exact: true))

      assert value(session, chosen) == "US Letter"
    end
  end

  describe "the days ahead of the tasks, on the settings page" do
    defp ahead_part, do: main() |> region("Tasks of the routines")

    test "are 14 at first, and a member reads them with no form", context do
      context.conn
      |> open(context.member, context.settings)
      |> assert_has(ahead_part() |> definition("The tasks exist"), text: "14 days ahead")
      |> refute_has(ahead_part() |> form(nil))
      # An event that the page did not offer is refused.
      |> unwrap(&render_submit(&1, "save_ahead", %{"ahead" => %{"task_days_ahead" => "30"}}))
      |> assert_has(main() |> alert())

      schema = Rescord.Accounts.Organisation.schema(context.organisation)
      assert Accounts.organisation_of(schema).task_days_ahead == 14
    end

    test "are changed by an administrator, and the routines get their tasks at once", context do
      options = [actor: context.administrator, tenant: context.organisation]
      today = Accounts.today(context.organisation)
      label = "Days ahead, from 1 to 400"

      Rescord.Tasks.start_routine!(
        %{title: "Hay", pattern: :daily, times: [~T[08:00:00]], starts_on: today},
        options
      )

      far = Date.add(today, 20)
      assert {:ok, []} = Rescord.Tasks.day(far, options)

      context.conn
      |> open(context.administrator, context.settings)
      |> save(ahead_part(), [{label, "0"}], "Save the days ahead")
      |> assert_has(main() |> alert(), text: "Task days ahead must be greater than or equal to 1")
      |> save(ahead_part(), [{label, "21"}], "Save the days ahead")
      |> assert_has(status(), text: "The tasks of the routines exist 21 days ahead now.")
      |> assert_has(ahead_part() |> definition("The tasks exist"), text: "21 days ahead")

      assert {:ok, [%{title: "Hay"}]} = Rescord.Tasks.day(far, options)
    end
  end

  describe "the members page" do
    test "shows the members with their roles to a member, with no form and no button", context do
      context.conn
      |> open(context.member, context.members)
      |> assert_has(member_row(context.administrator), text: "Administrator")
      |> assert_has(member_row(context.member), text: "Member")
      |> refute_has(invite())
      |> refute_has(main() |> button(~r/^Give the role/))
      |> refute_has(main() |> details(~r/^Remove/))
    end

    test "reads the search and the filter on the role from the address (ADR 0084)", context do
      # A part of an address, in any case of its letters.
      part = context.administrator.email |> to_string() |> String.split("@") |> hd()

      context.conn
      |> open(context.member, context.members <> "?search=" <> String.upcase(part))
      |> assert_has(member_row(context.administrator))
      |> refute_has(member_row(context.member))

      role = role_with_key(context, :member)

      context.conn
      |> open(context.member, context.members <> "?role_id=" <> role.id)
      |> assert_has(member_row(context.member))
      |> refute_has(member_row(context.administrator))

      context.conn
      |> open(context.member, context.members <> "?search=nobody-at-all")
      |> assert_has(main(), text: "No member matches the search and the filter.")

      # A parameter that names no field, and a role that is not one, change
      # nothing and make no fault.
      context.conn
      |> open(context.member, context.members <> "?colour=tan&role_id=x")
      |> assert_has(member_row(context.member))
    end

    test "finds no member of another organisation with the search", context do
      other = organisation!(context.root, "Other")
      {_, outsider} = member!(other, :member, context.root)
      send_invitations()

      context.conn
      |> open(context.member, context.members <> "?search=#{outsider.email}")
      |> refute_has(member_row(outsider))
      |> assert_has(main(), text: "No member matches the search and the filter.")
    end

    test "writes the filter on the role into the address", context do
      role = role_with_key(context, :member)

      # The form of the filters is Cinder's own.
      context.conn
      |> open(context.member, context.members)
      |> unwrap(fn view ->
        view
        |> element("#members-filter-form")
        |> render_change(%{"filters" => %{"role_id" => role.id}})

        assert Phoenix.LiveViewTest.assert_patch(view) =~ "role_id=" <> role.id
        render_async(view)
      end)
      |> assert_has(member_row(context.member))
      |> refute_has(member_row(context.administrator))
    end

    test "lets an administrator invite a member, with the role of a member at first", context do
      address = unique_address()

      session = open(context.conn, context.administrator, context.members)
      assert value(session, invite() |> field("Role")) == "Member"

      session
      |> save(invite(), [{"Email address", address}], "Send the invitation")
      |> unwrap(&render_async/1)
      |> assert_has(main() |> row(starts(address)))

      # A job sends the email of the invitation (ADR 0067).
      send_invitations()
      assert_email_sent(fn email -> email.to == [{"", address}] end)
      assert role_key_of(context, address) == :member
    end

    test "gives the role of a member for a role that the form did not offer", context do
      address = unique_address()

      context.conn
      |> open(context.administrator, context.members)
      |> unwrap(
        &render_submit(&1, "invite", %{
          "invite" => %{"email" => address, "role_id" => Ash.UUID.generate()}
        })
      )

      assert role_key_of(context, address) == :member
    end

    test "lets an administrator give a member a role, and remove a member", context do
      {another, user} = member!(context.organisation, :member, context.administrator)
      administrator = role_with_key(context, :administrator)

      # The open pages of that person have the old role: they close.
      RescordWeb.Endpoint.subscribe(RescordWeb.UserAuth.socket_id(another.user_id))

      session =
        context.conn
        |> open(context.administrator, context.members)
        |> within(member_row(user) |> form(nil), fn form ->
          form
          |> select("The role of #{user.email}", option: "Administrator")
          |> click_button("Give the role")
        end)
        |> unwrap(&render_async/1)

      assert_receive %Phoenix.Socket.Broadcast{event: "disconnect"}

      assert %{role_id: id} =
               Accounts.member!(another.id, tenant: context.organisation, authorize?: false)

      assert id == administrator.id

      # The administrator cannot remove the one who is an administrator now.
      session =
        session
        |> unwrap(&render_click(&1, "remove", %{"id" => another.id}))
        |> assert_has(main() |> alert())

      assert Accounts.member!(another.id, tenant: context.organisation, authorize?: false)

      {:ok, _organisation, plain_member} =
        Accounts.organisation_for(context.member, context.organisation.short_name)

      email = context.member.email

      session
      |> click(
        member_row(context.member)
        |> details("Remove #{email}")
        |> button("Remove #{email} from Wattle Creek")
      )
      |> unwrap(&render_async/1)
      |> refute_has(member_row(context.member))

      assert Accounts.member!(plain_member.id, tenant: context.organisation, authorize?: false) ==
               nil
    end

    test "lists a member who was removed as a former member, who can be invited again",
         context do
      {another, user} = member!(context.organisation, :member, context.administrator)
      former = main() |> region("Former members")
      email = user.email

      context.conn
      |> open(context.administrator, context.members)
      |> refute_has(former)
      |> click(
        member_row(user)
        |> details("Remove #{email}")
        |> button("Remove #{email} from Wattle Creek")
      )
      |> unwrap(&render_async/1)
      |> assert_has(former |> item(starts(email)))
      |> click(former |> item(starts(email)) |> button("Invite #{email} to Wattle Creek again"))
      |> unwrap(&render_async/1)
      |> refute_has(former)

      assert {:ok, %{}} =
               Accounts.member_of_user(user.id, tenant: context.organisation, authorize?: false)

      assert another
    end

    test "does nothing for a member who sends an event that the page did not offer", context do
      {:ok, _organisation, own} =
        Accounts.organisation_for(context.member, context.organisation.short_name)

      administrator = role_with_key(context, :administrator)

      context.conn
      |> open(context.member, context.members)
      |> unwrap(
        &render_submit(&1, "set_role", %{
          "member_id" => own.id,
          "member_role" => %{"role_id" => administrator.id}
        })
      )
      |> unwrap(&render_submit(&1, "invite", %{"invite" => %{"email" => unique_address()}}))
      |> assert_has(main() |> alert())

      assert %{role_id: role_id} =
               Accounts.member!(own.id, tenant: context.organisation, authorize?: false)

      assert role_id == role_with_key(context, :member).id
      # The refused invitation wrote no job, so no email goes out.
      assert %{success: 0, failure: 0} = send_invitations()
      assert_no_email_sent()
    end

    test "lets a root user invite an administrator", context do
      address = unique_address()

      context.conn
      |> open(context.root, context.members)
      |> within(invite(), fn form ->
        form
        |> fill_in("Email address", with: address)
        |> select("Role", option: "Administrator")
        |> click_button("Send the invitation")
      end)

      assert role_key_of(context, address) == :administrator
    end
  end

  test "a person who is invited signs in with a link, and finds the organisation", context do
    address = unique_address()

    Accounts.invite_member!(address, actor: context.administrator, tenant: context.organisation)
    flush_emails()

    # The limit of a client counts an address of the network.
    conn = %{context.conn | remote_ip: {10, 9, 9, rem(System.unique_integer([:positive]), 250)}}

    post(conn, ~p"/sign-in", %{"email" => address})
    wait_for_sign_in_tasks()
    assert_received {:email, email}

    conn
    |> post(~p"/sign-in/link", %{"token" => token_in(email)})
    |> recycle()
    |> visit(~p"/")
    |> assert_has(main() |> link("Wattle Creek"))
    |> assert_has(main(), text: "You are signed in as #{address}.")
  end
end
