// useMoves: the saving half of rows a person moves, whatever moves them
// on screen (buttons, keys, a drag of the controller's own). Each row has
// its own form whose buttons each send one move and work with no
// JavaScript; a drag sends its move through the same form, in one hidden
// field. A move names records, never an index: "first", "last", or JSON
// {"before": key} / {"after": key}.
//
// One move at a time: from the submit until the server's order is back
// the root is aria-busy and a second submit is refused. The server has
// the last word, read from its answer: a Turbo Stream is the answer, a
// redirect is followed by Turbo, and an answer with nothing to draw
// makes the root ask for a refresh (a morph under
// turbo-refresh-method=morph): a 204, and any other status whose body
// holds no stream. A failure says so on the status line as well. Turbo
// draws a stream whatever the status, so a stream is the answer to a
// refusal too, and a refresh after it would take away what it drew.
// Once the server's order is on the page the move is announced from the
// rows the server rendered.
//
// The root is busy until the move is settled, whatever drew the answer.
// A morph puts the server's attributes back, and the server renders no
// busy mark, so the morph is told to leave the root's; a root that
// arrives as the answer wears the mark until it has settled. Nothing
// then reads a root that is no longer busy and does not yet say what
// became of the move.
//
// The controller keeps what only it knows and hands it in: which element
// is a row, what a row is called, the row a key names, and whether the
// rows on the page show a move.
import { useAnnounce } from "@poetry/controllers/behaviors/announce"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { scopeOf } from "@poetry/controllers/helpers/scope"

const MOVE = "[data-move]"
// The root's two busy marks.
const BUSY = ["aria-busy", "data-busy"]
const STREAM = "text/vnd.turbo-stream.html"

// How long a move waits for the server's order before the root stops
// saying it is busy and reads whatever the page shows.
const SETTLE_WAIT = 8000

// Moves sent and not yet answered, by the moving row's id. The root that
// reads the answer may be a new element (a stream replaced it, or a
// refresh replaced the page's body), so the record lives beside the
// controllers and not inside one.
const pending = new Map()

/**
 * The saving half for one controller, over its current scope (the
 * listeners and the busy timer go with `teardown(controller)`). On
 * connect it settles the moves already answered when this root arrived:
 * a root that is the answer (a stream replaced it, a refresh replaced
 * the page), busy until it has.
 *
 * @param {Object} controller - the Stimulus controller instance; its
 *   element is the root that turns busy
 * @param {Object} options
 * @param {string} options.row - the selector of a row
 * @param {string} options.form - the selector of a row's form
 * @param {string} options.field - the selector of the hidden field, inside
 *   a row's form, that a drag sends its move in
 * @param {() => Object} options.messages - the announcements, with {label}
 *   and {other} filled in, and whatever a move recorded as `tokens`:
 *   before, after, first, last, unmoved and failed
 * @param {() => Element | null} options.status - the line a refused move
 *   is shown on
 * @param {(row: Element | null | undefined) => string} options.label - a
 *   row's name in what is announced
 * @param {(key: string) => Element | null | undefined} options.find - the
 *   row a move's key names
 * @param {(move: Object, row: Element | null) => boolean | string} options.arrived
 *   - whether the rows on the page show the move that was asked for; a
 *   word in place of true names the message that says so
 * @param {(move: Object) => void} [options.refused] - sees a move the
 *   server refused, as its answer is read: before a refresh is asked for
 *   and before a stream the answer holds is drawn
 * @param {(row: Element, button: Element, form: HTMLFormElement) => Object} [options.sent]
 *   - more to record about a move a button sends, as the move is sent;
 *   `focus` among it says whether focus returns to the row afterwards
 * @param {(move: Object, row: Element) => void} [options.refocus] - puts
 *   focus back on a moved row, in place of the same move's button: for
 *   rows whose buttons take no focus
 * @param {(move: Object, row: Element | null) => void} [options.settled] -
 *   runs when a move ends, refused or not, once the server's rows are on
 *   the page and before anything is read from them
 * @returns {{ submit: (event: SubmitEvent) => void,
 *   submitEnd: (event: CustomEvent) => void,
 *   send: (row: Element, move: Object, more?: Object) => boolean,
 *   busy: () => boolean }} the root's two actions, the drag's sender and
 *   whether a move is waiting
 */
export function useMoves(controller, options) {
  const { element } = controller
  const announce = useAnnounce(controller)
  let settleTimer = 0

  // Whether an element belongs to this root and not to one nested in it.
  const owns = (node) => node.closest(`[data-controller~="${controller.identifier}"]`) === element

  const busy = () => element.hasAttribute("data-busy")

  const busyMark = () => {
    element.setAttribute("aria-busy", "true")
    element.setAttribute("data-busy", "")
  }

  const busyOff = () => {
    element.removeAttribute("aria-busy")
    element.removeAttribute("data-busy")
  }

  // Whether this root answers for a move: it holds the moved row, or,
  // the row gone from the page, it is the root the move was sent from.
  const answersFor = (id, move) => {
    const row = document.getElementById(id)

    return row ? owns(row) : move.list === element.id
  }

  // One of the messages with its {label} and {other} filled in, and the
  // tokens the move recorded.
  const fill = (name, move) => {
    const template = options.messages()[name] ?? ""
    const tokens = { ...move.tokens, label: move.label ?? "", other: move.other ?? "" }

    return template.replace(/\{(\w+)\}/g, (match, token) => (token in tokens ? tokens[token] : match))
  }

  const showStatus = (text) => {
    const line = options.status()

    if (line) line.textContent = text
  }

  // Puts focus back on a moved row when a pressed button held it and the
  // render that brought the order back dropped it to the page: the same
  // move's button, or the row's first that is not off (Up at the top);
  // or wherever the controller puts it.
  const refocus = (move, row) => {
    if (!move.focus || !row) return
    const active = document.activeElement
    if (active && active !== document.body && active.isConnected) return

    if (options.refocus) {
      options.refocus(move, row)
      return
    }

    const buttons = [...row.querySelectorAll(MOVE)].filter((button) => !button.disabled)
    const same = buttons.find((button) => button.getAttribute("data-move") === move.focus)
    ;(same ?? buttons[0])?.focus()
  }

  // Ends a move: the root stops being busy and says what the server's
  // order shows - where the row went, that it was not moved, or that the
  // move was refused (also on the status line, where it can be seen).
  const settle = (id, move, row) => {
    pending.delete(id)
    clearTimeout(settleTimer)
    busyOff()
    options.settled?.(move, row)

    if (move.failed) {
      const text = fill("failed", move)
      showStatus(text)
      announce(text)
      return
    }

    showStatus("")
    const arrived = options.arrived(move, row)
    announce(fill(arrived === true ? move.to : arrived || "unmoved", move))
    refocus(move, row)
  }

  // Settles, on the next frame, every answered move this root answers
  // for. A move whose answer never came (the page was left mid-request)
  // is not one to announce, and is dropped once it is older than
  // SETTLE_WAIT. With `only`, just those moves: a root that arrived as
  // the answer.
  const settleOwned = (only) => {
    requestAnimationFrame(() => {
      if (!element.isConnected) return

      for (const [id, move] of pending) {
        if (only && !only.has(id)) continue
        if (!move.answered) {
          if (Date.now() - move.at > SETTLE_WAIT) pending.delete(id)
          continue
        }
        if (answersFor(id, move)) settle(id, move, document.getElementById(id))
      }
    })
  }

  // Marks the root busy, and stops waiting after SETTLE_WAIT if no answer comes.
  const busyOn = () => {
    busyMark()
    clearTimeout(settleTimer)
    settleTimer = setTimeout(() => {
      for (const [id, move] of pending) if (move.list === element.id) settle(id, move, document.getElementById(id))
      busyOff()
    }, SETTLE_WAIT)
  }

  // Asks Turbo to render the page again, a morph under turbo-refresh-method=morph.
  const refresh = () => {
    document.body.insertAdjacentHTML("beforeend", '<turbo-stream action="refresh"></turbo-stream>')
  }

  // Whether an answer is typed as a Turbo Stream.
  const streamed = (fetchResponse) => String(fetchResponse?.contentType ?? "").startsWith(STREAM)

  // An answer asks for a refresh, unless it holds a stream for Turbo to
  // draw. The type alone does not say that it does: a bare status sent
  // to a Turbo form (a 200 or a 422 with no body) is typed as a stream
  // and holds none, and a root that waited for one to be drawn would
  // wait for nothing. So the body is read.
  const refreshUnlessStream = async (fetchResponse) => {
    let body = ""
    try {
      if (streamed(fetchResponse)) body = await fetchResponse.responseText
    } catch {
      // An answer that cannot be read holds no stream.
    }
    if (!/<turbo-stream\s/.test(body)) refresh()
  }

  // A morph asks before it takes an attribute the server did not render.
  // While a move of this root waits to be settled its busy marks are not
  // the morph's to take.
  const keepBusy = (event) => {
    if (event.target !== element || !BUSY.includes(event.detail?.attributeName)) return
    if ([...pending.values()].some((move) => move.list === element.id)) event.preventDefault()
  }

  // Settles once a stream is drawn: Turbo lets a listener wrap the
  // stream's render. A refresh stream only starts a visit, whose render
  // settles instead.
  const afterStream = (event) => {
    if (!pending.size || event.target?.getAttribute?.("action") === "refresh") return

    const render = event.detail?.render
    if (typeof render !== "function") return

    event.detail.render = async (stream) => {
      await render(stream)
      settleOwned()
    }
  }

  // A move button's value as a move: "first", "last", or JSON naming the
  // record it goes before or after (whose label is read from its row).
  const read = (value) => {
    if (value === "first" || value === "last") return { to: value }

    try {
      const [[to, key]] = Object.entries(JSON.parse(value))
      return { to, key: String(key), other: options.label(options.find(String(key))) }
    } catch {
      return { to: "unknown" }
    }
  }

  // The root's submit action (documented on the handle below).
  const submit = (event) => {
    const form = event.target
    if (!(form instanceof HTMLFormElement) || !form.matches(options.form) || !owns(form)) return
    if (busy()) {
      event.preventDefault()
      return
    }

    const row = form.closest(options.row)
    // One move at a time: anything this root still holds is a move whose
    // answer never came (the page was left), not one to settle now.
    for (const [id, move] of pending) if (move.list === element.id && id !== row?.id) pending.delete(id)
    const button = event.submitter
    if (row && button?.matches(MOVE)) {
      pending.set(row.id, {
        ...read(button.value), label: options.label(row), list: element.id, at: Date.now(),
        focus: document.activeElement === button ? button.getAttribute("data-move") : null,
        ...options.sent?.(row, button, form)
      })
    }
    busyOn()
  }

  // The root's turbo:submit-end action (documented on the handle below).
  const submitEnd = (event) => {
    const form = event.target
    if (!(form instanceof HTMLFormElement) || !form.matches(options.form) || !owns(form)) return

    const row = form.closest(options.row)
    const move = row ? pending.get(row.id) : null
    const { success, fetchResponse } = event.detail ?? {}
    if (move) move.answered = true

    if (!success && move) {
      move.failed = true
      options.refused?.(move)
    }
    // Turbo visits a redirect's address, and the page it renders settles
    // the move.
    if (success && fetchResponse?.redirected) return

    // A stream is the answer: Turbo reads its body and draws it a frame
    // later, and the root settles once it is drawn. Anything else has
    // nothing to draw.
    refreshUnlessStream(fetchResponse)
  }

  // A drag's sender (documented on the handle below).
  const send = (row, move, more = {}) => {
    const form = row.querySelector(options.form)
    const field = form?.querySelector(options.field)
    if (!field) return false

    pending.set(row.id, { ...move, label: options.label(row), list: element.id, at: Date.now(), ...more })
    field.disabled = false
    field.value = move.key === undefined ? move.to : JSON.stringify({ [move.to]: move.key })
    form.requestSubmit()
    field.disabled = true
    return true
  }

  useListen(controller, document, "turbo:render", () => settleOwned())
  useListen(controller, document, "turbo:morph", () => settleOwned())
  useListen(controller, document, "turbo:before-stream-render", (event) => afterStream(event))
  useListen(controller, element, "turbo:before-morph-attribute", (event) => keepBusy(event))
  scopeOf(controller).defer(() => clearTimeout(settleTimer))

  // Only the moves already answered when this root arrived, and the
  // root is busy until they are settled.
  const arrived = [...pending].filter(([, move]) => move.answered).map(([id]) => id)
  if (arrived.some((id) => answersFor(id, pending.get(id)))) busyMark()
  if (arrived.length) settleOwned(new Set(arrived))

  return {
    /**
     * The root's submit action, for every row's form: refuses a move while
     * another waits for its answer, and otherwise records the move and
     * marks the root busy. Turbo's own busy mark lands a moment later, so
     * the root sets its own at the moment of sending.
     *
     * @param {SubmitEvent} event
     */
    submit,
    /**
     * The root's turbo:submit-end action: reads the server's answer. A
     * failure is handed to `refused`; a stream is the answer, to a move
     * made and to one refused; a redirect is a visit Turbo makes;
     * anything else (a 204, a 200 or a 422 with nothing in it) asks for
     * a refresh, so the order on the page is the server's.
     *
     * @param {CustomEvent} event
     */
    submitEnd,
    /**
     * Sends a dragged row's move through its own form, the form its
     * buttons submit: one hidden field carries the move and is switched
     * off again once Turbo has read the form. A move with no key is sent
     * as its word ("first", "last").
     *
     * @param {Element} row
     * @param {{ to: string, key?: string, other?: string }} move
     * @param {Object} [more] - more to record about the move (read again by `refused`)
     * @returns {boolean} false when the row has no form to send it through
     */
    send,
    /**
     * Whether a move is waiting for its answer.
     *
     * @returns {boolean}
     */
    busy
  }
}
