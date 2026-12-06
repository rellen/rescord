defmodule RescordWeb.ExpensePagesTest do
  @moduledoc """
  Holds the pages of the expenses (ADR 0082): the list with its sums
  and its filters, the form with its receipts, the page of one expense with
  the decision and the payment, the files of the receipts, the CSV file,
  and the currency on the settings page. The page tests find what a person
  finds (ADR 0107); a file and the CSV file are responses, not pages.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Phoenix.LiveViewTest, only: [render_async: 1, render_submit: 3]
  import Rescord.AccountsFixtures
  import Rescord.ResidentsFixtures
  import Rescord.StorageFixtures

  alias Rescord.{Accounts, Expenses}
  alias RescordWeb.{ExpenseFileController, ExpenseWords}

  doctest ExpenseWords
  doctest ExpenseFileController

  @moduletag :tmp_dir

  setup %{conn: conn, tmp_dir: tmp_dir} do
    disk_store!(tmp_dir)
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    {_, administrator} = member!(organisation, :administrator, root, "robin@example.org")
    {_, sam} = member!(organisation, :member, administrator, "sam@example.org")
    {_, kim} = member!(organisation, :member, administrator, "kim@example.org")
    lists = lists!(organisation, root)

    {:ok,
     root: root,
     organisation: organisation,
     administrator: administrator,
     sam: sam,
     kim: kim,
     lists: lists,
     admin: [actor: administrator, tenant: organisation],
     options: [actor: sam, tenant: organisation],
     today: Accounts.today(organisation),
     path: ~p"/o/#{organisation.short_name}/expenses",
     conn: sign_in(conn, sam),
     admin_conn: sign_in(build_conn(), administrator)}
  end

  defp expense!(context, more \\ %{}, options \\ nil) do
    %{
      paid_by: :member,
      amount: "186.00",
      incurred_on: context.today,
      payee: "Northside Vet Clinic",
      description: "Vet consult for Biscuit",
      category_id: context.lists.expense_category.veterinary
    }
    |> Map.merge(more)
    |> Expenses.submit_expense!(options || context.options)
  end

  defp receipt!(context, expense, name \\ "invoice.pdf", content \\ nil) do
    Expenses.attach_receipt!(
      %{expense_id: expense.id, name: name, content: content || pdf()},
      context.options
    )
  end

  defp read!(context, expense), do: Expenses.expense!(expense.id, context.admin)

  # The list reads with Cinder, after the first render.
  defp open(conn, path), do: conn |> visit(path) |> unwrap(&render_async/1)

  defp expense_row(name), do: main() |> row(~r/^#{name}\b/)
  defp card, do: main() |> article(nil)
  defp receipts, do: main() |> region("Receipts")
  defp history, do: main() |> region("What happened")
  defp tax, do: main() |> region("Tax")
  defp currency, do: main() |> region("Currency")
  defp amount, do: main() |> field("Amount, in Australian dollars")

  # A file on the disk, for an upload of the page.
  defp file!(context, name, content) do
    path = Path.join(context.tmp_dir, name)
    File.write!(path, content)
    path
  end

  # The fields of a new expense, as a person fills them in.
  defp fill_expense(session, context, fields) do
    Enum.reduce(fields, session, fn
      {:category, option}, session -> select(session, "Category", option: option)
      {label, value}, session -> fill_in(session, to_string(label), with: value)
    end)
    |> fill_in("Date of the payment", with: Date.to_iso8601(context.today))
  end

  test "the pages do not open for a user of another organisation, or with no sign-in", context do
    expense = expense!(context)
    other = organisation!(context.root, "Other")
    {_, outsider} = member!(other, :administrator, context.root)

    for path <- [
          context.path,
          context.path <> "/new",
          context.path <> "/#{expense.id}",
          context.path <> "/#{expense.id}/edit"
        ] do
      build_conn() |> sign_in(outsider) |> visit(path) |> assert_path("/")
      build_conn() |> visit(path) |> assert_path("/")
    end
  end

  describe "the list" do
    test "shows a member their own expenses and their own sums", context do
      expense!(context)

      expense!(context, %{description: "Hay of Kim", amount: "40"},
        actor: context.kim,
        tenant: context.organisation
      )

      session =
        context.conn
        |> open(context.path)
        |> assert_has(expense_row("Vet consult for Biscuit"), text: "Northside Vet Clinic")
        |> assert_has(expense_row("Vet consult for Biscuit"), text: "$186.00")
        |> assert_has(expense_row("Vet consult for Biscuit"),
          state: "info",
          text: "Waits for a decision"
        )
        |> refute_has(main(), text: "Hay of Kim")
        |> assert_has(main() |> definition("To be paid back to you"))
        |> refute_has(main() |> definition("To pay back"))

      assert href(session, main() |> link("Record an expense")) == context.path <> "/new"
    end

    test "shows a person who manages each expense, and the sums of the organisation", context do
      mine = expense!(context)
      Expenses.approve_expense!(mine, context.admin)

      expense!(context, %{description: "Hay of Kim", amount: "40"},
        actor: context.kim,
        tenant: context.organisation
      )

      context.admin_conn
      |> open(context.path)
      |> assert_has(expense_row("Vet consult for Biscuit"), text: "sam@example.org")
      |> assert_has(expense_row("Vet consult for Biscuit"), state: "info", text: "To pay back")
      |> assert_has(expense_row("Hay of Kim"))
      |> assert_has(main() |> definition("Wait for a decision"), text: "$40.00")
      |> assert_has(main() |> definition("To pay back"), text: "1 expense of 1 member")
    end

    test "shows at once what another person recorded and decided (ADR 0096)", context do
      session =
        context.admin_conn
        |> open(context.path)
        |> refute_has(main(), text: "Hay of Kim")

      hay =
        expense!(context, %{description: "Hay of Kim", amount: "40"},
          actor: context.kim,
          tenant: context.organisation
        )

      # The sums are of the page, and the rows are of Cinder, which reads
      # them after the message.
      session =
        session
        |> assert_has(main() |> definition("Wait for a decision"), text: "$40.00")
        |> unwrap(&render_changes/1)
        |> assert_has(expense_row("Hay of Kim"))

      # A member reads their own expenses alone, also after a change.
      mine = open(context.conn, context.path)
      Expenses.approve_expense!(hay, context.admin)

      mine
      |> unwrap(&render_changes/1)
      |> refute_has(main(), text: "Hay of Kim")

      session
      |> unwrap(&render_changes/1)
      |> assert_has(expense_row("Hay of Kim"), state: "info", text: "To pay back")
    end

    test "holds the filters in its address, and the link to the CSV file carries them", context do
      expense!(context)
      declined = expense!(context, %{description: "Fuel"})
      Expenses.decline_expense!(declined, "No receipt", context.admin)

      session =
        context.conn
        |> open(context.path <> "?status=declined")
        |> assert_has(expense_row("Fuel"))
        |> refute_has(main(), text: "Vet consult for Biscuit")

      assert href(session, main() |> link("These expenses as CSV")) =~
               "expenses.csv?status=declined"

      # The report as PDF has a period: this month until today, or the dates
      # of the filter.
      today = Rescord.Accounts.today(context.organisation)
      month = "from=#{Date.beginning_of_month(today)}&to=#{today}"
      pdf = session |> href(main() |> link(~r/^Report of .* as PDF$/))
      assert String.ends_with?(pdf, "reports/expenses.pdf?#{month}")

      october =
        context.conn
        |> open(context.path <> "?incurred_on=2026-10-01,2026-10-31")
        |> href(main() |> link("Report of 1 October 2026 to 31 October 2026 as PDF"))

      assert String.ends_with?(october, "reports/expenses.pdf?from=2026-10-01&to=2026-10-31")
    end

    test "holds the expenses of one resident", context do
      biscuit = resident!(context.lists, context.admin)
      expense!(context, %{resident_id: biscuit.id})
      expense!(context, %{description: "Fuel"})

      session =
        context.conn
        |> open(context.path <> "?resident=#{biscuit.id}")
        |> assert_has(main() |> status(), text: "Only the expenses for")
        |> assert_has(expense_row("Vet consult for Biscuit"))
        |> refute_has(main(), text: "Fuel")

      # A new expense from here is an expense of the resident (ADR 0111).
      assert href(session, main() |> link("Record an expense")) ==
               context.path <> "/new?resident=#{biscuit.id}"
    end
  end

  describe "the form" do
    test "records an expense with a receipt, and it waits for a decision", context do
      context.conn
      |> open(context.path <> "/new")
      |> assert_has(amount())
      # A member names no other member.
      |> refute_has(main() |> field("Another member paid"))
      |> upload("Choose files, or take a photo", file!(context, "invoice.pdf", pdf()))
      |> assert_has(main() |> group("Receipts") |> item(~r/^invoice\.pdf\b/))
      |> choose("I paid, and Wattle Creek pays me back")
      |> fill_expense(context,
        "Amount, in Australian dollars": "58.25",
        "Paid to": "Creekside Fuel",
        "What it was for": "Fuel for the transfer of Pip",
        category: "Transport"
      )
      |> click(button("Send for a decision"))
      |> assert_has(status(), text: "The expense is recorded. It waits for a decision.")
      |> assert_has(card(), text: "$58.25")
      |> assert_has(receipts() |> link(~r/^invoice\.pdf\b/))

      {:ok, [expense]} = Expenses.report(%{}, context.options)
      assert expense.amount == Money.new(:AUD, "58.25")
      assert expense.payer_id == context.sam.id
      assert expense.receipt_count == 1
    end

    test "says what is wrong, and keeps what the person typed", context do
      session =
        context.conn
        |> open(context.path <> "/new")
        |> fill_expense(context,
          "Amount, in Australian dollars": "12,50",
          "Paid to": "Creekside Fuel",
          "What it was for": "Fuel",
          category: "Transport"
        )
        |> click(button("Send for a decision"))
        |> assert_has(main() |> alert())

      assert value(session, main() |> field("Paid to")) == "Creekside Fuel"
      assert {:ok, []} = Expenses.report(%{}, context.options)
    end

    test "a person who manages records an expense of another member, and one of the organisation",
         context do
      facts = [
        "Amount, in Australian dollars": "20",
        "Paid to": "Creekside Produce",
        "What it was for": "Hay",
        category: "Feed"
      ]

      context.admin_conn
      |> open(context.path <> "/new")
      |> choose("Another member paid")
      |> select("Member who paid", option: "kim@example.org")
      |> fill_expense(context, facts)
      |> click(button("Send for a decision"))
      |> assert_has(card() |> definition("Paid by"), text: "kim@example.org")

      context.admin_conn
      |> open(context.path <> "/new")
      |> choose("Wattle Creek paid")
      |> fill_expense(context, facts)
      |> click(button("Send for a decision"))
      |> assert_has(status(), text: "The expense is recorded and approved.")
    end

    test "changes an expense that was declined, and sends it again", context do
      expense = expense!(context)
      Expenses.decline_expense!(expense, "Which clinic?", context.admin)

      session =
        context.conn
        |> open(context.path <> "/#{expense.id}/edit")
        |> assert_has(main() |> status(), text: "Which clinic?")

      assert value(session, amount()) == "186.00"

      session
      |> fill_in("Paid to", with: "Southside Vet")
      |> fill_in("Amount, in Australian dollars", with: "190")
      |> click(button("Save and send for a decision"))
      |> assert_has(status(), text: "The expense is corrected. It waits for a decision.")

      assert read!(context, expense).state == :submitted
      assert read!(context, expense).payee == "Southside Vet"
    end

    test "does not open for an expense that is decided, or for the expense of another member",
         context do
      expense = expense!(context)
      Expenses.approve_expense!(expense, context.admin)
      of_kim = expense!(context, %{}, actor: context.kim, tenant: context.organisation)

      for path <- ["/#{expense.id}/edit", "/#{of_kim.id}/edit", "/#{of_kim.id}"] do
        context.conn |> visit(context.path <> path) |> assert_path(context.path)
      end
    end
  end

  describe "the page of an expense" do
    test "shows the member the facts, and no decision", context do
      expense = expense!(context, %{note: "After hours"})
      receipt = receipt!(context, expense)

      session =
        context.conn
        |> open(context.path <> "/#{expense.id}")
        |> assert_has(main(), text: "Expense #{expense.number}")
        |> assert_has(card(), text: "$186.00")
        |> assert_has(card() |> definition("Note"), text: "After hours")
        |> assert_has(history(), text: "recorded the expense.")
        |> assert_has(history(), text: "added the receipt invoice.pdf.")
        |> assert_has(main() |> link("Correct"))
        |> refute_has(main() |> region("Decision"))
        |> refute_has(main() |> region("Payment"))

      assert href(session, receipts() |> link(~r/^invoice\.pdf\b/)) ==
               "/o/#{context.organisation.short_name}/receipts/#{receipt.id}"
    end

    test "a person who manages approves, records the payment and opens the decision again",
         context do
      expense = expense!(context)
      payment = main() |> region("Payment")

      context.admin_conn
      |> open(context.path <> "/#{expense.id}")
      |> click(main() |> region("Decision") |> button("Approve"))
      |> assert_has(status(), text: "The expense is approved.")
      |> assert_has(card(), text: "To pay back")
      |> assert_has(payment, text: "Wattle Creek owes sam@example.org")
      |> within(payment, fn form ->
        form
        |> fill_in("Date of the payment", with: Date.to_iso8601(context.today))
        |> fill_in("Reference (optional)", with: "EXP-1")
        |> click_button("Record the payment")
      end)
      |> assert_has(status(), text: "The payment is recorded.")
      |> assert_has(card(), text: "Paid back")
      |> assert_has(card(), text: "with the reference EXP-1")
      |> tap(fn _session -> assert read!(context, expense).state == :reimbursed end)
      |> click(main() |> details("Open the decision again") |> button("Open the decision again"))
      |> assert_has(status(), text: "The expense waits for a decision again.")
      |> assert_has(history(), text: "opened the decision again.")

      assert read!(context, expense).state == :submitted
    end

    test "a person who manages declines with a reason, which the member reads", context do
      expense = expense!(context)
      path = context.path <> "/#{expense.id}"

      context.admin_conn
      |> open(path)
      |> within(main() |> region("Decision") |> details("Decline"), fn form ->
        form
        |> fill_in("Reason", with: "The receipt is missing")
        |> click_button("Decline the expense")
      end)
      |> assert_has(status(), text: "The expense is declined.")

      context.conn
      |> open(path)
      |> assert_has(card() |> status(), text: "declined the expense: The receipt is missing")
      |> assert_has(card(), text: "Declined")
    end

    test "says so when another person decided a moment before", context do
      expense = expense!(context)
      session = open(context.admin_conn, context.path <> "/#{expense.id}")
      Expenses.decline_expense!(expense, "No", actor: context.root, tenant: context.organisation)

      session
      |> click(main() |> region("Decision") |> button("Approve"))
      |> assert_has(alert(), text: "Another person changed the expense a moment ago.")

      assert read!(context, expense).state == :declined
    end

    test "the member adds a receipt and takes it off, and withdraws the expense", context do
      expense = expense!(context)

      session =
        context.conn
        |> open(context.path <> "/#{expense.id}")
        |> upload(
          "Choose files, or take a photo",
          file!(context, "receipt.jpg", photo(gps: true))
        )
        |> click(receipts() |> details("Add a receipt") |> button("Add the receipts"))
        |> assert_has(status(), text: "The receipt is added.")

      {:ok, [receipt]} = Expenses.receipts_of(expense.id, context.options)

      assert src(session, receipts() |> image("receipt.jpg, a photo")) ==
               "/o/#{context.organisation.short_name}/receipts/#{receipt.id}/thumbnail"

      session
      |> click(
        receipts()
        |> details("Take off receipt.jpg")
        |> button("Take off the file receipt.jpg")
      )
      |> assert_has(status(), text: "The receipt is taken off.")
      |> assert_has(receipts(), text: "The expense has no receipt.")
      |> click(details("Withdraw") |> button("Withdraw the expense"))
      |> assert_has(status(), text: "The expense is withdrawn.")

      assert {:ok, nil} = Expenses.expense(expense.id, context.admin)
    end

    test "says why a file did not go in", context do
      expense = expense!(context)

      context.conn
      |> open(context.path <> "/#{expense.id}")
      |> upload(
        "Choose files, or take a photo",
        file!(context, "fake.pdf", "not a file that Rescord takes")
      )
      |> click(receipts() |> details("Add a receipt") |> button("Add the receipts"))
      |> assert_has(alert(), text: "fake.pdf")
      |> assert_has(alert(), text: "is not a photo or a PDF")

      assert {:ok, []} = Expenses.receipts_of(expense.id, context.options)
    end

    test "refuses a PDF that the virus scan finds harmful (issue 37)", context do
      address = Rescord.FakeClamd.start({:found, "Win.Test.EICAR_HDB-1"})

      {:ok, _settings} =
        Rescord.Storage.Scan.save_settings(%{scan_on: true, address: address}, actor: root!())

      expense = expense!(context)

      session =
        context.conn
        |> open(context.path <> "/#{expense.id}")
        |> upload("Choose files, or take a photo", file!(context, "invoice.pdf", pdf()))

      ExUnit.CaptureLog.capture_log(fn ->
        session
        |> click(receipts() |> details("Add a receipt") |> button("Add the receipts"))
        |> assert_has(alert(), text: "holds something that the virus scan found harmful")
      end)

      assert {:ok, []} = Expenses.receipts_of(expense.id, context.options)
    end
  end

  describe "the file of a receipt" do
    test "goes to the person of the expense and to a person who manages, in a sandbox", context do
      expense = expense!(context)
      paper = receipt!(context, expense)
      photo = receipt!(context, expense, "receipt.jpg", jpeg())
      base = "/o/#{context.organisation.short_name}/receipts"

      for conn <- [context.conn, context.admin_conn] do
        conn = get(conn, "#{base}/#{paper.id}")
        assert response(conn, 200) == pdf()
        assert get_resp_header(conn, "content-type") == ["application/pdf"]
        assert get_resp_header(conn, "cache-control") == [RescordWeb.FileCache.kept()]
        assert [policy] = get_resp_header(conn, "content-security-policy")
        assert policy =~ "sandbox"
        assert [disposition] = get_resp_header(conn, "content-disposition")
        assert disposition =~ ~s(filename="invoice.pdf")
      end

      conn = get(context.conn, "#{base}/#{photo.id}/thumbnail")
      assert response(conn, 200)
      assert get_resp_header(conn, "content-type") == ["image/webp"]

      # A PDF has no thumbnail.
      assert get(context.conn, "#{base}/#{paper.id}/thumbnail").status == 404
    end

    test "does not go to another member, to an outsider, or with no sign-in", context do
      expense = expense!(context)
      receipt = receipt!(context, expense)
      path = ~p"/o/#{context.organisation.short_name}/receipts/#{receipt.id}"
      other = organisation!(context.root, "Other")
      {_, outsider} = member!(other, :administrator, context.root)

      assert get(sign_in(build_conn(), context.kim), path).status == 404
      assert get(sign_in(build_conn(), outsider), path).status == 404
      assert get(build_conn(), path).status in [302, 404]
      assert get(context.conn, path <> "x").status == 404
    end
  end

  describe "the CSV file" do
    test "holds the expenses of the list, with words, a number and the code of the currency",
         context do
      biscuit = resident!(context.lists, context.admin)
      expense = expense!(context, %{resident_id: biscuit.id, description: "=SUM(A1) consult"})
      receipt!(context, expense)
      Expenses.approve_expense!(expense, context.admin)
      expense!(context, %{description: "Fuel"}, actor: context.kim, tenant: context.organisation)

      conn = get(context.admin_conn, context.path <> ".csv")
      body = response(conn, 200)
      assert [type] = get_resp_header(conn, "content-type")
      assert type =~ "text/csv"
      assert [disposition] = get_resp_header(conn, "content-disposition")
      assert disposition =~ "expenses-#{context.organisation.short_name}-"

      assert "﻿" <> csv = body
      [header | rows] = String.split(csv, "\r\n", trim: true)
      assert header == Enum.join(ExpenseWords.csv_header(), ",")
      assert length(rows) == 2

      row = Enum.find(rows, &(&1 =~ "consult"))
      # A text that a spreadsheet would run as a formula has a ' before it.
      assert row =~ "'=SUM(A1) consult"

      assert row =~
               ",Northside Vet Clinic,Veterinary,Biscuit,member,sam@example.org,186.00,,AUD,To pay back,"

      assert row =~ "robin@example.org"
      assert String.ends_with?(row, ",1")

      # The limits of the list hold the file too.
      limited = response(get(context.admin_conn, context.path <> ".csv?status=to_pay_back"), 200)
      assert limited =~ "consult"
      refute limited =~ "Fuel"

      # A member gets their own expenses.
      own = response(get(context.conn, context.path <> ".csv"), 200)
      assert own =~ "consult"
      refute own =~ "Fuel"
    end

    test "does not go to an outsider, or with no sign-in", context do
      other = organisation!(context.root, "Other")
      {_, outsider} = member!(other, :administrator, context.root)

      assert get(sign_in(build_conn(), outsider), context.path <> ".csv").status == 404
      assert get(build_conn(), context.path <> ".csv").status in [302, 404]
    end
  end

  describe "the tax in the amount" do
    defp name_the_tax!(context, name \\ "GST") do
      Accounts.set_organisation_tax_name!(context.organisation, name,
        actor: context.administrator
      )
    end

    defp save_tax_name(session, name) do
      within(session, tax(), fn form ->
        form |> fill_in("Name of the tax", with: name) |> click_button("Save the name")
      end)
    end

    test "an administrator names the tax on the settings page, and a member only reads it",
         context do
      path = ~p"/o/#{context.organisation.short_name}/settings"

      context.conn
      |> open(path)
      |> assert_has(tax(), text: "The expenses record no tax.")
      |> refute_has(tax() |> field("Name of the tax"))

      session =
        context.admin_conn
        |> open(path)
        |> save_tax_name(" GST ")
        |> assert_has(status(), text: "An expense can hold its GST now.")

      assert value(session, tax() |> field("Name of the tax")) == "GST"

      # A name that is too long stays out, and the page says why. The field
      # takes 12 letters at most, so only a forged event sends it.
      session
      |> unwrap(
        &render_submit(&1, "save_tax_name", %{"tax" => %{"name" => "Goods and services tax"}})
      )
      |> assert_has(tax() |> alert(), text: "12")

      assert Accounts.tax_name_of("org_#{context.organisation.id}") == "GST"

      session
      |> save_tax_name("")
      |> assert_has(status(), text: "The expenses record no tax now.")
    end

    test "the form has the field only while the organisation names a tax", context do
      context.conn
      |> open(context.path <> "/new")
      |> refute_has(main() |> field(~r/in the amount \(optional\)$/))

      name_the_tax!(context)
      tax_field = main() |> field("GST in the amount (optional)")

      facts = [
        "Amount, in Australian dollars": "58.25",
        "GST in the amount (optional)": "60",
        "Paid to": "Creekside Fuel",
        "What it was for": "Fuel for the transfer of Pip",
        category: "Transport"
      ]

      session =
        context.conn
        |> open(context.path <> "/new")
        |> fill_expense(context, facts)
        |> click(button("Send for a decision"))
        |> assert_has(main() |> alert(), text: "must not be more than the amount")

      assert value(session, tax_field) == "60"

      session
      |> fill_in("GST in the amount (optional)", with: "5.30")
      |> click(button("Send for a decision"))
      |> assert_has(card() |> definition("GST in the amount"), text: "$5.30")
      # A member does not correct the tax of a decided expense.
      |> refute_has(main() |> details("Correct the GST"))

      {:ok, [expense]} = Expenses.report(%{}, context.options)
      assert Money.equal?(expense.tax, Money.new(:AUD, "5.30"))

      # The form of a change holds the tax, and an empty field clears it.
      session = open(context.conn, context.path <> "/#{expense.id}/edit")
      assert value(session, tax_field) == "5.30"

      session
      |> fill_in("GST in the amount (optional)", with: "")
      |> click(button("Save and send for a decision"))
      |> assert_has(status(), text: "The expense is corrected.")

      assert read!(context, expense).tax == nil
    end

    test "a person who manages corrects the tax of a decided expense", context do
      expense = expense!(context)
      Expenses.approve_expense!(expense, context.admin)
      path = context.path <> "/#{expense.id}"
      correct = main() |> details("Correct the GST")
      label = "GST in the amount, in Australian dollars"

      # With no name of a tax, the page has no tax.
      context.admin_conn
      |> open(path)
      |> refute_has(main() |> details(~r/^Correct the/))
      |> refute_has(main(), text: "in the amount")

      name_the_tax!(context)

      session =
        context.admin_conn
        |> open(path)
        |> within(correct, fn form ->
          form |> fill_in(label, with: "200") |> click_button("Save the GST")
        end)
        |> assert_has(main() |> alert(), text: "must not be more than the amount")
        |> within(correct, fn form ->
          form |> fill_in(label, with: "16.91") |> click_button("Save the GST")
        end)
        |> assert_has(status(), text: "The tax in the amount is saved.")
        |> assert_has(card() |> definition("GST in the amount"), text: "$16.91")
        |> assert_has(history(), text: "corrected the tax in the amount.")

      assert value(session, correct |> field(label)) == "16.91"

      expense = read!(context, expense)
      assert Money.equal?(expense.tax, Money.new(:AUD, "16.91"))
      assert expense.state == :approved

      # The member of the expense reads the tax, and has no form for it.
      context.conn
      |> open(path)
      |> assert_has(card() |> definition("GST in the amount"), text: "$16.91")
      |> refute_has(correct)

      # The CSV file has the tax as a number, between the amount and the currency.
      csv = response(get(context.admin_conn, context.path <> ".csv"), 200)
      assert csv =~ ",186.00,16.91,AUD,To pay back,"
    end
  end

  describe "the currency on the settings page" do
    test "an administrator changes it, and a member only reads it", context do
      path = ~p"/o/#{context.organisation.short_name}/settings"

      context.conn
      |> open(path)
      |> assert_has(currency(), text: "The currency of the amounts is Australian Dollar (AUD)")
      |> refute_has(currency() |> field("Currency of a new expense"))

      context.admin_conn
      |> open(path)
      |> within(currency(), fn form ->
        form
        |> select("Currency of a new expense", option: "New Zealand Dollar (NZD)")
        |> click_button("Save the currency")
      end)
      |> assert_has(status(), text: "A new expense is in NZD now.")
      |> assert_has(currency(), text: "The currency of the amounts is New Zealand Dollar (NZD)")
    end
  end
end
