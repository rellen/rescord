// A question before a person leaves words that they did not send (issue 48).
//
// A form is unsent while it holds words that the person typed since it was
// drawn or sent (`unsent` of `forms.ts`). While one is:
//
//   - a `beforeunload` listener is on, so the browser asks, in its own
//     words, before a reload, a closed tab or a full load. It is on only
//     while something is unsent, because it stops the back and forward
//     cache of some browsers;
//   - a live navigation to another page waits: LiveView sends
//     `phx:before-navigate`, which this module cancels, and the dialog
//     `#leave` of the root layout asks. "Stay on the page" has the focus,
//     and Escape stays too. "Leave without sending it" forgets the words
//     and goes. A patch inside the page, Back and Forward do not ask.

import {forgetPage, onChange, unsent} from "./forms"

type Navigator = {js(): {navigate(href: string, opts?: {replace?: boolean}): void}}

function warn(event: BeforeUnloadEvent): void {
  event.preventDefault()
  // An older browser asks only when the event has a value.
  event.returnValue = ""
}

let warning = false

function update(): void {
  const now = unsent().length > 0
  if (now === warning) return

  warning = now
  if (now) window.addEventListener("beforeunload", warn)
  else window.removeEventListener("beforeunload", warn)
}

/** Asks before a person leaves a page with a form that is not sent. */
export function listen(liveSocket: Navigator): void {
  onChange(update)

  // The address that waits for an answer of the dialog.
  let waiting: string | null = null
  // The navigation after "Leave without sending it" does not ask again.
  let leaving = false

  window.addEventListener("phx:before-navigate", (event: Event) => {
    const detail = (event as CustomEvent<{href: string; patch: boolean; pop: boolean}>).detail
    if (leaving || detail.patch || detail.pop || unsent().length === 0) return

    const dialog = document.getElementById("leave")
    if (!(dialog instanceof HTMLDialogElement)) return

    event.preventDefault()
    waiting = detail.href
    dialog.returnValue = ""
    dialog.showModal()
    dialog.querySelector<HTMLElement>("[autofocus]")?.focus()
  })

  document.addEventListener(
    "close",
    (event: Event) => {
      const dialog = event.target
      if (!(dialog instanceof HTMLDialogElement) || dialog.id !== "leave") return

      const href = waiting
      waiting = null
      if (dialog.returnValue !== "leave" || href === null) return

      forgetPage()
      update()
      leaving = true
      try {
        liveSocket.js().navigate(href)
      } finally {
        leaving = false
      }
    },
    true
  )
}
