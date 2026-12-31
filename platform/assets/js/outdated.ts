// A page that stayed open across an upgrade (ADR 0152). LiveView joins the
// new server and draws its markup, but the tab keeps the stylesheet and the
// scripts that it loaded. The server then sends `rescord:outdated`
// (`RescordWeb.Outdated`), and this module loads the page again.
//
// A load ends what the tab holds, so it waits while a person could lose
// something: while a form has words that they did not send (`unsent` of
// `forms.ts`), and on a page where they wrote or chose something in a field.
// The server sends the event again at their next move to another page.

import {unsent} from "./forms"

const LOADED = "rescord:loaded-again"
// A load that did not bring the new files is not tried again for this long.
const WAIT = 5 * 60 * 1000

// The path of the page where the person last wrote or chose in a field.
let touched: string | null = null

function note(event: Event): void {
  if (event.target instanceof Element && event.target.closest("main")) touched = window.location.pathname
}

// Whether no load happened lately, and notes this one. A browser with no
// storage cannot tell, so it loads nothing by itself.
function first(): boolean {
  try {
    if (Date.now() - Number(window.sessionStorage.getItem(LOADED)) < WAIT) return false
    window.sessionStorage.setItem(LOADED, String(Date.now()))
    return true
  } catch {
    return false
  }
}

/** Listens for the word of the server that the files of the tab are old. */
export function listen(): void {
  document.addEventListener("input", note, true)
  document.addEventListener("change", note, true)

  window.addEventListener("phx:rescord:outdated", () => {
    // After the patch that came with the event, and after `giveBack`.
    window.setTimeout(() => {
      if (touched === window.location.pathname || unsent().length > 0) return
      if (first()) window.location.reload()
    }, 0)
  })
}
