# ADR 0137: The bar of chosen rows, and a saved view for each member

Status: accepted. Issue 49 is the design; the maintainer kept each of its
judgement calls, and confirmed call 7, the view on the server
(28 November 2026). It amends ADR 0127, whose two buttons move into the
bar, and ADR 0105, whose erasure forgets the saved views too. This
record holds what is built: the bar on the tasks of a day (parts 1 to 5
of the issue), on the residents (part 6), and the saved view of a list
(part 7).

## Context

ADR 0127 put a choice of rows on the tasks of a day, with Cinder's
`selectable` and two `:bulk_action` slots. Cinder 0.18.1 drew the two
buttons in its own toolbar above the table, which no rule of Rescord's
CSS placed: on a phone, where a table is a list of cards (ADR 0061), the
buttons were out of sight after the first scroll, and the flash at the
foot of a phone had no rule beside them.

## Decision

### What Cinder 0.18.1 gives the page

The build read `deps/cinder` first:

- `on_selection_change={:event}` sends the page
  `{:event, %{selected_ids: MapSet, selected_count:, component_id:, action:}}`
  at each toggle, "all on this page", clear, removal, and when the query
  of the collection changes. `on_query_change={:event}` sends
  `{:event, %{query:, count:, id:}}` after each read, with the query that
  Cinder ran, with its filters, search and sort and without its page.
- Cinder keeps the choice across a change of a filter, the search, the
  sort and the page, and a read again does not prune it. It clears it
  when the `query` struct changes, so the page makes the query once for
  each address: a query made again in a render is another struct, and
  cleared the choice at each render of the page.
- No function changes the choice from the page. `Cinder.Update.remove_items/3`
  drops rows from the data too.
- A collection with no `:bulk_action` slot draws no toolbar.
  `Cinder.BulkActionExecutor.execute/2` is public, and narrows the query
  of the collection to the chosen ids, as a bulk action of Cinder does.

### The bar

1. **`RescordWeb.Choice`** holds the ids in the assign `chosen`, from
   `on_selection_change`. It runs an action of the bar with
   `BulkActionExecutor.execute/2`, as the person of the page, so a forged
   id outside the query does nothing. It changes Cinder's choice with
   `send_update(Cinder.LiveComponent, id: ..., selected_ids: ...)`, the
   assign under which Cinder keeps it and sends it: the page tests of the
   choice fail when a version of Cinder renames it.
2. **`<.chosen_bar>`** in `CoreComponents`: a `section[data-chosen-bar]`
   named for its list ("Chosen tasks") at the end of the section of the
   collection, drawn only while a row is chosen, with the count
   (`Locale.count/3`, "3 tasks chosen"), **Clear the choice**, and the
   actions. Cinder's toolbar is not drawn: the collection has no
   `:bulk_action` slot.
3. **Its place.** `position: sticky; inset-block-end: 0` inside the
   section, at each width: at the foot of the screen while the list
   shows, and under the last row after it. On a phone it has two rows,
   the count with Clear and then the actions side by side, each `--tap`
   high; from 40rem one row. Its height is the token `--chosen-bar`.
4. **The flash.** While a bar shows, the flash group of a phone sits
   above it (`:root:has([data-chosen-bar])`); on a wide screen it stays in
   the top corner. The root has `scroll-padding-block-end:
   var(--chosen-bar)`, so a focused box is never under the bar
   (WCAG 2.4.11). An action clears the choice, so its status shows alone.
5. **The box in a card.** `vendor.css` draws the box of Cinder 44px
   square, with a box of 24px in its middle, at the start of the line of
   the title (the system box comes back in forced colours). The header of
   a table with a box stays on a phone, as a header with a sort does, and
   says "Choose all on this page" beside its box. The rules of ADR 0127 on
   the box move from `elements.css` to `vendor.css`, the layer of the
   markup of a dependency.
6. **The rules of a choice.** A new address (a filter, the search, the
   sort, the page, the day) clears the choice. After each read, the page
   asks the domain which chosen rows the query still holds and can still
   be chosen (`Rescord.Tasks.choosable/2`), and the others leave the
   choice. The choice is not in the address. A refused action keeps it.

### The tasks

The buttons of ADR 0127 are "Mark done" and "Take" in the bar: the bar
says the count, and two short words fit side by side on a screen of
320px. After a press the status says "Marked 3 tasks done.", the choice
is cleared, and the focus goes to the heading of the list, as before.

### The residents

- The collection of the residents is `selectable` when the role can put
  a resident in a group or move it. Its query is made in `handle_params`,
  once for each address, and again after an action: it holds the instant
  of the read.
- Two actions, each a `<details name="chosen-action">` in the bar whose
  form opens above it: **Put in a group**, a select of the open groups
  and "Put the 3 residents in the group"; **Move**, a select of the
  locations as a tree, **When** (empty for now, as on the page of a
  location), with the hint of ADR 0108, and "Move the 3 residents".
- `Rescord.Residents.put_in_group/3` (the action `:put_in_group` of
  `GroupMember`) and `Rescord.Locations.place_residents/4` (the action
  `:place_residents` of `Placement`) are generic actions with a grant of
  their own, in the powers `residents` and `placements`, so the policy
  sweep (ADR 0063) holds them. Each calls the single act for each
  resident (`:join`, and `Locations.settle/3`, which moves a placement or
  makes one) in one `Ash.transact/3` with one correlation id (ADR 0101),
  so the policies, the paper trail and the checks of one resident stay.
  They take at most 200 ids (ADR 0115).
- A resident that is in the group already is left out and counted:
  "Put 2 residents in Litter 4. 1 was in it already."
- All or nothing. A refusal of Ash for one resident stops the others,
  and `Rescord.Residents.Errors.ResidentRefused` names it: "Biscuit: You
  cannot do that. No resident changed". A refusal of the database itself
  comes at the commit, as a temporal foreign key does for a move to a
  time before a resident was in the register: it rolls back each move,
  and names no resident.
- The page reads the chosen ids again through the query of the list
  (`Rescord.Residents.choosable/2`) before it acts, so a forged id does
  nothing.

### A saved view

- **`Rescord.Accounts.SavedView`**, in the schema of each organisation:
  `user_id`, `list` (`:residents` or `:tasks`), `params` (a map of
  strings) and `updated_at`, with one row for a person and a list (the
  identity `one_list`). It is a setting of one person, as a preference of
  the notifications is: not temporal, no paper trail, no archive, and no
  bypass for a root user. A view of one organisation is not seen in
  another, by the schema.
- **`params`** are the names of the address that Cinder writes for the
  list (ADR 0084). `:save` keeps only the names of
  `SavedView.names/1`, each with a value that is text and not empty:
  the filters, `search`, `sort` and `page_size`, never `page`, `day` or
  `view`. It refuses more than 20 names or a value of more than 200
  characters (ADR 0115). A value that is gone later, such as a retired
  species, is ignored by Cinder, so a view never breaks a page.
- **`:save`** is an upsert on `one_list`, with the actor as the person;
  `:forget` deletes. `Rescord.Accounts.saved_view/2` reads the view of
  the actor for a list. The grants are in the reads of each role
  (`Rescord.Accounts.Grants`): each member reads and forgets their own
  rows, with the scope `:own`, and saves their own view, whatever their
  powers. The policy sweep lists it with the resources of the members
  alone.
- **The erasure** of a member on request forgets their views, a listener
  of `:member_erased` (ADR 0105). `Rescord.Export` leaves the table out:
  a view is a setting of a member, not a record of the organisation.

## Consequences

- Cinder's `:bulk_action` slots, `on_success` and `on_error` are not used.
  A new version of Cinder is checked with the page tests of the choice.
- A row chosen and the bar are in the accessibility test (ADR 0090), and
  `PhoneTest` holds the bar at 320px: it fits, the flash is above it, and
  the last row shows above it.
