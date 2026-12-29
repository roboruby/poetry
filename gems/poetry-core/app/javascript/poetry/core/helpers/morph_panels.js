// What is open, through a Turbo morph. A popup that is open does not
// stand where the server renders it: it was moved to a container when it
// opened, a menu bar's panel into the shared viewport, a sidebar's rows
// into its mobile sheet. A morph pairs the page with the server's render
// place by place and id by id, so it took each for something the server
// had dropped, or carried it home open, out of its container and without
// its layers. And a caller who gave no id gets new ones on every render,
// so what was open was replaced by a closed copy.
//
// So the server's tree is arranged before the morph, to say of each open
// part where it stands on this page and by what id it goes here. The
// morph then finds every part in its place and brings the server's
// content into it: the node, its layers, its focus and its scroll stay.
// What the opening wrote (the state, the position, the layers' values) is
// held against the server's, which renders the part closed.
//
// WHO IS WHO. Two parts are the same when their ids are. Where the ids
// were made up for one render, they are the same only when nothing else
// could be meant: the same kind of part, called the same by its trigger
// (or by its title where it has none), under the nearest element with an
// id a caller gave, and the only such one there in the page and in the
// render. Two that are called the same are never told apart by their
// place: an open one is closed before the morph, with its aria, its lock
// and its layers, and the server's stands closed. Nor are two the same
// that would do different things: the dialog that deletes one record and
// the dialog that deletes the next have one trigger and one title, and
// what a press in them does is all that tells them apart.
//
// WHOSE WORD. A part a person opened or closed stays so while the server
// says what it said last. Once it says otherwise, its word is given to
// the controller after the morph, which opens or closes the part as it
// does for anyone.
import { flushPendingExits } from "@poetry/controllers/helpers/presence"
import { logicallyContains, placeholderOf, portaledContents, rehome, restoreContent } from "@poetry/controllers/helpers/portal"
import { FOCUS_GUARD_SELECTOR } from "@poetry/controllers/helpers/focus_guards"
import { LENT_ID_PREFIX, letGoOfTyped, setOut } from "@poetry/controllers/helpers/typed_text"

/**
 * The attributes on which a root says whether what it holds is open: the
 * server renders them and the controller writes them.
 *
 * @type {readonly string[]}
 */
export const OPEN_WORDS = Object.freeze([
  ...["popover", "menu", "select", "combobox", "tooltip", "hover-card", "autocomplete"]
    .map((name) => `data-poetry--core--${name}-open-value`),
  "data-poetry--core--menubar-value-value"
])

// Those only the server writes: a dialog's controller opens and closes on
// a change of it, so all a morph owes it is the same root.
const SERVER_WORDS = ["dialog", "sheet", "drawer"].map((name) => `data-poetry--core--${name}-server-open-value`)
const WORDS = [...OPEN_WORDS, ...SERVER_WORDS]

const WORD_SELECTOR = WORDS.map((name) => `[${name}]`).join(", ")
const LAYERS = ["poetry--core--focus-scope", "poetry--core--dismissable", "poetry--core--roving-focus"]
const DISMISS_EVENT = "poetry--core--dismissable:dismiss"

// What opening writes on the part that opens, on what opens it, and on
// the root around both.
const PART_STATE = new Set([
  "open", "hidden", "style", "dir", "data-open", "data-closed", "data-starting-style", "data-ending-style",
  "data-side", "data-align", "data-open-reason", "data-open-seed", "data-instant",
  "data-align-item-with-trigger", "data-activation-direction", "data-viewport-panel",
  "data-swiping", "data-snap-index"
])
const LAYER_STATE = /^data-poetry--core--(focus-scope|dismissable|roving-focus)-/
const OPENER_STATE = new Set(["aria-expanded", "aria-describedby", "data-popup-open", "data-open", "data-closed"])
const ROOT_STATE = new Set([
  ...OPEN_WORDS, "data-poetry--core--popper-strategy-value", "data-poetry--core--popper-anchor-point-value"
])

// The parts that open where they stand.
const IN_PLACE = 'dialog[open][data-slot], [data-slot="navigation-menu-content"][data-open], [data-slot="autocomplete-content"][data-open]'
const CONTENT = 'dialog, [data-slot$="-content"]'
// Those of them that are open or closed: a card's content is neither.
const PANEL = 'dialog, [data-slot$="-content"][data-open], [data-slot$="-content"][data-closed]'
// What a popup belongs to: its component, or its level of a menu. An open
// popup wears controllers itself.
const ROOT = `[data-controller]:not(${CONTENT}), [data-slot$="-sub"]`
const OPENER = '[data-slot$="-trigger"], button, a[href], [role="combobox"]'
const TITLE = '[data-slot$="-title"]'
// What Poetry itself keeps at the edges of the page.
const FURNITURE = `${FOCUS_GUARD_SELECTOR}, [data-poetry-announce-region]`

// What a press sends or where it leads, and the fields of Poetry's in which
// the value sent is a person's choice and says nothing of what it is sent to.
const DEEDS = 'a[href], form, [formaction], input[type="hidden"], input[type="submit"][name], input[type="image"][name], button[name]'
const CHOSEN = ["calendar", "slider", "tag_group", "island"].map((name) => `[data-component="${name}"]`).join(", ")
const RAILS_FIELDS = new Set(["authenticity_token", "_method", "utf8"])

// An id made up for one render: a component's prefix, then a token.
const TOKEN = /(?<![0-9a-z])[0-9a-f]{16}(?![0-9a-z])/
const TOKENS = new RegExp(TOKEN, "g")

// root -> what the server said last on each word the client wrote since.
const servedWords = new WeakMap()
// root -> what its controller does with the server's root in a morph.
const placements = new Map()
// The server's popup, taken out of its home -> the mark left there.
const takenOut = new Map()
// During a morph: element -> whether an attribute of it is held, and the
// elements the server knows nothing of, which stay.
const held = new Map()
const staying = new Set()
let borrowed = 0

/**
 * Keeps what the server had said on a root's word when the client first
 * writes it.
 *
 * @param {Element} root
 * @param {string} name - one of OPEN_WORDS
 * @param {string | null} value - what stood there
 */
export function noteServedWord(root, name, value) {
  const words = servedWords.get(root) ?? new Map()

  if (!words.has(name)) words.set(name, value)
  servedWords.set(root, words)
}

/**
 * Whether the morph under way must leave an attribute as it is, being the
 * state of something open.
 *
 * @param {Element} element
 * @param {string} name - the attribute
 * @returns {boolean}
 */
export function isHeld(element, name) {
  return held.get(element)?.(name) ?? false
}

/**
 * Whether the morph under way must leave an element alone: the server
 * does not render it, and it belongs to the page all the same.
 *
 * @param {Element} element
 * @returns {boolean}
 */
export function isStaying(element) {
  return staying.has(element)
}

/**
 * Names the controller that moves parts of its root about while it is
 * open, so that a morph finds them where they are.
 *
 * @param {Element} root
 * @param {Object} placement
 * @param {() => boolean} placement.active - whether any part is moved now
 * @param {(served: Element, hold: (part: Element) => void) => void} placement.place -
 *   moves the parts of the server's root as those on the page are, and
 *   holds the state of its own parts
 * @param {() => void} placement.close - closes at once, everything home
 * @param {string} [placement.called] - what tells the root from another
 *   of its kind, where its trigger does not
 * @returns {() => void} forgets the root
 */
export function placeInMorphs(root, placement) {
  placements.set(root, placement)
  return () => placements.delete(root)
}

/**
 * Arranges the server's tree for a morph of `target`, and says what is
 * left to do once the morph has passed.
 *
 * @param {Element} target - the element about to be morphed
 * @param {Element | DocumentFragment} served - the tree the server rendered
 * @param {Object} [options]
 * @param {boolean} [options.replaces=false] - whether `served` holds the
 *   target's own replacement, not only its children
 * @returns {() => void} to be called when the morph is over
 */
export function prepareMorph(target, served, { replaces = false } = {}) {
  const morph = new Arrangement(target, served, replaces)

  // The fields are read as they stand, before the page is made ready.
  setOut(target.ownerDocument)
  morph.arrange()
  return () => morph.settle()
}

/**
 * Hears the morphs Turbo announces, of the page, of a frame and of a
 * stream, and arranges each.
 *
 * @param {Document} doc
 */
export function installMorphPanels(doc) {
  doc.addEventListener("turbo:before-render", (event) => {
    const { detail } = event
    if (detail?.renderMethod !== "morph" || typeof detail.render !== "function") return

    // Arranged as it is rendered: the event can hold the render back, and
    // a person goes on meanwhile.
    detail.render = around(detail.render, (current, next) => prepareMorph(current, next))
  })
  doc.addEventListener("turbo:before-frame-morph", ({ detail }) => {
    if (detail?.currentElement && detail.newElement) {
      queueMicrotask(prepareMorph(detail.currentElement, detail.newElement))
    }
  })
  doc.addEventListener("turbo:before-stream-render", ({ detail }) => {
    const stream = detail?.newStream
    const action = stream?.getAttribute("action")
    if (stream?.getAttribute("method") !== "morph" || !["replace", "update"].includes(action)) return

    detail.render = around(detail.render, () => {
      const targets = stream.targetElements ?? []
      const content = stream.templateElement?.content
      if (!content) return () => {}
      if (targets.length === 1) return prepareMorph(targets[0], content, { replaces: action === "replace" })

      // One render for several places is of none of them in particular:
      // what is open there closes.
      const settles = targets.map((target) => prepareMorph(target, document.createDocumentFragment()))
      return () => settles.forEach((settle) => settle())
    })
  })
}

/**
 * A render with a morph arranged before it and settled after. Turbo
 * morphs before its render first waits for anything, so what is left to
 * do is done before a controller hears of any change.
 *
 * @param {Function} render
 * @param {(...args: any[]) => () => void} prepare
 * @returns {Function}
 */
function around(render, prepare) {
  return (...args) => {
    const settle = prepare(...args)

    try {
      return render(...args)
    } finally {
      settle()
    }
  }
}

/** One morph: what is open on the page, set against the server's tree. */
export class Arrangement {
  #target
  #served
  #boundary
  #replaces
  #alone = []
  #after = []
  #parts = []
  #names = new Map()
  #twins = new Map()
  #arranged = new Set()

  /**
   * @param {Element} target
   * @param {Element | DocumentFragment} served
   * @param {boolean} replaces - whether `served` holds the target's own
   *   replacement
   */
  constructor(target, served, replaces) {
    this.#target = target
    this.#served = served
    this.#replaces = replaces
    // What the target's tree is looked at up to.
    this.#boundary = replaces ? target.parentNode : target
  }

  /** Arranges the server's tree. */
  arrange() {
    const standing = new Map()

    for (const content of portaledContents()) {
      const home = placeholderOf(content)?.parentNode
      // Its home is morphed, or it is itself.
      if (home && logicallyContains(this.#target, home)) this.#arrangePortaled(content, home, standing)
      else if (this.#target.contains(content)) this.#arrangeAlone(content, standing)
    }
    for (const [root, placement] of placements) {
      if (this.#target.contains(root) && placement.active() && !this.#passedOver(root)) this.#arrangePlaced(root, placement)
    }
    for (const part of this.#target.querySelectorAll(IN_PLACE)) this.#arrangeInPlace(part)
    this.#arrangeWords()
    this.#arrangeContainers(standing)
  }

  /** Puts right what the morph could not, and passes on the server's word. */
  settle() {
    for (const morph of this.#alone) morph()
    held.clear()
    staying.clear()
    takenOut.clear()
    for (const step of this.#after) step()
  }

  /**
   * A popup out in its container. The server renders it at home: a mark
   * is left there, as on the page, and the popup is put in the server's
   * container; where the container is no part of this morph, the popup is
   * morphed by itself.
   *
   * @param {Element} content - the popup, on the page
   * @param {Element} home - where the popup goes home to
   * @param {Map<Element, Element | null>} standing - what stands in a
   *   container -> what the server renders for it
   */
  #arrangePortaled(content, home, standing) {
    if (this.#passedOver(home)) {
      standing.set(content, null)
      return
    }

    const root = rootOf(home)
    const twin = root && this.#twinOf(root, [content])
    const part = twin && this.#counterpart(content, twin)
    const container = content.parentElement
    const inside = this.#target.contains(container)

    if (!part || (inside && !this.#servedContainer(container))) {
      this.#close(content, root)
      return
    }

    this.#hold(root, twin, content, part)

    const mark = document.createComment(`poetry-portal ${content.id}`)
    part.replaceWith(mark)
    takenOut.set(part, mark)
    this.#parts.push(part)
    if (inside) standing.set(content, part)
    else this.#alone.push(() => morphAlone(content, part))
    this.#after.push(() => {
      if (!placeholderOf(content)?.isConnected) findMark(mark.data, content)
    })
  }

  /**
   * The morph is of the popup itself, as it stands; or of its container
   * alone, and the server knows of no popup there.
   *
   * @param {Element} content - the popup, on the page
   * @param {Map<Element, Element | null>} standing - what stands in a
   *   container -> what the server renders for it
   */
  #arrangeAlone(content, standing) {
    const part = content.id ? this.#find(content.id) : null

    if (part) this.#holdPart(content, part)
    else standing.set(content, null)
  }

  /**
   * Parts a controller has moved within its own root.
   *
   * @param {Element} root - the root, on the page
   * @param {Object} placement - see placeInMorphs
   */
  #arrangePlaced(root, placement) {
    const twin = this.#twinOf(root, [...root.querySelectorAll(CONTENT)], placement.called)

    if (!twin) {
      placement.close()
      return
    }
    this.#keepPlace(root, twin)
    placement.place(twin, (part) => held.set(part, (name) => PART_STATE.has(name) || OPENER_STATE.has(name)))
  }

  /**
   * A dialog, or a panel that opens where it stands. Its state is the
   * client's already; what a render without ids would take is the node.
   *
   * @param {Element} part - the open part, on the page
   */
  #arrangeInPlace(part) {
    const root = rootOf(part)
    if (!root || this.#passedOver(part)) return

    const twin = this.#twinOf(root, [part])
    const counterpart = twin && this.#counterpart(part, twin)

    if (counterpart) this.#hold(root, twin, part, counterpart)
    else if (part.localName === "dialog") this.#close(part, root)
  }

  /**
   * Roots with nothing open on the page, of which the server says or has
   * said that they are: closed by a person, or opened by the server now.
   */
  #arrangeWords() {
    const says = (root) => WORDS.some((name) => !["false", "", null].includes(root.getAttribute(name)))
    const opened = new Set(this.#trees().flatMap((tree) => [...tree.querySelectorAll(WORD_SELECTOR)].filter(says).map(kindOf)))

    // A dialog rendered closed says nothing.
    for (const root of this.#target.querySelectorAll([WORD_SELECTOR, ...opened].join(", "))) {
      if (!servedWords.has(root) && !says(root) && !opened.has(kindOf(root))) continue
      if (this.#arranged.has(root) || this.#passedOver(root)) continue

      const parts = contentsOf(root)
      const twin = this.#twinOf(root, parts)
      if (!twin) continue

      const part = parts[0] ?? null
      if (OPEN_WORDS.some((name) => root.getAttribute(name) !== twin.getAttribute(name))) {
        this.#hold(root, twin, part, part && this.#counterpart(part, twin))
      } else {
        this.#arranged.add(root)
        this.#keepPlace(root, twin)
        this.#hearWords(root, twin)
      }
    }
  }

  /**
   * The containers of what stands outside its home, and the page's edges:
   * everything the server does not render there is given its place.
   *
   * @param {Map<Element, Element | null>} standing - what stands in a
   *   container -> what the server renders for it
   */
  #arrangeContainers(standing) {
    const page = this.#target === document.body
    const containers = new Set([...standing.keys()].map((content) => content.parentElement)
      .filter((container) => this.#target.contains(container)))
    if (page) containers.add(document.body)

    for (const container of containers) {
      const served = this.#servedContainer(container)
      if (!served) continue

      for (const element of [...container.children]) {
        const furniture = page && element.matches(FURNITURE)
        if (!furniture && !standing.has(element)) continue

        let part = standing.get(element)
        if (!part) {
          part = element.cloneNode(false)
          staying.add(element)
          this.#pair(element, part)
        }
        if (furniture && element === container.firstElementChild) served.prepend(part)
        else served.append(part)
      }
    }
    // The lock on the page's scroll and the scrim are written on it.
    if (page && (document.body.style.overflow === "hidden" || document.body.style.pointerEvents === "none")) {
      held.set(document.body, (name) => name === "style")
    }
  }

  /**
   * The server's element for a container on the page.
   *
   * @param {Element} container - on the page
   * @returns {Element | DocumentFragment | null}
   */
  #servedContainer(container) {
    if (container === this.#target && !this.#replaces) return this.#served
    return container.id ? byId(this.#served, container.id) : null
  }

  /**
   * Holds the state of a part and of what opens it, and settles whose
   * word it is that it be open.
   *
   * @param {Element} root - the root, on the page
   * @param {Element} twin - the server's root for it
   * @param {Element | null} content - what it opens
   * @param {Element | null} part - the server's
   */
  #hold(root, twin, content, part) {
    if (part) this.#holdPart(content, part)
    if (content?.id) {
      const opens = `[aria-controls="${CSS.escape(content.id)}"]`
      for (const opener of root.querySelectorAll(`${opens}, [data-slot$="-trigger"], [role="combobox"]`)) {
        if (!opener.closest(CONTENT) || !root.contains(opener.closest(CONTENT))) {
          held.set(opener, (name) => OPENER_STATE.has(name))
        }
      }
    }
    if (this.#arranged.has(root)) return

    this.#arranged.add(root)
    this.#keepPlace(root, twin)
    this.#holdRoot(root, twin)

    const bar = root.parentElement?.closest('[data-slot="menubar"]')
    const servedBar = twin.parentElement?.closest('[data-slot="menubar"]')
    if (bar && servedBar && !this.#arranged.has(bar)) {
      this.#arranged.add(bar)
      this.#holdRoot(bar, servedBar)
    }
  }

  /**
   * Holds what opening wrote on a popup, and leaves it its layers.
   *
   * @param {Element} content - the popup, on the page
   * @param {Element} part - the server's popup
   */
  #holdPart(content, part) {
    held.set(content, (name) => PART_STATE.has(name) || LAYER_STATE.test(name))
    takeTokens(content, part, "data-controller", (token) => LAYERS.includes(token))
    takeTokens(content, part, "data-action", (token) => LAYERS.some((layer) => token.includes(`->${layer}#`)))
  }

  /**
   * Holds what opening wrote on a root.
   *
   * @param {Element} root - the root, on the page
   * @param {Element} twin - the server's root for it
   */
  #holdRoot(root, twin) {
    held.set(root, (name) => ROOT_STATE.has(name) || name === "data-open" || name === "data-closed")
    this.#hearWords(root, twin)
  }

  /**
   * Keeps what the server says now, and gives it to the controller once
   * the morph is over where it is not what it said last.
   *
   * @param {Element} root - the root, on the page
   * @param {Element} twin - the server's root for it
   */
  #hearWords(root, twin) {
    for (const name of OPEN_WORDS) {
      if (!root.hasAttribute(name) && !twin.hasAttribute(name)) continue

      const said = servedWords.get(root)
      const last = said?.has(name) ? said.get(name) : root.getAttribute(name)
      const now = twin.getAttribute(name)

      this.#after.push(() => {
        if (said?.has(name) || root.getAttribute(name) !== now) {
          servedWords.set(root, (servedWords.get(root) ?? new Map()).set(name, now))
        }
        if (now === last || root.getAttribute(name) === now) return
        if (now === null) root.removeAttribute(name)
        else root.setAttribute(name, now)
      })
    }
  }

  /**
   * Closes a popup the morph is about to lose, as an Escape would, and
   * gives the focus that was in it to the trigger that stands there
   * after.
   *
   * @param {Element} content - the popup, on the page
   * @param {Element | null} root
   */
  #close(content, root) {
    const focused = content.contains(document.activeElement)
    const place = focused && root ? placeAmongLike(root) : null
    const deeds = deedsIn([content])

    letGoOfTyped(content)
    content.dispatchEvent(content.localName === "dialog"
      ? new Event("cancel", { cancelable: true })
      : new CustomEvent(DISMISS_EVENT, { bubbles: true, detail: { originalEvent: null } }))
    flushPendingExits()
    restoreContent(content)
    if (!focused) return

    // The morph may have made another's trigger of the one it is on now:
    // the focus stays on no trigger of what does something else.
    const given = document.activeElement
    this.#after.push(() => {
      const active = document.activeElement
      if (active && active !== document.body && active !== given) return

      const now = place?.()
      if (now && mayBeSame([content], deeds, deedsIn(contentsOf(now)))) openerOf(now)?.focus({ preventScroll: true })
      else if (active === given) given.blur()
    })
  }

  /**
   * Whether the morph goes past an element: a permanent one, a frame that
   * Turbo will load again by morphing, a deferred region that has loaded.
   *
   * @param {Element} element
   * @returns {boolean}
   */
  #passedOver(element) {
    for (let at = element.closest?.("[data-turbo-permanent], turbo-frame"); at && at !== this.#target;
      at = at.parentElement?.closest("[data-turbo-permanent], turbo-frame")) {
      if (!this.#target.contains(at)) return false
      if (at.hasAttribute("data-turbo-permanent")) return true
      if (this.#target === document.body && at.getAttribute("refresh") === "morph" && at.getAttribute("src")) return true
      if (at.matches('[data-controller~="poetry--core--deferred"][complete]')) return true
    }
    return false
  }

  // --- who is who ---

  /**
   * The server's root for one on the page, its ids made those of the page.
   *
   * @param {Element} root
   * @param {Element[]} contents - the parts it opens
   * @param {string} [called] - see placeInMorphs
   * @returns {Element | null}
   */
  #twinOf(root, contents, called) {
    if (!this.#twins.has(root)) this.#twins.set(root, this.#findTwin(root, contents, called))
    return this.#twins.get(root)
  }

  /**
   * See #twinOf, which asks once for each root.
   *
   * @param {Element} root
   * @param {Element[]} contents
   * @param {string} [called]
   * @returns {Element | null}
   */
  #findTwin(root, contents, called) {
    // What opened inside something open goes with it.
    const around = openAround(root)
    const aroundRoot = around && rootOf(around)
    if (aroundRoot && logicallyContains(this.#target, aroundRoot) && !this.#twinOf(aroundRoot, [around])) return null

    const kind = kindOf(root)
    const known = [root, ...contents].map((element) => {
      const same = element.id ? this.#find(element.id) : null
      if (same?.localName !== element.localName || same.dataset.slot !== element.dataset.slot) return null

      return element === root ? same : same.closest(kind)
    })
    const twin = known.find(Boolean)
    if (twin) {
      this.#align(root, contents, twin)
      return twin
    }
    // An id a caller gave, and the server renders no more.
    if ([root, ...contents].some((element) => element.id && !TOKEN.test(element.id))) return null

    const name = this.#nameOf(root, this.#boundary, called)
    if (!name) return null

    const same = (candidate, boundary) => this.#nameOf(candidate, boundary, called) === name
    const here = this.#rootsOnPage(kind).filter((candidate) => same(candidate, this.#boundary))
    const there = this.#trees().flatMap((tree) => [...tree.querySelectorAll(kind)]).filter((candidate) => same(candidate, this.#served))
    if (here.length !== 1 || there.length !== 1) return null
    // One of a name in the whole shell needs no more to be known by.
    if (called === undefined && !mayBeSame(contents, deedsIn(contents), deedsIn(contentsOf(there[0])))) return null

    this.#align(root, contents, there[0])
    return there[0]
  }

  /**
   * The server's tree, and the parts taken out of it.
   *
   * @returns {Array<Element | DocumentFragment>}
   */
  #trees() {
    return [this.#served, ...this.#parts]
  }

  /**
   * What the server renders by an id.
   *
   * @param {string} id
   * @returns {Element | null}
   */
  #find(id) {
    for (const tree of this.#trees()) {
      const found = tree.id === id ? tree : byId(tree, id)
      if (found) return found
    }
    return null
  }

  /**
   * Every root of a kind in the target, those in its popups included.
   *
   * @param {string} kind - see kindOf
   * @returns {Element[]}
   */
  #rootsOnPage(kind) {
    const away = portaledContents().filter((content) => !this.#target.contains(content) &&
      logicallyContains(this.#target, placeholderOf(content).parentNode))

    return [this.#target, ...away].flatMap((tree) => [...tree.querySelectorAll(kind)])
      .concat(this.#target.matches(kind) ? this.#target : [])
  }

  /**
   * What a root is told from others by: what it is called, and where.
   *
   * @param {Element} root
   * @param {Node} boundary - see scopeOf
   * @param {string} [called] - see placeInMorphs
   * @returns {string | null}
   */
  #nameOf(root, boundary, called) {
    if (!this.#names.has(root)) {
      const name = called ?? calledBy(root)
      this.#names.set(root, name && JSON.stringify([scopeOf(root, boundary), name]))
    }
    return this.#names.get(root)
  }

  /**
   * Gives the server's root the ids its parts have on the page: its own,
   * and those of the components in it that are the only ones of their
   * name on both sides.
   *
   * @param {Element} root
   * @param {Element[]} contents
   * @param {Element} twin
   */
  #align(root, contents, twin) {
    const tokens = new Map()
    const page = groupsIn([root, ...contents.filter((content) => !root.contains(content))])
    const render = groupsIn([twin])

    for (const [key, token] of page) {
      const from = render.get(key)
      if (token && from && from !== token && !tokens.has(from)) tokens.set(from, token)
    }
    if (tokens.size === 0) return

    for (const element of [twin, ...twin.querySelectorAll("*")]) {
      for (const { name, value } of [...element.attributes]) {
        if (name === "style" || !TOKEN.test(value)) continue

        const known = value.replace(TOKENS, (token) => tokens.get(token) ?? token)
        if (known !== value) element.setAttribute(name, known)
      }
    }
  }

  /**
   * The server's for what a root opens.
   *
   * @param {Element} content - the popup, on the page
   * @param {Element} twin - the server's root for it
   * @returns {Element | null}
   */
  #counterpart(content, twin) {
    let part = content.id ? byId(twin, content.id) : null

    if (!content.id) {
      const parts = contentsOf(twin).filter((candidate) => !candidate.id && candidate.dataset.slot === content.dataset.slot)
      if (parts.length === 1) {
        part = parts[0]
        this.#pair(content, part)
      }
    }
    return part?.localName === content.localName ? part : null
  }

  /**
   * Two elements with no id are given one between them for the morph.
   *
   * @param {Element} element - on the page
   * @param {Element} part - the server's
   */
  #pair(element, part) {
    if (element.id || part.id) return

    const id = `${LENT_ID_PREFIX}${(borrowed += 1)}`
    for (const either of [element, part]) {
      either.id = id
      this.#after.push(() => {
        if (either.id === id) either.removeAttribute("id")
      })
    }
  }

  /**
   * Holds a root's place through the morph, and that of everything around
   * it. A morph walks the children of an element in step, and a node it
   * has walked past is taken out of the page and put back when its turn
   * comes: what is open in it loses its focus, its frames and its
   * controller. A row the server added above an open menu is enough. So
   * what the server has before the root is put before it here first.
   *
   * @param {Element} root
   * @param {Element} twin
   */
  #keepPlace(root, twin) {
    let [here, there] = [root, twin]

    while (here !== this.#target && there !== this.#served && here.localName === there.localName) {
      this.#pair(here, there)

      const [parent, servedParent] = [here.parentElement, there.parentNode]
      if (!parent || !servedParent || here === document.body) return

      this.#lineUp(here, there)
      ;[here, there] = [parent, servedParent]
    }
  }

  /**
   * What stands before an element, set against what the server has there.
   *
   * @param {Element} here - on the page
   * @param {Element} there - the server's
   */
  #lineUp(here, there) {
    const earlier = (node) => [...node.parentNode.childNodes].slice(0, [...node.parentNode.childNodes].indexOf(node))
    const [page, render] = [earlier(here), earlier(there)]
    const partners = inStep(page.map(kindOfNode), render.map(kindOfNode))
    if (!partners) return

    const later = new Map()
    for (let node = here.nextElementSibling; node; node = node.nextElementSibling) {
      if (namedIn(node)) later.set(kindOfNode(node), node)
    }

    // From the root up, so that each has what follows it to stand before.
    let before = here
    for (let index = render.length - 1; index >= 0; index -= 1) {
      const served = render[index]
      let node = page[partners[index]] ?? null

      if (!node) {
        node = (namedIn(served) && later.get(kindOfNode(served))) || newlyServed(served)
        if (!node) continue
        moveBefore(here.parentNode, node, before)
      }
      if (node.nodeType === Node.ELEMENT_NODE) this.#pair(node, served)
      before = node
    }
    // One the server has no more is nobody's partner.
    const kept = new Set(partners)
    page.forEach((node, index) => {
      if (kept.has(index) || node.nodeType !== Node.ELEMENT_NODE) return

      this.#pair(node, document.createElement(node.localName))
    })
  }
}

// --- the tree ---

/**
 * What tells a node from its neighbors: the id a caller gave it, or one
 * in it; else what kind of thing it is.
 *
 * @param {Node} node
 * @returns {string}
 */
function kindOfNode(node) {
  if (node.nodeType !== Node.ELEMENT_NODE) return String(node.nodeType)

  return JSON.stringify([
    node.localName, node.id.startsWith(LENT_ID_PREFIX) ? "" : node.id, namedIn(node),
    node.getAttribute("data-slot"), node.getAttribute("data-component")
  ])
}

/**
 * The first id a caller gave in a node, its own first.
 *
 * @param {Node} node
 * @returns {string}
 */
function namedIn(node) {
  if (node.nodeType !== Node.ELEMENT_NODE) return ""

  return [node, ...node.querySelectorAll("[id]")].map(({ id }) => id)
    .find((id) => id && !TOKEN.test(id) && !id.startsWith(LENT_ID_PREFIX)) ?? ""
}

/**
 * The longest run of kinds two lists have in the same order: for each of
 * the second list, the place of its partner in the first, or -1.
 *
 * @param {string[]} page
 * @param {string[]} render
 * @returns {number[] | null} null for lists too long to be set against
 *   each other within a frame
 */
function inStep(page, render) {
  const partners = render.map(() => -1)
  let start = 0
  let [pageEnd, renderEnd] = [page.length, render.length]

  while (start < pageEnd && start < renderEnd && page[start] === render[start]) partners[start] = start++
  while (pageEnd > start && renderEnd > start && page[pageEnd - 1] === render[renderEnd - 1]) partners[--renderEnd] = --pageEnd

  const [rows, columns] = [pageEnd - start, renderEnd - start]
  if (rows * columns > 1_000_000) return null

  // longest[row][column]: the run in what is left of both from there on.
  const longest = Array.from({ length: rows + 1 }, () => new Uint32Array(columns + 1))
  for (let row = rows - 1; row >= 0; row -= 1) {
    for (let column = columns - 1; column >= 0; column -= 1) {
      longest[row][column] = page[start + row] === render[start + column]
        ? longest[row + 1][column + 1] + 1
        : Math.max(longest[row + 1][column], longest[row][column + 1])
    }
  }
  for (let row = 0, column = 0; row < rows && column < columns;) {
    if (page[start + row] === render[start + column]) partners[start + column++] = start + row++
    else if (longest[row + 1][column] >= longest[row][column + 1]) row += 1
    else column += 1
  }
  return partners
}

/**
 * What the server added, for the page. Not one that holds something the
 * page has elsewhere, which the morph brings.
 *
 * @param {Node} served - the server's node
 * @returns {Node | null}
 */
function newlyServed(served) {
  if (served.nodeType === Node.ELEMENT_NODE &&
      [served, ...served.querySelectorAll("[id]")].some(({ id }) => id && document.getElementById(id))) return null

  return document.importNode(served, true)
}

/**
 * Moves a node with what it holds as it is, where the browser can.
 *
 * @param {Element} parent
 * @param {Node} node
 * @param {Node} before
 */
function moveBefore(parent, node, before) {
  if (node.isConnected && typeof parent.moveBefore === "function") parent.moveBefore(node, before)
  else parent.insertBefore(node, before)
}

const byId = (tree, id) => tree.querySelector(`#${CSS.escape(id)}`)
const rootOf = (element) => element.closest?.(ROOT) ?? null
const kindOf = (root) => `[data-slot="${CSS.escape(root.dataset.slot ?? "")}"]`
const textOf = (element) => element.textContent.replace(/\s+/g, " ").trim()

/**
 * The elements of a root that are not in what it opens.
 *
 * @param {Element} root
 * @param {string} selector
 * @returns {Element[]}
 */
function own(root, selector) {
  return [...root.querySelectorAll(selector)].filter((element) => {
    const content = element.closest(CONTENT)
    return !content || !root.contains(content) || content === root
  })
}

const openerOf = (root) => (root ? own(root, OPENER)[0] ?? null : null)

/**
 * The parts a root opens, at home or by the id its trigger names.
 *
 * @param {Element} root
 * @returns {Element[]}
 */
function contentsOf(root) {
  return [...root.querySelectorAll(PANEL)].filter((content) => rootOf(content.parentElement) === root)
}

/**
 * What a person would call a root: by its label, the names of the fields
 * it is for, and what its trigger says; by its title where nothing on the
 * page opens it. Nothing when it has none of these.
 *
 * @param {Element} root
 * @returns {string | null}
 */
function calledBy(root) {
  const fields = [root, ...own(root, "[name]")].map((field) => field.getAttribute("name")).filter(Boolean)
  const opener = root.matches("input, select, textarea") ? root : own(root, OPENER)[0]
  const title = opener ? null : root.querySelector(TITLE)
  const label = opener?.getAttribute("aria-label")
  // The text of a field's trigger is its value.
  const text = opener && !label && fields.length === 0 ? textOf(opener) : ""
  const said = [root.getAttribute("aria-label"), fields.join(" "), label, text, opener?.getAttribute("href"), title && textOf(title)]

  return said.some(Boolean) ? JSON.stringify(said.map((part) => part || "")) : null
}

/**
 * Remembers where a root stands among those of its kind that are called
 * the same, for the focus alone: the server's in its place, as long as
 * there are as many of them.
 *
 * @param {Element} root
 * @returns {() => Element | null} the root in that place now
 */
function placeAmongLike(root) {
  const [kind, name] = [kindOf(root), calledBy(root)]
  const like = () => [...document.querySelectorAll(kind)].filter((candidate) => calledBy(candidate) === name)
  const before = like()

  return () => {
    const now = like()
    return now.length === before.length ? now[before.indexOf(root)] ?? null : null
  }
}

/**
 * The id of the nearest element around a root that a caller named, up to
 * the edge of the morph.
 *
 * @param {Element} root
 * @param {Node} boundary
 * @returns {string}
 */
function scopeOf(root, boundary) {
  let at = root
  while (at && at !== boundary) {
    if (at !== root && at.id && !TOKEN.test(at.id) && !staying.has(at) && !at.id.startsWith(LENT_ID_PREFIX)) return at.id
    at = (placeholderOf(at) ?? takenOut.get(at) ?? at).parentNode
  }
  return ""
}

/**
 * What a person could do in some popups by a press: the addresses their
 * links and forms go to, with what the forms would send of their own.
 * What opened from inside one, and stands in a container, counts as in it.
 *
 * @param {Element[]} popups
 * @returns {Set<string>}
 */
function deedsIn(popups) {
  const trees = new Set(popups)
  const deeds = new Set()
  const away = [...portaledContents().map((content) => [content, placeholderOf(content)]), ...takenOut]

  // A set grows as it is walked: what is in what was found comes after it.
  for (const tree of trees) {
    for (const [part, mark] of away) if (tree.contains(mark)) trees.add(part)
    for (const element of tree.querySelectorAll(DEEDS)) for (const deed of deedsOf(element)) deeds.add(deed)
    // A button may send a form that stands elsewhere on the page.
    for (const button of tree.querySelectorAll("button[form], input[form]")) {
      const id = button.getAttribute("form")
      if (!TOKEN.test(id)) deeds.add(`form #${id}`)
      const form = button.getRootNode().querySelector(`#${CSS.escape(id)}`)
      if (!form || tree.contains(form)) continue

      for (const element of [form, ...form.querySelectorAll(DEEDS)]) for (const deed of deedsOf(element)) deeds.add(deed)
    }
  }
  return deeds
}

/**
 * What one element does or sends.
 *
 * @param {Element} element - one DEEDS selects
 * @returns {string[]}
 */
function deedsOf(element) {
  const said = (name) => element.getAttribute(name) ?? ""
  const deeds = []

  if (element.localName === "a") {
    const address = said("href")
    // Neither goes anywhere, nor is the same twice where its id is made up.
    if (address === "#" || (address.startsWith("#") && TOKEN.test(address))) return deeds

    deeds.push(`link ${said("data-turbo-method")} ${address}`)
  }
  if (element.localName === "form") deeds.push(`form ${said("action")}`)
  if (element.hasAttribute("formaction")) deeds.push(`form ${said("formaction")}`)

  const name = said("name")
  if (element.localName === "input" && element.type === "hidden") {
    if (name && !RAILS_FIELDS.has(name)) deeds.push(`field ${name}${element.closest(CHOSEN) ? "" : `=${said("value")}`}`)
  } else if (name && element.matches('input, button:not([type="button"], [type="reset"])')) {
    deeds.push(`button ${name}=${said("value")}`)
  }
  return deeds
}

/**
 * Whether two popups may be of one thing by what they do. One may have
 * more in it than the other, an item added or taken away; where each does
 * something the other does not, they are of two things. A dialog that did
 * nothing is not the one of a render that now sends something.
 *
 * @param {Element[]} popups - those on the page
 * @param {Set<string>} here - what they do
 * @param {Set<string>} there - what the server's do
 * @returns {boolean}
 */
function mayBeSame(popups, here, there) {
  if (here.size === 0 && popups.some((popup) => popup.localName === "dialog")) {
    return ![...there].some((deed) => deed.startsWith("form ") || deed.startsWith("field "))
  }
  const holds = (all, some) => [...some].every((deed) => all.has(deed))

  return holds(here, there) || holds(there, here)
}

/**
 * The open popup or dialog a root stands in, wherever that one stands.
 *
 * @param {Element} root
 * @returns {Element | null}
 */
function openAround(root) {
  for (let at = root.parentNode; at; at = (placeholderOf(at) ?? at).parentNode) {
    if (placeholderOf(at) || (at.localName === "dialog" && at.open && at.dataset.slot)) return at
  }
  return null
}

/**
 * The made-up tokens of the components in some trees, by the shape of the
 * ids that carry each and what its component is called. The first tree's
 * own come under their shape alone; a name two components share is kept
 * with no token.
 *
 * @param {Element[]} trees
 * @returns {Map<string, string | null>}
 */
function groupsIn(trees) {
  const groups = new Map()
  const main = trees[0]

  for (const element of trees.flatMap((tree) => [tree, ...tree.querySelectorAll("[id]")])) {
    const token = element.id.match(TOKEN)?.[0]
    if (!token) continue

    // A trigger is a button, and names what it opens.
    const from = element.matches('[data-slot$="-trigger"]') ? element.parentElement : element
    const owner = from.closest('[data-component], [data-slot$="-sub"], [data-slot$="-menu"]') ??
      (main.contains(element) ? main : element)
    const home = owner === main || (!main.contains(element) && !trees.slice(1).some((tree) => tree !== owner && tree.contains(owner)))
    const name = home ? "" : calledBy(owner)
    const key = JSON.stringify([element.id.replace(TOKEN, ""), name])

    groups.set(key, name === null || (groups.has(key) && groups.get(key) !== token) ? null : token)
  }
  return groups
}

/**
 * Puts on the server's part the tokens a layer added to the page's.
 *
 * @param {Element} content - the popup, on the page
 * @param {Element} part - the server's popup
 * @param {string} name - the attribute
 * @param {(token: string) => boolean} belongs - whether a token is a layer's
 */
function takeTokens(content, part, name, belongs) {
  const tokens = (element) => (element.getAttribute(name) ?? "").split(/\s+/).filter(Boolean)
  const served = tokens(part)
  const added = tokens(content).filter((token) => belongs(token) && !served.includes(token))

  if (added.length > 0) part.setAttribute(name, [...served, ...added].join(" "))
}

/**
 * Morphs a popup whose container was no part of the morph, by the action
 * Turbo gives a stream, run at once.
 *
 * @param {Element} content - the popup, on the page
 * @param {Element} part - the server's popup
 */
function morphAlone(content, part) {
  const stream = document.createElement("turbo-stream")
  const template = document.createElement("template")

  stream.setAttribute("action", "replace")
  stream.setAttribute("method", "morph")
  stream.setAttribute("target", content.id)
  template.content.append(part)
  stream.append(template)
  stream.performAction?.()
}

/**
 * The mark the morph wrote for a popup, where it did not keep the page's.
 *
 * @param {string} data - what the mark says
 * @param {Element} content - the popup, on the page
 */
function findMark(data, content) {
  const comments = document.createTreeWalker(document.body, NodeFilter.SHOW_COMMENT)

  while (comments.nextNode()) {
    if (comments.currentNode.data !== data) continue
    rehome(content, comments.currentNode)
    return
  }
}
