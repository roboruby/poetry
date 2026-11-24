import { afterEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { keepsAttribute } from "@poetry/controllers/helpers/morph_guard"
import { resetScrollLock } from "@poetry/controllers/helpers/scroll_lock"

// The serverOpen value of the dialog family (dialog, sheet, drawer): the
// server's word, which only the server writes. What this file proves: a
// dialog rendered open opens once when it arrives; a server render that
// changes the value opens or closes it; what a person did is never
// overruled by a render that says the same thing again; a dialog moved in
// the DOM does not reopen; and Turbo's cached preview is left closed for
// the fresh page to open. That the dialog is truly modal, and that a
// morph delivers the change, is the browser gate's job (rake
// test:morph_state) - jsdom's dialog is a shim.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const el = (id) => document.getElementById(id)

const markup = (identifier, { open = null, values = "" } = {}) => `
  <div id="root" data-controller="${identifier}"
       ${open === null ? "" : `data-${identifier}-server-open-value="${open}"`} ${values}>
    <button id="trigger" type="button" data-action="${identifier}#open">Open</button>
    <dialog id="dlg" data-closed data-${identifier}-target="dialog"
            data-action="cancel->${identifier}#close click->${identifier}#backdropClose">
      <p>content</p>
      <button id="closer" type="button" data-action="${identifier}#close">Close</button>
    </dialog>
  </div>`

let application = null

async function mount(identifier, options) {
  resetScrollLock()
  document.body.style.overflow = ""
  document.body.innerHTML = markup(identifier, options)
  application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
}

// application.stop() does not disconnect live controllers: remove the root
// while the application still observes, so each scope tears down.
afterEach(async () => {
  el("root")?.remove()
  await nextFrame()
  application?.stop()
  application = null
  document.documentElement.removeAttribute("data-turbo-preview")
  vi.restoreAllMocks()
})

const serverSays = async (identifier, open) => {
  if (open === null) el("root").removeAttribute(`data-${identifier}-server-open-value`)
  else el("root").setAttribute(`data-${identifier}-server-open-value`, String(open))
  await nextFrame()
}

describe("poetry--core--dialog: the serverOpen value", () => {
  const dialog = "poetry--core--dialog"

  it("a dialog rendered open opens as a modal when it arrives, once, with the scroll locked", async () => {
    const showModal = vi.spyOn(HTMLDialogElement.prototype, "showModal")
    await mount(dialog, { open: true })

    expect(showModal).toHaveBeenCalledTimes(1)
    expect(el("dlg").open).toBe(true)
    expect(el("dlg").hasAttribute("data-open")).toBe(true)
    expect(el("dlg").hasAttribute("data-closed")).toBe(false)
    expect(document.body.style.overflow).toBe("hidden")
  })

  it("a dialog rendered without the value, or with it false, stays closed", async () => {
    await mount(dialog)
    expect(el("dlg").open).toBe(false)

    el("root").remove()
    await nextFrame()
    application.stop()
    await mount(dialog, { open: false })

    expect(el("dlg").open).toBe(false)
    expect(document.body.style.overflow).toBe("")
  })

  it("a server render that turns the value on opens it, and one that takes it away closes it", async () => {
    await mount(dialog)

    await serverSays(dialog, true)
    expect(el("dlg").open).toBe(true)
    expect(document.body.style.overflow).toBe("hidden")

    await serverSays(dialog, null)
    expect(el("dlg").open).toBe(false)
    expect(el("dlg").hasAttribute("data-closed")).toBe(true)
    expect(document.body.style.overflow).toBe("")
  })

  it("the controller never writes the value: opening and closing by hand leave the attribute alone", async () => {
    await mount(dialog)
    el("trigger").click()
    expect(el("root").hasAttribute(`data-${dialog}-server-open-value`)).toBe(false)

    el("root").remove()
    await nextFrame()
    application.stop()
    await mount(dialog, { open: true })
    el("closer").click()

    expect(el("dlg").open).toBe(false)
    expect(el("root").getAttribute(`data-${dialog}-server-open-value`)).toBe("true")
  })

  // Eight other controllers keep a value named open true to the screen.
  // This one is the server's word, so it is not named open: a tool or a
  // script that reads it must not take it for the dialog's state.
  it("is not named open: a dialog a click opened still reads the server's word, false", async () => {
    await mount(dialog)
    el("trigger").click()
    const controller = application.getControllerForElementAndIdentifier(el("root"), dialog)

    expect(el("dlg").open).toBe(true)
    expect(controller.serverOpenValue).toBe(false)
    expect("openValue" in controller).toBe(false)
  })

  it("what a person closed stays closed under a render that still says open", async () => {
    await mount(dialog, { open: true })
    el("closer").click()

    await serverSays(dialog, true)

    expect(el("dlg").open).toBe(false)
  })

  it("what a person opened stays open under a render that still says closed", async () => {
    await mount(dialog, { open: false })
    el("trigger").click()

    await serverSays(dialog, false)

    expect(el("dlg").open).toBe(true)
  })

  it("a dialog moved in the DOM connects again and does not reopen what a person closed", async () => {
    await mount(dialog, { open: true })
    el("closer").click()
    const root = el("root")

    root.remove()
    await nextFrame()
    document.body.append(root)
    await nextFrame()

    expect(el("dlg").open).toBe(false)
    el("trigger").click()
    expect(el("dlg").open, "the controller is connected again").toBe(true)
  })

  it("after a move, a server change still lands", async () => {
    await mount(dialog, { open: true })
    el("closer").click()
    const root = el("root")
    root.remove()
    await nextFrame()
    document.body.append(root)
    await nextFrame()

    await serverSays(dialog, null)
    await serverSays(dialog, true)

    expect(el("dlg").open).toBe(true)
  })

  // The server's markup never carries an open dialog, so the next morph
  // would take the open attribute off one that is still modal. A value's
  // callback runs inside the morph's own window, where the guard takes
  // every write for the morph's: the controller claims what it wrote.
  it("an open made on the server's word during a morph is kept from the next morph", async () => {
    await mount(dialog)

    document.dispatchEvent(new CustomEvent("turbo:before-morph-element"))
    await serverSays(dialog, true)

    expect(el("dlg").open).toBe(true)
    expect(keepsAttribute(el("dlg"), "open")).toBe(true)
    expect(keepsAttribute(el("dlg"), "data-open")).toBe(true)
    expect(keepsAttribute(el("dlg"), "data-closed")).toBe(true)
  })

  it("an open made on arrival is kept from the next morph too", async () => {
    await mount(dialog, { open: true })

    expect(keepsAttribute(el("dlg"), "open")).toBe(true)
    expect(keepsAttribute(el("dlg"), "data-open")).toBe(true)
  })

  it("Turbo's cached preview is left closed, for the fresh page to open", async () => {
    document.documentElement.setAttribute("data-turbo-preview", "")
    await mount(dialog, { open: true })

    expect(el("dlg").open).toBe(false)
    expect(document.body.style.overflow).toBe("")
  })
})

describe("poetry--core--sheet: the serverOpen value", () => {
  const sheet = "poetry--core--sheet"

  it("a sheet rendered open arrives through the sheet's own entrance", async () => {
    await mount(sheet, { open: true })

    expect(el("dlg").open).toBe(true)
    expect(el("dlg").hasAttribute("data-open")).toBe(true)
    expect(document.body.style.overflow).toBe("hidden")
  })

  it("a server render opens and closes it", async () => {
    await mount(sheet)

    await serverSays(sheet, true)
    expect(el("dlg").open).toBe(true)

    await serverSays(sheet, null)
    expect(el("dlg").open).toBe(false)
  })
})

describe("poetry--core--drawer: the serverOpen value", () => {
  const drawer = "poetry--core--drawer"

  it("a drawer rendered open arrives as a modal", async () => {
    const showModal = vi.spyOn(HTMLDialogElement.prototype, "showModal")
    await mount(drawer, { open: true })

    expect(showModal).toHaveBeenCalledTimes(1)
    expect(el("dlg").open).toBe(true)
    expect(el("dlg").hasAttribute("data-open")).toBe(true)
  })

  it("a drawer that is not modal arrives with show(), and takes no scroll lock", async () => {
    const showModal = vi.spyOn(HTMLDialogElement.prototype, "showModal")
    const show = vi.spyOn(HTMLDialogElement.prototype, "show")
    await mount(drawer, { open: true, values: `data-${drawer}-modal-value="false"` })

    expect(showModal).not.toHaveBeenCalled()
    expect(show).toHaveBeenCalledTimes(1)
    expect(el("dlg").open).toBe(true)
    expect(document.body.style.overflow).toBe("")
  })

  it("a server render opens and closes it", async () => {
    await mount(drawer)

    await serverSays(drawer, true)
    expect(el("dlg").open).toBe(true)

    await serverSays(drawer, null)
    expect(el("dlg").open).toBe(false)
  })
})
