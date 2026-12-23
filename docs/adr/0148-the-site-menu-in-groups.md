# ADR 0148: The site menu is in groups

Status: accepted (the maintainer asked on 23 December 2026 to group the
items or make the menu less crowded, and chose this from three mockups on
the same day). It changes the menu of ADR 0061.

## Context

On a wide screen the second row of the site menu held the name of the
organisation and eleven parts. With a long name the row wrapped at 1280px,
with "Settings" alone on a third line. On a phone the sheet of the menu was
one list of twelve links.

The two other mockups were four drop-down menus, which put the residents a
second press away, and a side bar, which takes 240px of the width of each
page.

## Decision

- **The parts of each day stay in the bar**: Tasks, Residents, Groups,
  Housing, Inventory and Expenses.
- **The parts of the organisation are under a button "More"** at the end of
  that row: Tools, Reports, Lists, Members and Settings. The list is a
  popover of HTML, as the sheet of a phone is. The button shows the mark of
  the current part when the page is in one of them.
- **The name of the organisation is in the first row**, beside the name of
  the site.
- **A phone shows each group under its name** (Animals, Supplies,
  Organisation), in two columns, with no button "More".
- **The first page of an organisation links only to what the menu does not
  have**, under "Other pages": Routines, Roster and Calendar feeds under
  Tasks, and Roles, Transfers, Partner refuges and Export under
  Organisation. It was a card for each part, and most were in the menu.
  The maintainer asked for it on the same day.
- The markup is one for both: nested lists, each named by its group. A wide
  screen hides the names from the eye alone.

## Consequences

- A part of the organisation is two presses away on a wide screen. It was
  one.
- A new part of the site goes into a group. It goes under "More" unless a
  member uses it each day.
- A browser with anchor positioning puts the list of "More" below its
  button. An older one puts it below the bar, at the end of the page width.
- Whether "More" keeps a part that a member uses often is not measured.
