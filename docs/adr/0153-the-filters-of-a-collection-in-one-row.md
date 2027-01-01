# ADR 0153: The filters of a collection take one row

Status: accepted (the maintainer, 1 January 2027: the filter block looked
chunky on the tasks page).

## Context

The block that Cinder draws has a heading, one column for each filter at
14rem or more, and a button that clears a filter beside each field. On the
tasks page it was taller than the list that it filtered, and on a phone it
took most of a screen before the first row.

## Decision

- Each collection draws its search and filters with `filter_block/1` of
  `RescordWeb.CollectionComponents`, in the slot `:controls` of Cinder.
- The heading "Filters" does not show. The group has it as its name, for a
  screen reader.
- On a wide screen the fields stand in one row, and "Clear filters" shows
  only while a filter is on.
- With few filters the fields grow to fill the row, so that a long choice
  stays on one line.
- On a tablet (40rem to 64rem) a field can be 7.75rem wide, not 9rem, so
  that a search and three filters, as on the page of the residents, still
  stand in one row at 744px.
- On a phone only the search shows, beside a button "Filters" that opens
  the rest (`aria-expanded`, with `JS.toggle_attribute`). The button says
  how many filters are on.
- On a phone two short filters share a line, where each has 9rem. A range
  of dates has a line of its own.
- The button that clears one filter stands on the line of its label.
- "Clear filters" stands on the line of the label of the search, above the
  button "Filters" on a phone, so a filter that is on makes the block no
  taller. It is our own button: the one of Cinder says "Clear all", and
  keeps the search. The sign that clears the search is in its field. A
  list with no search has "Clear filters" at the end of the row.
- From 64rem, a list with a filter of two dates, such as the expenses,
  gives the dates 19rem, and the search and the choices share the rest, so
  that they stand in one row at 1024px. On a phone of 360px the two dates
  stand on one line.

## Consequences

- A new collection takes the slot; `RescordWeb.CinderTest` fails without it.
- The form of the filters has the id `<id>-filters`, not the id that Cinder
  gives the form that it draws.
