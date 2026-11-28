# ADR 0129: Keyboard shortcuts that a person sees, learns and turns off

Status: accepted. Issue 40 is the design; the maintainer chose to build it
as designed (28 November 2026), with its six judgement calls as proposed.
It follows the keyboard assessment of ADR 0111.

## Decision

| Keys | What it does | Where |
| --- | --- | --- |
| `?` | Opens the list of the shortcuts | each page |
| `/` | Gives the focus to the search of the first collection | a page with a search |
| `n` | Opens the form of a new record, with the focus on its first field | tasks, residents, groups, measurements, journal, expenses, inventory, housing, routines |
| `g` then `h`, `t`, `r`, `g`, `i`, `e` | Goes to the first page of the organisation, the tasks, the residents, the groups, the inventory, the expenses | each page of an organisation |
| `[` and `]` | The day before and the day after | tasks |
| Ctrl or Cmd with Enter | Sends the form of the text area (ADR 0111) | a form with a text area |
| Escape | Closes the open form in a `<details>` and gives the focus to its summary | a form that opens on the page |

- **The markup states each shortcut.** A control has `data-shortcut` with
  its keys. A shortcut of one key has `aria-keyshortcuts` too, so a screen
  reader says it. `assets/js/shortcuts.ts` reads the attributes of the
  page and binds nothing else, so a shortcut exists only where its control
  does: `n` on a page with no new form does nothing. `cinder_tables.ts`
  gives the search of the first collection its `/`, because Cinder draws
  that field.
- **No shortcut runs while the focus is in a field,** a select or a text
  area, while Ctrl, Cmd or Alt is down, or while a dialog is open. A
  letter with Shift is no shortcut; `?` needs Shift on many keyboards, so
  Shift counts for a key that is no letter. The second key of a sequence
  comes within 1.5 seconds. Escape and Ctrl+Enter work in a field too.
- **The list** is `RescordWeb.Shortcuts`: the dialog that `?` and the
  button "Keyboard shortcuts" of the footer open, and a section of the
  colophon, show the same table. The dialog is `phx-update="ignore"`, so a
  patch does not close it. `RescordWeb.ShortcutsTest` holds the list and
  the `data-shortcut` of the code to each other.
- **The off switch** is the setting `keyboard_shortcuts?` of the user
  (`Rescord.Accounts.User`, on by default, migration
  `20261128161341_keyboard_shortcuts`), on the page of the notifications
  of the person, under "Keyboard shortcuts". The action
  `set_keyboard_shortcuts` changes only the record of the actor. The main
  landmark of each page has `data-shortcuts="on"` or `"off"`, and the
  module reads it. The switch turns off the letter shortcuts only
  (WCAG 2.1.4); Escape and Ctrl+Enter stay.

## What differs from issue 40

- A sequence is `data-shortcut="g t"` with **no** `aria-keyshortcuts`:
  ARIA reads a space in that attribute as a choice of two shortcuts, `g`
  or `t`, not as one key after another. The dialog and the colophon list
  the sequences.
- The calendar has no day to go to (it is the page of the calendar
  feeds), so `[` and `]` are on the tasks alone.
- `n` is on the new forms of housing and routines too: the design named
  "the first new form of the page".
- On a phone the header of a table is out of sight, so its checkbox
  "Choose all on this page" (ADR 0127) is not shown there; each row keeps
  its own.

## Consequences

- A person who uses a screen reader in focus mode, or voice control, and
  finds that a letter does something, turns the letters off once for each
  device.
- A new control with a shortcut needs its entry in `RescordWeb.Shortcuts`,
  or `RescordWeb.ShortcutsTest` fails.
