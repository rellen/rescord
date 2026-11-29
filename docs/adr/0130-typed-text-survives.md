# ADR 0130: What a person typed survives a lost connection and a link

Status: accepted. Issue 48 is the design; the maintainer kept each of its
judgement calls as written (28 November 2026), and chose the memory of the
tab alone for the copy of the words (call 3).

## Context

A volunteer types a comment or the reason to skip a task on a phone, in
a shed with a weak signal. The connection drops, LiveView joins the page
again, and the server draws its own idea of the form: before this ADR,
most forms came back empty. Only a form with an `id` and a `phx-change`
gets its fields from the browser after a join, and few forms had both. A
form in a row of a Cinder table is drawn after the join, so it gets
nothing even with both. A link of the site menu left the words behind
without a word.

## Decision

1. **The server keeps the words.** Each form in `main` with a text field
   has an `id` that is the same at each mount and a `phx-change`.
   `RescordWeb.Drafts`, an `on_mount` hook of the live sessions `:root`
   and `:organisation`, takes two events:
   - `"draft:@<assign>"` merges the change into the form of that assign.
     It finds the assign among the keys of the page, so the name from the
     browser makes no atom, and it changes only a `Phoenix.HTML.Form`.
   - `"draft:<form id>"` keeps the fields in `@drafts`, at most 50 forms
     and ids of at most 200 bytes. A field reads its value with
     `Drafts.value/4`.
   `<.input>` sends a text field on blur (`phx-debounce="blur"`, call 2):
   LiveView does not write into the field that has the focus, and the
   recovery after a join reads the copy of the browser.
2. **The tab keeps a copy.** `assets/js/forms.ts` remembers the text
   fields of each form that a person typed in, by path and form id, in a
   variable of the module, never in `localStorage` or `sessionStorage`
   (call 3). It forgets them when the server answers the send, and at
   once for a plain request such as the export of a transfer. After each
   patch, a remembered form whose text fields are all empty gets its words
   back, with an `input` event, so the server keeps them too. That covers
   the rows of a collection and Back to a page by live navigation.
3. **A send with no answer says so.** A form that was sent when the
   connection dropped keeps its copy and shows "The connection dropped
   while this was sent. Look above before you send it again: it may be
   there already." from `<template id="sent-unsure">` of the root layout.
4. **A write that succeeds empties its form.** A page opens again with
   `push_navigate`, as before. The comment widget stays, so it pushes
   `rescord:clear` with the id of its form, and `forms.ts` empties the
   form when LiveView lets it go, also the text area that keeps the focus
   after Ctrl+Enter.
5. **The page asks before a link leaves words** (call 4). On
   `phx:before-navigate` of a live navigation, with words not sent, the
   page opens `dialog#leave`: "Stay on the page" (the focus starts there)
   or "Leave without sending it". A full load asks with `beforeunload`,
   which the browser words itself. Back and Forward do not ask (call 5):
   part 2 keeps the words instead.
6. **The notes of the connection say what happens to the words**: "No
   connection. Rescord is trying again. What you typed stays on this page:
   send it when this note goes." No reload after a deploy (call 6).
7. **A form that keeps nothing**, such as the dose calculator, has
   `data-draft="none"` and a comment that says why.

## Consequences

- `RescordWeb.ConsistencyTest` holds, for each form of each page of
  `RescordWeb.PagesFixtures`, the id, the `phx-change`, the same ids at a
  second mount, and a value kept after a change.
  `RescordWeb.DraftPagesTest` holds the events, and that an assign that is
  no form, a name the page lacks or a draft past the most changes nothing.
  `RescordWeb.Features.DraftsTest` drops the connection in a real browser,
  for a comment, a reason in a row of the tasks and a correction of the
  journal, and holds the dialog and the empty form after Ctrl+Enter.
- A text field reaches the server when its focus leaves, not at each key.
  A page that reacts to each key sets `phx-debounce` itself.
- A release that renames a field or the id of a form loses the words of
  that form once, at the first join after the upgrade.
- A reload or a closed tab ends the copy, by design: a shared device keeps
  no words.
- Nobody checked on a real phone yet (`docs/mobile.md`).
