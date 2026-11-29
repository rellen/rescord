// The forms of a person who types (ADR 0111).
//
//   - A form that the server refused gives the focus to its first field
//     with a problem (`showProblem`, after each patch).
//   - A form in a <details>: when a person opens it from its summary, the
//     focus goes to its first field, so they type at once. A <details>
//     that LiveView opens again after a patch (ADR 0031) keeps the focus
//     where it is: only a toggle while its summary has the focus counts. A
//     field with `data-start` comes before the first one.
//   - Ctrl or Cmd with Enter in a text area sends its form, as Enter does in
//     a field of one line. The form of Ruby sends on Enter alone (ADR 0069).

const FIELDS =
  'input:not([type="hidden"], [disabled]), select:not([disabled]), textarea:not([disabled])'

function shows(element: Element): boolean {
  if (element.getClientRects().length === 0) return false
  return typeof element.checkVisibility !== "function" || element.checkVisibility({visibilityProperty: true})
}

/** Listens, on the whole page, for an open of a form and for Ctrl+Enter. */
export function listen(target: Document = document): void {
  // A toggle does not bubble, so the page hears it on the way down.
  target.addEventListener(
    "toggle",
    (event: Event) => {
      const details = event.target
      if (!(details instanceof HTMLDetailsElement) || !details.open) return

      const summary = details.querySelector(":scope > summary")
      if (!summary || target.activeElement !== summary) return

      const form = Array.from(details.querySelectorAll("form")).find((form) => form.closest("details") === details)
      // A form names the field where the work starts with `data-start`, such
      // as the first value of the form of a group (issue 39).
      const fields = form ? Array.from(form.querySelectorAll<HTMLElement>(FIELDS)).filter(shows) : []
      const field = fields.find((field) => field.hasAttribute("data-start")) ?? fields[0]
      field?.focus()
    },
    true
  )

  target.addEventListener("keydown", (event: KeyboardEvent) => {
    if (event.key !== "Enter" || !(event.ctrlKey || event.metaKey) || event.isComposing) return

    const field = event.target
    if (!(field instanceof HTMLTextAreaElement) || !field.form) return

    event.preventDefault()
    field.form.requestSubmit()
  })
}

// The form that a person sent last, and when.
let sent: {form: HTMLFormElement; at: number} | null = null

/** Notes each form that a person sends, for `showProblem`. */
export function watch(target: Document = document): void {
  target.addEventListener(
    "submit",
    (event: Event) => {
      if (event.target instanceof HTMLFormElement) sent = {form: event.target, at: performance.now()}
    },
    true
  )
}

/**
 * Runs after a patch. When the server refused the form that the person
 * just sent, the first field with a problem (`aria-invalid`) takes the
 * focus, so the person hears it and types at once. A problem with no field
 * is scrolled into sight. Nothing moves when the person went on elsewhere.
 */
export function showProblem(): void {
  const last = sent
  sent = null

  if (!last || !last.form.isConnected || performance.now() - last.at > 10000) return

  const active = document.activeElement
  if (active && active !== document.body && !last.form.contains(active)) return

  const wrong = Array.from(last.form.querySelectorAll<HTMLElement>('[aria-invalid="true"]')).find(shows)

  if (wrong) {
    wrong.focus()
    return
  }

  const alert = Array.from(document.querySelectorAll<HTMLElement>('main [role="alert"]')).find(shows)
  alert?.scrollIntoView({block: "nearest"})
}

// ---------------------------------------------------------------------------
// The words that a person typed and has not sent (issue 48).
//
// The server keeps the values of each form with `phx-change`, and LiveView
// sends them again after a reconnect. Two cases are left: a form in a row of
// a collection, which Cinder draws after the page joins, and a page that a
// person leaves by live navigation and comes back to with Back. So this
// module keeps a copy of each form that a person typed in and has not sent,
// in a variable of the tab: never in `localStorage` or `sessionStorage`,
// because a refuge often shares a tablet. A full load or a closed tab ends
// the copy.
//
//   - `remember` keeps the text fields of a form at each input.
//   - A send forgets the copy when the server answers it: LiveView takes
//     `phx-submit-loading` off the form.
//   - `giveBack` runs after each patch: a form of the copy whose text fields
//     are all empty gets the words back, with an `input` and a `blur` event,
//     so that the server keeps them too.
//   - `interrupted` marks a form whose send had no answer when the
//     connection dropped. The form then shows the line of the template
//     `#sent-unsure`, and keeps its copy, until it is sent again.

const TEXT =
  'textarea, input:not([type]), input[type="text"], input[type="search"], ' +
  'input[type="email"], input[type="url"], input[type="tel"]'

type Copy = {names: string[]; values: string[]}

// The copies, by the path of the page and the id of the form.
const copies = new Map<string, Copy>()

// The forms that were sent and have no answer yet, by their key.
const sending = new Map<string, HTMLFormElement>()

// The keys of the forms whose send had no answer when the connection dropped.
const unsure = new Set<string>()

// The ids of the forms that the server emptied, while LiveView still holds
// them after their send.
const clearing = new Set<string>()

// Who wants to know when the forms that are not sent change: `leave.ts`.
const listeners: Array<() => void> = []

function key(form: HTMLFormElement): string {
  return `${window.location.pathname}#${form.id}`
}

/**
 * Whether a form keeps a copy: a form of the page with an id, that is not a
 * filter of a collection, and that does not say `data-draft="none"`.
 */
export function counts(form: HTMLFormElement | null): form is HTMLFormElement {
  return (
    form !== null &&
    form.id !== "" &&
    form.closest("main") !== null &&
    form.getAttribute("data-draft") !== "none" &&
    form.getAttribute("phx-change") !== "filter_change"
  )
}

function textFields(form: HTMLFormElement): Array<HTMLInputElement | HTMLTextAreaElement> {
  return Array.from(form.querySelectorAll<HTMLInputElement | HTMLTextAreaElement>(TEXT)).filter(
    (field) => field.form === form && !field.disabled
  )
}

function changed(): void {
  for (const listener of listeners) listener()
}

/** Calls `listener` each time the forms that are not sent change. */
export function onChange(listener: () => void): void {
  listeners.push(listener)
}

function remember(form: HTMLFormElement): void {
  const fields = textFields(form)
  const values = fields.map((field) => field.value)

  if (values.every((value) => value.trim() === "")) copies.delete(key(form))
  else copies.set(key(form), {names: fields.map((field) => field.name), values})

  changed()
}

/**
 * The forms of this page that hold words that a person typed and did not
 * send: the forms that `leave.ts` asks about.
 */
export function unsent(): HTMLFormElement[] {
  const prefix = `${window.location.pathname}#`
  const forms: HTMLFormElement[] = []

  for (const [formKey, copy] of copies) {
    if (!formKey.startsWith(prefix) || sending.has(formKey)) continue
    const form = document.getElementById(formKey.slice(prefix.length))
    if (form instanceof HTMLFormElement && copy.values.some((value) => value.trim() !== "")) forms.push(form)
  }

  return forms
}

/** Forgets the copies of the forms of this page: the person left them. */
export function forgetPage(): void {
  const prefix = `${window.location.pathname}#`
  for (const formKey of Array.from(copies.keys())) {
    if (formKey.startsWith(prefix)) copies.delete(formKey)
  }
  changed()
}

// Empties each form that the server emptied, once LiveView has let it go.
function clear(): void {
  for (const id of Array.from(clearing)) {
    const form = document.getElementById(id)
    if (form instanceof HTMLFormElement && form.classList.contains("phx-submit-loading")) continue

    clearing.delete(id)
    if (!(form instanceof HTMLFormElement)) continue
    for (const field of textFields(form)) field.value = ""
    copies.delete(key(form))
  }
  changed()
}

function settle(): void {
  for (const [formKey, form] of Array.from(sending)) {
    if (form.isConnected && form.classList.contains("phx-submit-loading")) continue
    sending.delete(formKey)
    if (!unsure.has(formKey)) copies.delete(formKey)
  }
  changed()
}

/** Keeps a copy of each form that a person types in, and notes each send. */
export function keep(target: Document = document): void {
  // The server empties a form after a write that it took, also the field
  // that has the focus, which LiveView does not write into: the form of a
  // comment, sent with Ctrl+Enter, keeps its id (issue 48).
  // The answer of the send comes with the event, while LiveView still holds
  // the form: the form is emptied when LiveView lets it go.
  window.addEventListener("phx:rescord:clear", (event: Event) => {
    const id = (event as CustomEvent<{id?: unknown}>).detail?.id
    if (typeof id !== "string") return

    clearing.add(id)
    window.setTimeout(clear, 0)
  })

  target.addEventListener(
    "input",
    (event: Event) => {
      const field = event.target
      if (!(field instanceof HTMLInputElement || field instanceof HTMLTextAreaElement)) return
      if (!field.matches(TEXT) || !counts(field.form)) return
      remember(field.form)
    },
    true
  )

  target.addEventListener(
    "submit",
    (event: Event) => {
      const form = event.target
      if (!(form instanceof HTMLFormElement) || !counts(form)) return

      const formKey = key(form)

      // A form with no `phx-submit` goes to the server as a plain request,
      // such as the export of a transfer: the browser leaves the page or
      // takes a file, and the words are sent.
      if (!form.hasAttribute("phx-submit")) {
        copies.delete(formKey)
        unsure.delete(formKey)
        changed()
        return
      }

      remember(form)
      unsure.delete(formKey)
      form.removeAttribute("data-sent-unsure")
      sending.set(formKey, form)

      // LiveView adds `phx-submit-loading` after this listener, and takes it
      // off when the server answers, with or without a patch.
      const observer = new MutationObserver(() => {
        if (!form.classList.contains("phx-submit-loading")) {
          observer.disconnect()
          settle()
          window.setTimeout(clear, 0)
        }
      })
      window.setTimeout(() => {
        if (form.classList.contains("phx-submit-loading")) {
          observer.observe(form, {attributes: true, attributeFilter: ["class"]})
        } else {
          settle()
        }
      }, 0)
      changed()
    },
    true
  )
}

/**
 * Runs when the connection drops: each form that was sent and has no answer
 * keeps its copy, and shows that the send may not have reached the server.
 */
export function interrupted(): void {
  for (const [formKey, form] of sending) {
    unsure.add(formKey)
    form.setAttribute("data-sent-unsure", "")
  }
  sending.clear()
  markUnsure()
}

function markUnsure(): void {
  const template = document.getElementById("sent-unsure")
  if (!(template instanceof HTMLTemplateElement)) return

  const prefix = `${window.location.pathname}#`
  for (const formKey of unsure) {
    if (!formKey.startsWith(prefix)) continue
    const form = document.getElementById(formKey.slice(prefix.length))
    if (!(form instanceof HTMLFormElement)) continue

    form.setAttribute("data-sent-unsure", "")
    if (!form.querySelector(":scope > [data-sent-unsure-line]")) {
      form.prepend(template.content.cloneNode(true))
    }
  }
}

/**
 * Runs after each patch: a form of the copy whose text fields are all empty
 * gets the words back, and the server hears them. A form that the server
 * draws with words keeps the words of the server.
 */
export function giveBack(): void {
  settle()
  clear()

  const prefix = `${window.location.pathname}#`
  for (const [formKey, copy] of copies) {
    if (!formKey.startsWith(prefix) || sending.has(formKey)) continue

    const form = document.getElementById(formKey.slice(prefix.length))
    if (!(form instanceof HTMLFormElement)) continue

    const fields = textFields(form)
    if (fields.some((field) => field.value !== "")) continue

    let given = false
    fields.forEach((field, index) => {
      const value = copy.names[index] === field.name ? copy.values[index] : undefined
      if (value === undefined || value === "") return
      field.value = value
      given = true
    })

    if (!given) continue
    for (const field of fields) {
      if (field.value === "") continue
      field.dispatchEvent(new Event("input", {bubbles: true}))
      if (document.activeElement !== field) field.dispatchEvent(new Event("blur"))
    }
  }

  markUnsure()
}

/** Keeps the mark of a send with no answer when LiveView patches a form. */
export function keepMark(from: HTMLElement, to: HTMLElement): void {
  if (from instanceof HTMLFormElement && from.hasAttribute("data-sent-unsure")) {
    to.setAttribute("data-sent-unsure", "")
  }
}
