# ADR 0126: Where the money goes

Status: accepted. The ninth chart that is built of issue 36 (its chart
9), which the maintainer chose to build with the other nine on
28 November 2026 (ADR 0116).

## Context

A refuge asks which categories and which residents take its spending.
Expenses have a category, and a resident or none (ADR 0082). A member
reads only their own expenses, so a sum for the organisation is only for
a member who manages the expenses. Rescord converts no currency
(ADR 0082).

## Decision

1. **`Rescord.Expenses.spending/3`** reads, as the actor, the expenses
   that are approved or paid back with a date of payment in a range, with
   `select`, and groups them in Elixir: for each currency the sum, and for
   each category its sum, the sum of each resident and the sum for no
   resident, the greatest first. It adds no two currencies.
2. **`RescordWeb.Chart.treemap/3`** places boxes by the squarified method
   of Bruls, Huizing and van Wijk: the area of a box is its share, and the
   boxes are as near to squares as the method makes them, for a whole of a
   given shape. With a box of the whole, it places the parts of a group in
   that box. A place is a float in percent, as each place of ADR 0080.
3. **`treemap/1`** of `RescordWeb.ChartComponents` draws the boxes as SVG
   with no `viewBox`, in a shape of 3 wide to 2 high that the stylesheet
   holds. A box has no words, which would not fit a small box on a phone:
   a category has a number in a ring, and the table of the categories has
   the same numbers and each value. A resident is a stronger step of the
   ramp than the rest of a category (the other residents, and no
   resident); the key says which.
4. **`RescordWeb.SpendingInsightsLive`** at
   `/o/:organisation/insights/spending` has, for each currency, the tree
   map of the last 3, 6, 12 or 24 months, its words (the sum, the category
   with the most, and the spending a resident a day over the days of
   residents in care of ADR 0118), a table of the categories, and a table
   of the ten residents with the most. Only a member whose role can
   approve an expense opens it: for each other member the page says so
   and reads nothing, and the page of the reports shows no card.

## Consequences

- The five residents with the most in a category have a box each; the
  others are one box, so a category with many residents stays readable.
- A tree map shows no trend over time. A table of the categories by month
  could, later.
- The spending a resident a day divides all the spending, also what was
  for no resident, by the days of all residents in care.
