// The keyboard shortcuts (issue 40, ADR 0129).
//
// The markup states each shortcut: a control has `data-shortcut` with its
// keys, such as "n", "/", "[" or the sequence "g t", and a shortcut of one
// key has `aria-keyshortcuts` too, for a screen reader. This module reads
// the attributes of the page and binds nothing else, so a shortcut exists
// only where its control does. `RescordWeb.Shortcuts` has the list that
// the dialog and the colophon show.
//
//   - A letter shortcut runs only while the focus is in no field, a select
//     or a text area, with no Ctrl, Cmd or Alt down, and only while the
//     person has them on (`data-shortcuts="on"` on the main landmark,
//     WCAG 2.1.4). A letter with Shift is no shortcut; "?" needs Shift on
//     many keyboards, so Shift counts for a key that is no letter.
//   - The second key of a sequence comes within 1.5 seconds.
//   - A press on a summary opens its form, and the focus goes to the field
//     where the form starts (`forms.ts`). A press on a field gives it the
//     focus. A press on a link or a button presses it.
//   - Escape closes the open form in a <details> that has the focus, and
//     gives the focus to its summary. It works in a field too, and stays
//     when the letters are off.
//   - A button with `data-opens` opens the dialog of that id, and one with
//     `data-closes` closes it. The dialog has no form: a page test of a
//     page with no form holds that it has none.

const FIELD =
  'input:not([type="checkbox"], [type="radio"], [type="button"], [type="submit"], [type="reset"], [type="file"]), select, textarea, [contenteditable]:not([contenteditable="false"])'

const FIELDS =
  'input:not([type="hidden"], [disabled]), select:not([disabled]), textarea:not([disabled])'

const SEQUENCE_MS = 1500

let pending: {key: string; at: number} | null = null

function on(): boolean {
  return document.querySelector("[data-shortcuts]")?.getAttribute("data-shortcuts") !== "off"
}

function shows(element: Element): boolean {
  if (element.getClientRects().length === 0) return false
  return typeof element.checkVisibility !== "function" || element.checkVisibility({visibilityProperty: true})
}

function bound(keys: string): HTMLElement | null {
  const all = Array.from(document.querySelectorAll<HTMLElement>("[data-shortcut]")).filter(
    (element) => element.dataset.shortcut === keys && !element.matches(":disabled")
  )

  // A link of the site menu is in a closed popover on a phone: it still
  // counts, after a control that the page shows.
  return all.find(shows) ?? all.find((element) => element.matches("a[href]")) ?? null
}

function startsSequence(key: string): boolean {
  return Array.from(document.querySelectorAll<HTMLElement>("[data-shortcut]")).some((element) =>
    (element.dataset.shortcut ?? "").startsWith(`${key} `)
  )
}

function firstField(details: HTMLDetailsElement): HTMLElement | undefined {
  const fields = Array.from(details.querySelectorAll<HTMLElement>(FIELDS)).filter(shows)
  return fields.find((field) => field.hasAttribute("data-start")) ?? fields[0]
}

function press(element: HTMLElement): void {
  if (element instanceof HTMLElement && element.matches("summary")) {
    const details = element.parentElement
    if (!(details instanceof HTMLDetailsElement)) return

    element.focus()
    // The toggle of an open while the summary has the focus moves the
    // focus to the form (`forms.ts`).
    if (!details.open) return element.click()
    firstField(details)?.focus()
    return
  }

  if (element.matches(FIELD)) {
    element.focus()
    if (element instanceof HTMLInputElement) element.select()
    return
  }

  element.click()
}

// Escape in a form that opened in a <details>: the form closes, and the
// focus goes back to the summary that opened it.
function closeForm(event: KeyboardEvent): void {
  const target = event.target
  if (!(target instanceof Element) || target.closest("dialog, [popover]")) return

  const details = target.closest("details[open]")
  const summary = details?.querySelector<HTMLElement>(":scope > summary")
  if (!(details instanceof HTMLDetailsElement) || !summary || target === summary) return
  if (!details.querySelector("form")) return

  event.preventDefault()
  details.open = false
  summary.focus()
}

/** Listens, on the whole page, for the keys of a shortcut. */
export function listen(target: Document = document): void {
  target.addEventListener("keydown", (event: KeyboardEvent) => {
    if (event.defaultPrevented || event.isComposing || event.repeat) return

    if (event.key === "Escape") return closeForm(event)
    if (event.ctrlKey || event.metaKey || event.altKey) return
    if (event.target instanceof Element && event.target.closest(FIELD)) return
    if (/^[a-z]$/i.test(event.key) && event.shiftKey) return
    if (!on()) return
    // A dialog of the page has the keys of its own.
    if (document.querySelector("dialog[open]")) return

    const now = performance.now()
    const keys = pending && now - pending.at < SEQUENCE_MS ? `${pending.key} ${event.key}` : event.key
    pending = null

    const element = bound(keys)
    if (element) {
      event.preventDefault()
      press(element)
      return
    }

    if (keys === event.key && startsSequence(event.key)) {
      event.preventDefault()
      pending = {key: event.key, at: now}
    }
  })

  target.addEventListener("click", (event: MouseEvent) => {
    const closer = event.target instanceof Element ? event.target.closest<HTMLElement>("[data-closes]") : null
    const shown = closer && document.getElementById(closer.dataset.closes ?? "")
    if (shown instanceof HTMLDialogElement) return shown.close()

    const opener = event.target instanceof Element ? event.target.closest<HTMLElement>("[data-opens]") : null
    const dialog = opener && document.getElementById(opener.dataset.opens ?? "")
    if (!(dialog instanceof HTMLDialogElement) || dialog.open) return

    dialog.showModal()
  })
}
