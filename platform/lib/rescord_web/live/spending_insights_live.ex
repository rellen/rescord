defmodule RescordWeb.SpendingInsightsLive do
  @moduledoc """
  Where the money goes, at `/o/<short name>/insights/spending` (ADR 0126):
  which categories and which residents take the spending?

  For each currency, a tree map of the expenses that are approved or paid
  back in the months that the person chooses: a numbered box for each
  category, whose area is its share, and inside it a box for each of its
  five residents with the most, with the other residents and no resident
  as the rest. The words give the sum, the spending a resident a day over
  the days of residents in care, and the category with the most; a table
  of the categories has the numbers of the boxes, and a table names the
  residents with the most.

  Only a member whose role manages the expenses opens it: a page of each
  expense would show the others only their own (ADR 0082).
  """

  use RescordWeb, :live_view

  import RescordWeb.ChartComponents
  import RescordWeb.InsightComponents

  alias Rescord.{Accounts, Expenses, Residents}
  alias RescordWeb.{Chart, ExpenseWords, JournalWords, Locale}

  # The shape of the tree map: 3 wide to 2 high, as the stylesheet draws it.
  @aspect 1.5

  # The residents of a category with a box of their own.
  @parts 5

  # The residents that the table names.
  @most 10

  @periods [
    {"The last 3 months", "3"},
    {"The last 6 months", "6"},
    {"The last 12 months", "12"},
    {"The last 24 months", "24"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    allowed? = Expenses.role_can?(socket.assigns.role, :expense, :approve)

    socket =
      assign(socket,
        page_title: "Where the money goes",
        allowed?: allowed?,
        periods: @periods,
        parts: @parts
      )

    {:ok, if(allowed?, do: assign_spending(socket, "12"), else: socket)}
  end

  defp assign_spending(socket, months) do
    options = [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]
    today = Accounts.today(socket.assigns.organisation)

    first =
      today |> Date.beginning_of_month() |> Date.shift(month: -(String.to_integer(months) - 1))

    {:ok, spending} = Expenses.spending(first, today, options)
    {:ok, stays} = Residents.stays(options)

    days =
      stays
      |> Residents.in_care_by_day(first, today)
      |> Enum.map(fn {_date, count} -> count end)
      |> Enum.sum()

    assign(socket,
      first: first,
      last: today,
      spending: spending,
      days: days,
      form: to_form(%{"months" => months}, as: :spending)
    )
  end

  @impl true
  def handle_event("view", %{"spending" => %{"months" => months}}, socket) do
    # Only a person who opens the page, and a period of its list.
    if socket.assigns.allowed? and Enum.any?(@periods, fn {_label, value} -> value == months end),
      do: {:noreply, assign_spending(socket, months)},
      else: {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  defp numbered(spending), do: Enum.with_index(spending.categories, 1)

  defp boxes(spending) do
    numbers = Map.new(numbered(spending), fn {category, number} -> {category.id, number} end)
    by_id = Map.new(spending.categories, &{&1.id, &1})

    spending.categories
    |> Enum.map(&{&1.id, &1.total.amount})
    |> Chart.treemap(@aspect)
    |> Enum.flat_map(fn box ->
      category = Map.fetch!(by_id, box.id)

      inside =
        Chart.treemap(parts(category), @aspect, box)
        |> Enum.map(fn
          %{id: {:resident, _id}} = part -> Map.put(part, :kind, "part")
          rest -> Map.put(rest, :kind, "rest")
        end)

      [Map.merge(box, %{kind: "group", number: Map.fetch!(numbers, box.id)}) | inside]
    end)
  end

  # The residents of a category with a box, the other residents together,
  # and no resident.
  defp parts(category) do
    {shown, others} = Enum.split(category.residents, @parts)

    Enum.map(shown, &{{:resident, &1.id}, &1.total.amount}) ++
      [
        {:others,
         others |> Enum.map(& &1.total.amount) |> Enum.reduce(Decimal.new(0), &Decimal.add/2)},
        {:none, if(category.no_resident, do: category.no_resident.amount, else: Decimal.new(0))}
      ]
  end

  defp summary(spending, first, last, days) do
    [top | _] = spending.categories

    "#{ExpenseWords.money(spending.total)} spent in #{Locale.count(spending.count, "expense", "expenses")} " <>
      "from #{Locale.date(first)} to #{Locale.date(last)}. " <>
      "#{label(top)} took the most, #{share(top.total, spending.total)}." <>
      a_day(spending, days)
  end

  defp a_day(_spending, 0), do: ""

  defp a_day(spending, days) do
    each = spending.total |> Money.div!(days) |> Money.round()

    " Over #{Locale.count(days, "day", "days")} of residents in care, that is about " <>
      "#{ExpenseWords.money(each)} a resident a day."
  end

  defp label(%{label: nil}), do: "A category that is not in the list"
  defp label(%{label: label}), do: label

  defp name(nil), do: "A resident with no name"
  defp name(name), do: name

  defp share(%Money{amount: part}, %Money{amount: whole}) do
    percent = part |> Decimal.div(whole) |> Decimal.mult(100) |> Decimal.round(0)

    if Decimal.eq?(percent, 0),
      do: "under 1%",
      else: "#{JournalWords.number(percent)}%"
  end

  defp money_or_none(nil), do: "None"
  defp money_or_none(money), do: ExpenseWords.money(money)

  defp for_residents(category) do
    case category.residents do
      [] ->
        "None"

      residents ->
        residents |> Enum.map(& &1.total) |> Enum.reduce(&Money.add!/2) |> ExpenseWords.money()
    end
  end

  # The residents with the most spending, over each category.
  defp most(spending) do
    spending.categories
    |> Enum.flat_map(& &1.residents)
    |> Enum.group_by(& &1.id)
    |> Enum.map(fn {id, [first | _] = of_resident} ->
      %{
        id: id,
        name: first.name,
        total: of_resident |> Enum.map(& &1.total) |> Enum.reduce(&Money.add!/2)
      }
    end)
    |> Enum.sort_by(& &1.total.amount, {:desc, Decimal})
    |> Enum.take(@most)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      organisation={@organisation}
      inbox={@inbox}
      ruby={@ruby?}
      section={:reports}
    >
      <.header icon={Icons.section(:insights)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/reports"}>Reports</:crumb>
        Where the money goes
        <:subtitle>
          Which categories and which residents take the spending of {@organisation.name}?
        </:subtitle>
      </.header>

      <p :if={!@allowed?}>
        Only a member whose role manages the expenses can see where the money goes. Each other
        member sees their own expenses on the page of the expenses.
      </p>

      <.form
        :if={@allowed?}
        for={@form}
        id="spending-view"
        phx-change="view"
        phx-submit="view"
      >
        <.input field={@form[:months]} type="select" label="Time" options={@periods} />
      </.form>

      <p :if={@allowed? and @spending == []}>
        No expense from {Locale.date(@first)} to {Locale.date(@last)} is approved or paid back.
      </p>

      <section
        :for={spending <- (@allowed? && @spending) || []}
        aria-labelledby={"spending-#{spending.currency}-heading"}
      >
        <h2 id={"spending-#{spending.currency}-heading"}>Spending in {spending.currency}</h2>
        <p>
          A box for each category, numbered as in the table below, whose area is its share of the
          spending of the expenses that are approved or paid back. Inside it, a box for each of
          its {@parts} residents with the most, and the rest: the other residents, and no resident.
        </p>
        <.key items={[{"3", "A resident"}, {"1", "Other residents, or no resident"}]} />
        <.treemap
          id={"treemap-#{spending.currency}"}
          title={"The spending in #{spending.currency} by category and by resident"}
          summary={summary(spending, @first, @last, @days)}
          boxes={boxes(spending)}
        />

        <table id={"categories-#{spending.currency}"}>
          <caption>
            The spending in {spending.currency} of each category, with its number in the tree map
          </caption>
          <thead>
            <tr>
              <th scope="col">Category</th>
              <th scope="col">Spent</th>
              <th scope="col">Share</th>
              <th scope="col">Expenses</th>
              <th scope="col">For residents</th>
              <th scope="col">For no resident</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{category, number} <- numbered(spending)}>
              <th scope="row">{number}. {label(category)}</th>
              <td data-label="Spent">{ExpenseWords.money(category.total)}</td>
              <td data-label="Share">{share(category.total, spending.total)}</td>
              <td data-label="Expenses">{Locale.number(category.count)}</td>
              <td data-label="For residents">{for_residents(category)}</td>
              <td data-label="For no resident">{money_or_none(category.no_resident)}</td>
            </tr>
          </tbody>
        </table>

        <table :if={most(spending) != []} id={"residents-#{spending.currency}"}>
          <caption>The residents with the most spending in {spending.currency}</caption>
          <thead>
            <tr>
              <th scope="col">Resident</th>
              <th scope="col">Spent</th>
              <th scope="col">Share</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={resident <- most(spending)}>
              <th scope="row">
                <.link navigate={~p"/o/#{@organisation.short_name}/residents/#{resident.id}"}>
                  {name(resident.name)}
                </.link>
              </th>
              <td data-label="Spent">{ExpenseWords.money(resident.total)}</td>
              <td data-label="Share">{share(resident.total, spending.total)}</td>
            </tr>
          </tbody>
        </table>
      </section>
    </Layouts.app>
    """
  end
end
