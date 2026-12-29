import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import FileInputController from "@poetry/controllers/file_input_controller"
import { morphChildren } from "./support/morph"

// poetry--core--file-input JS-unit: the dropzone's reflection beside the
// file-drop controller - a selection (picker or drop) becomes one chip per
// file cloned from the server's template (textContent, never innerHTML),
// flips data-populated and reveals clear; the rejections fill the
// role=alert list; remove drops a chip through the file-drop controller;
// clear empties everything and never re-opens the picker; image previews
// ride object URLs released with the chip; immediate mode runs the queue
// and draws its states, on-submit mode follows Rails' events. With
// rejections "chips" a refused file stays listed as a chip in the error
// state, counted in one alert line, until it is removed, and a removal
// offers the files refused for the count alone again. Click-to-
// browse is the <label>'s platform behavior - not JS, not here.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const el = (id) => document.getElementById(id)

const file = (name, size = 10, type = "text/plain") => new File([new Uint8Array(size)], name, { type, lastModified: 0 })

// jsdom's input.files is not assignable with a plain array - swap it for
// a writable data property so the controllers' assignments land.
const writableFiles = (input) => {
  Object.defineProperty(input, "files", { writable: true, configurable: true, value: [] })
}

const drag = (type, files = [], types = ["Files"]) => {
  const event = new Event(type, { bubbles: true, cancelable: true })
  event.dataTransfer = { files, types, items: files.map((f) => ({ kind: "file", type: f.type })) }
  return event
}

const chips = () => Array.from(el("items").querySelectorAll("[data-slot=attachment]"))

// The chip's words as the component hands them to the intake with
// rejections "chips": no file name, the chip's title says it.
const CHIP_WORDS = JSON.stringify({
  "file-invalid-type": "Not an accepted file type",
  "file-too-large": "Larger than {size}",
  "too-many-files": { one: "Not added: at most 1 file", other: "Not added: at most {count} files" }
})

// What a component adds for rejections "chips": the controller's value,
// the chip's words on the intake, and the count line's two templates on
// the rejections list. Nothing of it renders unless asked for.
const kept = (rejections, templates) => ({
  root: [
    rejections ? `data-poetry--core--file-input-rejections-value="${rejections}"` : "",
    rejections === "chips" ? `data-poetry--core--file-drop-messages-value='${CHIP_WORDS}'` : ""
  ].join(" "),
  errors: rejections === "chips" && templates ? `data-one="1 file left out" data-other="%{count} files left out"` : ""
})

const limits = ({ maxFiles, maxSize }) => [
  maxFiles ? `data-poetry--core--file-drop-max-files-value="${maxFiles}"` : "",
  maxSize ? `data-poetry--core--file-drop-max-size-value="${maxSize}"` : ""
].join(" ")

const markup = ({ multiple = false, disabled = false, accept = "", upload = "none", preview = false,
  rejections = null, templates = true, maxFiles = 0, maxSize = 0 } = {}) => `
  <form id="form">
  <div id="zone" data-slot="file-input" data-component="file-input"
       data-controller="poetry--core--file-drop poetry--core--file-input"
       data-poetry--core--file-drop-multiple-value="${multiple}"
       data-poetry--core--file-drop-accept-value="${accept}" ${limits({ maxFiles, maxSize })}
       data-poetry--core--file-input-multiple-value="${multiple}" ${kept(rejections, templates).root}
       data-poetry--core--file-input-upload-value="${upload}"
       data-poetry--core--file-input-name-value="post[files][]"
       data-poetry--core--file-input-url-value="/rails/active_storage/direct_uploads"
       data-poetry--core--file-input-preview-value="${preview}"
       data-poetry--core--file-input-messages-value='{"failed":"{name} failed","busy":"Hold on"}'
       data-action="poetry:file-drop:files->poetry--core--file-input#files poetry:composer:sent->poetry--core--file-input#discard">
    <label>
      <input id="input" type="file" name="post[files][]" ${multiple ? "multiple" : ""} ${disabled ? "disabled" : ""}
             data-poetry--core--file-drop-target="input"
             data-poetry--core--file-input-target="input">
      <span data-slot="file-input-prompt">Drag and drop</span>
    </label>
    <div id="items" data-poetry--core--file-input-target="items"
         data-action="turbo:before-morph-element->poetry--core--file-input#keep"></div>
    <ul id="errors" role="alert" hidden data-poetry--core--file-input-target="errors" ${kept(rejections, templates).errors}></ul>
    <button id="clear" type="button" data-poetry--core--file-input-target="clear"
            data-action="click->poetry--core--file-input#clear">Clear</button>
    <template data-poetry--core--file-input-target="template">
      <div data-slot="attachment" data-upload-state="done">
        <div data-slot="attachment-media">F</div>
        <span data-slot="attachment-title"></span>
        <span data-slot="attachment-description"></span>
        <div data-slot="attachment-progress" role="progressbar" aria-valuenow="0" hidden>
          <div data-slot="progress-indicator"></div><span data-slot="progress-value"></span>
        </div>
        <button type="button" data-upload-action="retry" hidden data-action="click->poetry--core--file-input#retry">retry</button>
        <button type="button" data-upload-action="remove" data-action="click->poetry--core--file-input#remove">remove</button>
      </div>
    </template>
  </div>
  </form>`

// The stand-in for Rails' DirectUpload the immediate tests drive.
class FakeDirectUpload {
  static instances = []

  constructor(file, url, delegate) {
    Object.assign(this, { file, url, delegate, callback: null })
    FakeDirectUpload.instances.push(this)
  }

  create(callback) {
    this.callback = callback
    this.xhr = { upload: new EventTarget(), abort: () => callback("aborted", null) }
    this.delegate?.directUploadWillStoreFileWithXHR?.(this.xhr)
  }

  progress(loaded, total) {
    const event = new Event("progress")
    Object.assign(event, { lengthComputable: true, loaded, total })
    this.xhr.upload.dispatchEvent(event)
  }

  succeed() {
    this.callback(null, { signed_id: `sid-${this.file.name}`, filename: this.file.name })
  }

  fail() {
    this.callback("Status: 500", null)
  }
}

describe("poetry--core--file-input", () => {
  let application

  beforeEach(async () => {
    document.body.innerHTML = `<div id="host"></div>`
    application = Application.start()
    registerPoetryControllers(application)
    FakeDirectUpload.instances = []
    FileInputController.loadDirectUpload = async () => FakeDirectUpload
    await nextFrame()
    // The zone leaves the document before the application stops, so the
    // file-drop controller's document listeners go with it.
    return async () => {
      el("zone")?.remove()
      await nextFrame()
      application.stop()
    }
  })

  async function mount(options = {}) {
    el("host").innerHTML = markup(options)
    await nextFrame()
    writableFiles(el("input"))
  }

  const pick = async (...files) => {
    el("input").files = files
    el("input").dispatchEvent(new Event("change", { bubbles: true }))
    await nextFrame()
  }

  it("a picker change clones one chip per file (name + size), flips data-populated, reveals clear, dispatches", async () => {
    await mount()
    const seen = []
    el("zone").addEventListener("poetry:file-input:change", (event) => seen.push(event.detail.names))

    await pick(file("report.pdf", 2048))

    expect(chips().length).toBe(1)
    expect(chips()[0].querySelector("[data-slot=attachment-title]").textContent).toBe("report.pdf")
    expect(chips()[0].querySelector("[data-slot=attachment-description]").textContent).toBe("2.0 KB")
    expect(chips()[0].getAttribute("data-upload-state")).toBe("done")
    expect(el("zone").hasAttribute("data-populated")).toBe(true)
    expect(el("clear").hidden).toBe(false)
    expect(seen).toEqual([["report.pdf"]])
    expect(el("items").querySelector("template")).toBeNull()
  })

  it("each chip's Remove and Retry are named after its file, so two chips' buttons are told apart", async () => {
    await mount({ multiple: true })

    await pick(file("report.pdf", 2048), file("notes.txt", 12))

    const name = (button) => button.getAttribute("aria-labelledby").split(" ").map((id) => document.getElementById(id).textContent).join(" ")
    const names = chips().map((chip) => Array.from(chip.querySelectorAll("button"), name))

    expect(names).toEqual([["retry report.pdf", "remove report.pdf"], ["retry notes.txt", "remove notes.txt"]])
    expect(new Set(Array.from(el("items").querySelectorAll("[id]"), (node) => node.id)).size).toBe(6)
  })

  it("the drag styling rides the root: two enters + one leave stay dragging; the second clears", async () => {
    await mount()

    el("zone").dispatchEvent(drag("dragenter"))
    el("zone").dispatchEvent(drag("dragenter")) // crossing INTO a child fires again

    expect(el("zone").hasAttribute("data-dragging")).toBe(true)

    el("zone").dispatchEvent(drag("dragleave"))

    expect(el("zone").hasAttribute("data-dragging")).toBe(true)

    el("zone").dispatchEvent(drag("dragleave"))

    expect(el("zone").hasAttribute("data-dragging")).toBe(false)
  })

  it("drop assigns the files to the native input and the chips follow; a later drop appends", async () => {
    await mount({ multiple: true })

    el("zone").dispatchEvent(drag("drop", [file("a.txt"), file("b.txt")]))
    await nextFrame()

    expect(Array.from(el("input").files).map((f) => f.name)).toEqual(["a.txt", "b.txt"])
    expect(chips().length).toBe(2)
    expect(el("errors").hidden).toBe(true)

    el("zone").dispatchEvent(drag("drop", [file("c.txt")]))
    await nextFrame()

    expect(chips().map((chip) => chip.querySelector("[data-slot=attachment-title]").textContent)).toEqual(["a.txt", "b.txt", "c.txt"])
  })

  it("a rejected file fills the role=alert list with its message, and the next clean drop empties it", async () => {
    await mount({ multiple: true, accept: ".txt" })

    el("zone").dispatchEvent(drag("drop", [file("a.txt"), file("b.png", 10, "image/png")]))
    await nextFrame()

    expect(chips().length).toBe(1)
    expect(el("errors").hidden).toBe(false)
    expect(el("errors").children.length).toBe(1)
    expect(el("errors").textContent).toContain("b.png")
    // A line and no list item: the list is an alert, which is not a list.
    expect(Array.from(el("errors").children, (line) => [line.tagName, line.getAttribute("data-slot"), line.getAttribute("role")]))
      .toEqual([["LI", "file-input-error", "presentation"]])

    el("zone").dispatchEvent(drag("drop", [file("c.txt")]))
    await nextFrame()

    expect(el("errors").hidden).toBe(true)
    expect(chips().length).toBe(2)
  })

  it("a chip's remove button drops the file from the selection through the file-drop controller", async () => {
    await mount({ multiple: true })
    await pick(file("a.txt"), file("b.txt"))

    expect(chips().length).toBe(2)

    chips()[0].querySelector("[data-upload-action=remove]").click()
    await nextFrame()

    expect(Array.from(el("input").files).map((f) => f.name)).toEqual(["b.txt"])
    expect(chips().length).toBe(1)
    expect(chips()[0].querySelector("[data-slot=attachment-title]").textContent).toBe("b.txt")
  })

  it("discard drops the delivered files a host names and keeps the rest; the event travels on", async () => {
    await mount({ multiple: true })
    const a = file("a.txt")
    const b = file("b.txt")
    await pick(a, b)
    const heard = []

    document.addEventListener("poetry:composer:sent", (event) => heard.push(event.detail.files.length), { once: true })
    el("zone").dispatchEvent(new CustomEvent("poetry:composer:sent", { bubbles: true, detail: { files: [a] } }))
    await nextFrame()

    expect(heard).toEqual([1])
    expect(Array.from(el("input").files).map((f) => f.name)).toEqual(["b.txt"])
    expect(chips().map((chip) => chip.querySelector("[data-slot=attachment-title]").textContent)).toEqual(["b.txt"])
    expect(el("zone").hasAttribute("data-populated")).toBe(true)
  })

  it("discard without a list empties the selection", async () => {
    await mount({ multiple: true })
    await pick(file("a.txt"), file("b.txt"))

    el("zone").dispatchEvent(new CustomEvent("poetry:composer:sent", { bubbles: true }))
    await nextFrame()

    expect(Array.from(el("input").files)).toEqual([])
    expect(chips().length).toBe(0)
    expect(el("zone").hasAttribute("data-populated")).toBe(false)
  })

  it("a morph leaves the chips' container alone: the files are still in the input", async () => {
    await mount({ multiple: true })
    await pick(file("a.txt"))
    const morphing = (target) => {
      const event = new CustomEvent("turbo:before-morph-element", { bubbles: true, cancelable: true })

      target.dispatchEvent(event)
      return event.defaultPrevented
    }

    expect(morphing(el("items"))).toBe(true)
    expect(morphing(chips()[0])).toBe(false)
    expect(morphing(el("errors"))).toBe(false)
  })

  it("a morph gives an input whose files upload by themselves no name to post under", async () => {
    await mount({ multiple: true, upload: "immediate" })
    expect(el("input").hasAttribute("name")).toBe(false)
    await morphChildren({ children: [el("form")] }, markup({ multiple: true, upload: "immediate" }))
    expect(el("input").hasAttribute("name")).toBe(false)
  })

  it("a morph leaves the clear button with the files, and the input's name where the form posts them", async () => {
    await mount({ multiple: true })
    await pick(file("a.txt"))
    await nextFrame()
    await morphChildren({ children: [el("form")] }, markup({ multiple: true }))
    expect(el("input").getAttribute("name")).toBe("post[files][]")
    expect(el("zone").hasAttribute("data-populated")).toBe(true)
    expect(el("clear").hidden).toBe(false)
  })

  it("a morph leaves the words about a refused file in the alert it shows", async () => {
    await mount({ accept: "text/plain" })
    el("zone").dispatchEvent(drag("drop", [file("b.png", 10, "image/png")]))
    await nextFrame()
    await morphChildren({ children: [el("form")] }, markup({ accept: "text/plain" }))

    expect(el("errors").hidden).toBe(false)
    expect(el("errors").textContent).toContain("b.png")
  })

  it("image previews ride object URLs, released when the chip goes", async () => {
    const created = vi.fn(() => "blob:preview")
    const revoked = vi.fn()
    URL.createObjectURL = created
    URL.revokeObjectURL = revoked
    try {
      await mount({ multiple: true, preview: true })
      await pick(file("shot.png", 10, "image/png"), file("notes.txt"))

      const media = chips().map((chip) => chip.querySelector("[data-slot=attachment-media]"))

      expect(media[0].getAttribute("data-variant")).toBe("image")
      expect(media[0].querySelector("img").getAttribute("src")).toBe("blob:preview")
      expect(media[1].getAttribute("data-variant")).toBeNull()
      expect(created).toHaveBeenCalledTimes(1)

      chips()[0].querySelector("[data-upload-action=remove]").click()
      await nextFrame()

      expect(revoked).toHaveBeenCalledWith("blob:preview")
    } finally {
      delete URL.createObjectURL
      delete URL.revokeObjectURL
    }
  })

  it("clear empties the input, the chips, and the populated state - and never re-opens the picker", async () => {
    await mount()
    await pick(file("a.txt"))

    expect(el("zone").hasAttribute("data-populated")).toBe(true)

    const click = new MouseEvent("click", { bubbles: true, cancelable: true })
    el("input").files = []
    el("clear").dispatchEvent(click)
    await nextFrame()

    expect(click.defaultPrevented).toBe(true) // the label must not re-open the picker
    expect(el("zone").hasAttribute("data-populated")).toBe(false)
    expect(chips().length).toBe(0)
    expect(el("clear").hidden).toBe(true)
  })

  it("a disabled input keeps the zone inert (no dragging state, no drop assignment)", async () => {
    await mount({ disabled: true })

    el("zone").dispatchEvent(drag("dragenter"))

    expect(el("zone").hasAttribute("data-dragging")).toBe(false)

    el("zone").dispatchEvent(drag("drop", [file("a.txt")]))
    await nextFrame()

    expect(Array.from(el("input").files)).toEqual([])
    expect(chips().length).toBe(0)
  })

  describe("upload: immediate", () => {
    it("strips the input's name, uploads each file as it lands and draws the queue on the chips", async () => {
      await mount({ multiple: true, upload: "immediate" })
      const seen = []
      el("zone").addEventListener("poetry:file-input:upload", (event) => seen.push(`${event.detail.file.name}:${event.detail.state}`))

      expect(el("input").hasAttribute("name")).toBe(false)

      el("zone").dispatchEvent(drag("drop", [file("a.txt"), file("b.txt")]))
      await nextFrame()
      await nextFrame()

      expect(FakeDirectUpload.instances.map((u) => u.file.name)).toEqual(["a.txt", "b.txt"])
      expect(chips().map((chip) => chip.getAttribute("data-upload-state"))).toEqual(["uploading", "uploading"])
      const bar = chips()[0].querySelector("[data-slot=attachment-progress]")

      expect(bar.hidden).toBe(false)

      FakeDirectUpload.instances[0].progress(3, 4)

      expect(bar.getAttribute("aria-valuenow")).toBe("75")
      expect(bar.querySelector("[data-slot=progress-indicator]").style.width).toBe("75%")
      expect(bar.querySelector("[data-slot=progress-value]").textContent).toBe("75%")

      FakeDirectUpload.instances[0].succeed()

      expect(chips()[0].getAttribute("data-upload-state")).toBe("done")
      expect(bar.hidden).toBe(true)
      const hidden = el("form").querySelector("input[type=hidden]")

      expect(hidden.name).toBe("post[files][]")
      expect(hidden.value).toBe("sid-a.txt")

      FakeDirectUpload.instances[1].fail()

      expect(chips()[1].getAttribute("data-upload-state")).toBe("error")
      expect(chips()[1].querySelector("[data-slot=attachment-description]").textContent).toBe("b.txt failed")
      expect(chips()[1].querySelector("[data-upload-action=retry]").hidden).toBe(false)
      expect(seen).toEqual(["a.txt:queued", "b.txt:queued", "a.txt:uploading", "b.txt:uploading", "a.txt:uploading", "a.txt:done", "b.txt:error"])

      chips()[1].querySelector("[data-upload-action=retry]").click()
      await nextFrame()

      expect(chips()[1].getAttribute("data-upload-state")).toBe("uploading")
      expect(chips()[1].querySelector("[data-upload-action=retry]").hidden).toBe(true)
    })

    it("remove drops the chip, the file and the hidden input; the submit is held while uploads run", async () => {
      await mount({ multiple: true, upload: "immediate" })

      el("zone").dispatchEvent(drag("drop", [file("a.txt"), file("b.txt")]))
      await nextFrame()
      await nextFrame()
      FakeDirectUpload.instances[0].succeed()

      expect(el("form").querySelectorAll("input[type=hidden]").length).toBe(1)

      const held = new Event("submit", { bubbles: true, cancelable: true })
      el("form").dispatchEvent(held)

      expect(held.defaultPrevented).toBe(true) // b.txt is still in flight

      chips()[0].querySelector("[data-upload-action=remove]").click()
      await nextFrame()

      expect(el("form").querySelectorAll("input[type=hidden]").length).toBe(0)
      expect(Array.from(el("input").files).map((f) => f.name)).toEqual(["b.txt"])
      expect(chips().length).toBe(1)

      FakeDirectUpload.instances[1].succeed()
      const free = new Event("submit", { bubbles: true, cancelable: true })
      el("form").dispatchEvent(free)

      expect(free.defaultPrevented).toBe(false)
    })

    it("discard drops the signed ids of the delivered files and keeps the others", async () => {
      await mount({ multiple: true, upload: "immediate" })
      const a = file("a.txt")
      const b = file("b.txt")

      el("zone").dispatchEvent(drag("drop", [a, b]))
      await nextFrame()
      await nextFrame()
      FakeDirectUpload.instances.forEach((upload) => upload.succeed())
      const signed = () => Array.from(el("form").querySelectorAll("input[type=hidden]")).map((hidden) => hidden.value)

      expect(signed()).toEqual(["sid-a.txt", "sid-b.txt"])

      el("zone").dispatchEvent(new CustomEvent("poetry:composer:sent", { bubbles: true, detail: { files: [a] } }))
      await nextFrame()

      expect(signed()).toEqual(["sid-b.txt"])
      expect(chips().length).toBe(1)
    })

    it("clear cancels the queue and drops every signed id", async () => {
      await mount({ multiple: true, upload: "immediate" })

      el("zone").dispatchEvent(drag("drop", [file("a.txt"), file("b.txt")]))
      await nextFrame()
      await nextFrame()
      FakeDirectUpload.instances[0].succeed()
      el("input").files = []
      el("clear").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
      await nextFrame()

      expect(el("form").querySelectorAll("input[type=hidden]").length).toBe(0)
      expect(chips().length).toBe(0)
      expect(el("zone").hasAttribute("data-populated")).toBe(false)
    })
  })

  describe("rejections", () => {
    const drop = async (...files) => {
      el("zone").dispatchEvent(drag("drop", files))
      await nextFrame()
    }
    const titles = (list = chips()) => list.map((chip) => chip.querySelector("[data-slot=attachment-title]").textContent)
    const refused = () => chips().filter((chip) => chip.hasAttribute("data-rejected"))
    const reason = (chip) => chip.querySelector("[data-slot=attachment-description]").textContent
    const held = () => Array.from(el("input").files).map((f) => f.name)
    const remove = async (name) => {
      chips().find((chip) => titles([chip])[0] === name).querySelector("[data-upload-action=remove]").click()
      await nextFrame()
    }
    // What the host hears from the reflection, and what the intake reported.
    const listen = () => {
      const heard = { changes: [], sources: [] }

      el("zone").addEventListener("poetry:file-input:change", (event) => heard.changes.push(event.detail))
      el("zone").addEventListener("poetry:file-drop:files", (event) => heard.sources.push(event.detail.source))
      return heard
    }

    it.each([[null], ["lines"]])("lines, the default (%s): a refused file is a line and no chip, nothing is marked, a removal offers nothing", async (rejections) => {
      await mount({ multiple: true, maxFiles: 1, rejections })
      const heard = listen()

      await drop(file("a.txt"), file("b.txt"))

      expect(titles()).toEqual(["a.txt"])
      expect(Array.from(el("errors").children, (line) => line.textContent)).toEqual(["b.txt was not added: at most 1 file"])
      expect(el("zone").hasAttribute("data-rejected")).toBe(false)
      expect(heard.changes).toStrictEqual([{ names: ["a.txt"] }])

      await remove("a.txt")

      expect(held()).toEqual([])
      expect(chips().length).toBe(0)
      expect(el("errors").hidden).toBe(true)
      expect(el("errors").children.length).toBe(0)
      expect(el("clear").hidden).toBe(true)
      expect(heard.sources).toEqual(["drop", "remove"])
      expect(heard.changes).toStrictEqual([{ names: ["a.txt"] }, { names: [] }])
    })

    it("chips: a refused file stays listed after the accepted ones, in the error state with its reason, and is not in the input", async () => {
      await mount({ multiple: true, accept: ".txt", rejections: "chips" })
      const heard = listen()

      await drop(file("b.png", 10, "image/png"), file("a.txt"))

      expect(titles()).toEqual(["a.txt", "b.png"])
      expect(held()).toEqual(["a.txt"])
      expect(chips()[0].getAttribute("data-upload-state")).toBe("done")
      expect(chips()[0].hasAttribute("data-rejected")).toBe(false)
      expect(chips()[1].getAttribute("data-upload-state")).toBe("error")
      expect(chips()[1].getAttribute("data-rejected")).toBe("")
      expect(reason(chips()[1])).toBe("Not an accepted file type")
      expect(chips()[1].querySelector("[data-upload-action=retry]").hidden).toBe(true)
      expect(chips()[1].querySelector("[data-slot=attachment-progress]").hidden).toBe(true)
      expect(el("zone").getAttribute("data-rejected")).toBe("")
      expect(el("zone").hasAttribute("data-populated")).toBe(true)
      expect(el("errors").hidden).toBe(false)
      // One line, and no list item: the list is an alert, which is not a list.
      expect(Array.from(el("errors").children, (line) => [line.getAttribute("data-slot"), line.getAttribute("role"), line.textContent]))
        .toEqual([["file-input-error", "presentation", "1 file left out"]])
      expect(heard.changes).toStrictEqual([{ names: ["a.txt"], rejected: ["b.png"] }])
    })

    it("chips: every reason of a file is on its chip, and several refused files are counted in the other template", async () => {
      await mount({ multiple: true, accept: ".txt", maxSize: 1024, rejections: "chips" })

      await drop(file("big.png", 2048, "image/png"), file("big.txt", 2048))

      expect(titles(refused())).toEqual(["big.png", "big.txt"])
      expect(reason(refused()[0])).toBe("Not an accepted file type, Larger than 1.0 KB")
      expect(reason(refused()[1])).toBe("Larger than 1.0 KB")
      expect(el("errors").children.length).toBe(1)
      expect(el("errors").textContent).toBe("2 files left out")
      expect(held()).toEqual([])
      expect(el("zone").hasAttribute("data-populated")).toBe(false)
      expect(el("clear").hidden).toBe(false)
    })

    it("chips: a refused chip's Remove is named after its file", async () => {
      await mount({ multiple: true, accept: ".txt", rejections: "chips" })

      await drop(file("b.png", 10, "image/png"))

      const button = refused()[0].querySelector("[data-upload-action=remove]")
      const name = button.getAttribute("aria-labelledby").split(" ").map((id) => document.getElementById(id).textContent).join(" ")

      expect(name).toBe("remove b.png")
    })

    it("chips: without the component's templates the count line falls back to English", async () => {
      await mount({ multiple: true, accept: ".txt", rejections: "chips", templates: false })

      await drop(file("a.png", 10, "image/png"))

      expect(el("errors").textContent).toBe("1 file was not added")

      await drop(file("b.png", 10, "image/png"))

      expect(el("errors").textContent).toBe("2 files were not added")
    })

    it("chips: a later clean drop leaves the refused chip and its line alone, and the new file lands ahead of the chip", async () => {
      await mount({ multiple: true, accept: ".txt", rejections: "chips" })
      await drop(file("b.png", 10, "image/png"), file("a.txt"))
      const line = el("errors").firstElementChild
      const chip = refused()[0]

      await drop(file("c.txt"))

      expect(titles()).toEqual(["a.txt", "c.txt", "b.png"])
      expect(refused()).toEqual([chip])
      // The same node: an alert written again would be said again.
      expect(el("errors").firstElementChild).toBe(line)
      expect(el("errors").hidden).toBe(false)
      expect(el("zone").hasAttribute("data-rejected")).toBe(true)
    })

    it("chips: removing a refused chip drops it; the line and the mark go with the last one, the selection stands, the host hears each", async () => {
      await mount({ multiple: true, accept: ".txt", rejections: "chips" })
      await drop(file("a.txt"), file("b.png", 10, "image/png"), file("c.png", 10, "image/png"))
      const heard = listen()

      await remove("b.png")

      expect(titles()).toEqual(["a.txt", "c.png"])
      expect(el("errors").textContent).toBe("1 file left out")
      expect(el("zone").hasAttribute("data-rejected")).toBe(true)

      await remove("c.png")

      expect(titles()).toEqual(["a.txt"])
      expect(held()).toEqual(["a.txt"])
      expect(el("errors").hidden).toBe(true)
      expect(el("errors").children.length).toBe(0)
      expect(el("zone").hasAttribute("data-rejected")).toBe(false)
      expect(el("clear").hidden).toBe(false)
      expect(heard.changes).toStrictEqual([{ names: ["a.txt"], rejected: ["c.png"] }, { names: ["a.txt"], rejected: [] }])
      // A refused file was never the intake's: its removal is not an intake event.
      expect(heard.sources).toEqual([])
    })

    it("chips: clear shows while only a refused file is listed, and hides when that chip is removed", async () => {
      await mount({ multiple: true, accept: ".txt", rejections: "chips" })

      await drop(file("b.png", 10, "image/png"))

      expect(el("clear").hidden).toBe(false)

      await remove("b.png")

      expect(chips().length).toBe(0)
      expect(el("clear").hidden).toBe(true)
    })

    it("chips: removing an accepted file offers the files refused for the count again, in arrival order, and the next one takes the place", async () => {
      await mount({ multiple: true, maxFiles: 2, rejections: "chips" })
      await drop(file("1.txt"), file("2.txt"), file("3.txt"))
      await drop(file("4.txt"))

      expect(titles()).toEqual(["1.txt", "2.txt", "3.txt", "4.txt"])
      expect(titles(refused())).toEqual(["3.txt", "4.txt"])
      expect(reason(refused()[0])).toBe("Not added: at most 2 files")
      expect(el("errors").textContent).toBe("2 files left out")
      const heard = listen()

      await remove("1.txt")

      expect(held()).toEqual(["2.txt", "3.txt"])
      expect(titles()).toEqual(["2.txt", "3.txt", "4.txt"])
      expect(titles(refused())).toEqual(["4.txt"])
      expect(chips()[1].getAttribute("data-upload-state")).toBe("done")
      expect(reason(chips()[1])).toBe("10 B")
      expect(el("errors").textContent).toBe("1 file left out")
      expect(heard.sources).toEqual(["remove", "add"])
      expect(heard.changes).toStrictEqual([
        { names: ["2.txt"], rejected: ["3.txt", "4.txt"] },
        { names: ["2.txt", "3.txt"], rejected: ["4.txt"] }
      ])

      await remove("2.txt")

      expect(held()).toEqual(["3.txt", "4.txt"])
      expect(refused()).toEqual([])
      expect(el("errors").hidden).toBe(true)
      expect(el("zone").hasAttribute("data-rejected")).toBe(false)
    })

    it("chips: a file refused for its type is not offered again, and waits as it is", async () => {
      await mount({ multiple: true, maxFiles: 1, accept: ".txt", rejections: "chips" })
      await drop(file("a.txt"), file("b.png", 10, "image/png"))
      const heard = listen()

      await remove("a.txt")

      expect(held()).toEqual([])
      expect(titles(refused())).toEqual(["b.png"])
      expect(heard.sources).toEqual(["remove"])
      expect(heard.changes).toStrictEqual([{ names: [], rejected: ["b.png"] }])
    })

    it("chips: clear empties both kinds and offers nothing", async () => {
      await mount({ multiple: true, maxFiles: 1, rejections: "chips" })
      await drop(file("a.txt"), file("b.txt"))
      const heard = listen()

      el("input").files = []
      el("clear").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
      await nextFrame()

      expect(chips().length).toBe(0)
      expect(held()).toEqual([])
      expect(el("errors").hidden).toBe(true)
      expect(el("errors").children.length).toBe(0)
      expect(el("zone").hasAttribute("data-rejected")).toBe(false)
      expect(el("clear").hidden).toBe(true)
      expect(heard.sources).toEqual(["clear"])
      expect(heard.changes).toStrictEqual([{ names: [], rejected: [] }])
    })

    it("chips: the same refused file dropped twice is one chip", async () => {
      await mount({ multiple: true, accept: ".txt", rejections: "chips" })
      await drop(file("b.png", 10, "image/png"))
      const chip = refused()[0]

      await drop(file("c.png", 10, "image/png"), file("b.png", 10, "image/png"))

      expect(titles()).toEqual(["b.png", "c.png"])
      expect(refused()[0]).toBe(chip)
      expect(el("errors").textContent).toBe("2 files left out")
    })

    it("chips: a removal that is not the person's offers nothing, and the file dropped again once there is room trades its refused chip for a plain one", async () => {
      await mount({ multiple: true, maxFiles: 1, rejections: "chips" })
      await drop(file("a.txt"), file("b.txt"))
      const heard = listen()

      // A host's discard: the delivered file leaves, the refused one waits.
      el("zone").dispatchEvent(new CustomEvent("poetry:composer:sent", { bubbles: true }))
      await nextFrame()

      expect(held()).toEqual([])
      expect(titles(refused())).toEqual(["b.txt"])
      expect(heard.sources).toEqual(["remove"])

      await drop(file("b.txt"))

      expect(held()).toEqual(["b.txt"])
      expect(titles()).toEqual(["b.txt"])
      expect(refused()).toEqual([])
      expect(chips()[0].getAttribute("data-upload-state")).toBe("done")
      expect(el("errors").hidden).toBe(true)
      expect(el("zone").hasAttribute("data-rejected")).toBe(false)
    })

    it("chips: in a zone that takes one file the second waits as a chip through a replacing drop, and takes the place on a removal", async () => {
      await mount({ rejections: "chips" })
      await drop(file("first.png"), file("second.png"))

      expect(held()).toEqual(["first.png"])
      expect(titles(refused())).toEqual(["second.png"])
      expect(reason(refused()[0])).toBe("Not added: at most 1 file")

      await drop(file("third.png"))

      expect(held()).toEqual(["third.png"])
      expect(titles()).toEqual(["third.png", "second.png"])

      await remove("third.png")

      expect(held()).toEqual(["second.png"])
      expect(titles()).toEqual(["second.png"])
      expect(refused()).toEqual([])
    })

    it("chips: a refused image shows its thumbnail too, released when its chip goes", async () => {
      const created = vi.fn(() => "blob:refused")
      const revoked = vi.fn()
      URL.createObjectURL = created
      URL.revokeObjectURL = revoked
      try {
        await mount({ multiple: true, maxSize: 5, preview: true, rejections: "chips" })
        await drop(file("big.png", 10, "image/png"))

        const media = refused()[0].querySelector("[data-slot=attachment-media]")

        expect(media.getAttribute("data-variant")).toBe("image")
        expect(media.querySelector("img").getAttribute("src")).toBe("blob:refused")

        await remove("big.png")

        expect(revoked).toHaveBeenCalledWith("blob:refused")
      } finally {
        delete URL.createObjectURL
        delete URL.revokeObjectURL
      }
    })

    it("chips: with immediate uploads a refused file is never uploaded, and uploads once it takes a place", async () => {
      await mount({ multiple: true, maxFiles: 1, upload: "immediate", rejections: "chips" })
      await drop(file("a.txt"), file("b.txt"))
      await nextFrame()

      expect(FakeDirectUpload.instances.map((upload) => upload.file.name)).toEqual(["a.txt"])
      expect(chips().map((chip) => chip.getAttribute("data-upload-state"))).toEqual(["uploading", "error"])

      FakeDirectUpload.instances[0].succeed()

      expect(Array.from(el("form").querySelectorAll("input[type=hidden]"), (hidden) => hidden.value)).toEqual(["sid-a.txt"])

      await remove("a.txt")
      await nextFrame()

      expect(el("form").querySelectorAll("input[type=hidden]").length).toBe(0)
      expect(FakeDirectUpload.instances.map((upload) => upload.file.name)).toEqual(["a.txt", "b.txt"])
      expect(titles()).toEqual(["b.txt"])
      expect(chips()[0].getAttribute("data-upload-state")).toBe("uploading")
      expect(refused()).toEqual([])
    })
  })

  // A chip's Remove pressed from the keyboard goes with its chip, and a
  // removed element drops focus to the page: the controller hands it on.
  // Enter and Space on a button are a click that counts no press (detail
  // 0), which is what click() dispatches; a pointer's click counts one.
  describe("focus after a removal", () => {
    const drop = async (...files) => {
      el("zone").dispatchEvent(drag("drop", files))
      await nextFrame()
    }
    const removeOf = (name) => chips()
      .find((chip) => chip.querySelector("[data-slot=attachment-title]").textContent === name)
      .querySelector("[data-upload-action=remove]")
    // What holds focus, as a person would name it.
    const focused = () => {
      const active = document.activeElement
      const chip = active.closest?.("[data-slot=attachment]")

      if (chip) return `${active.getAttribute("data-upload-action")} ${chip.querySelector("[data-slot=attachment-title]").textContent}`
      return active === document.body ? "the page" : active.id
    }
    const byKeyboard = async (name) => {
      removeOf(name).focus()
      removeOf(name).click()
      await nextFrame()
    }
    const byPointer = async (name, { takesFocus = true } = {}) => {
      if (takesFocus) removeOf(name).focus()
      removeOf(name).dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, detail: 1 }))
      await nextFrame()
    }

    it("goes to the Remove of the chip that follows, to the one before when the last chip went, and to the native input when none is left", async () => {
      await mount({ multiple: true })
      await pick(file("a.txt"), file("b.txt"), file("c.txt"))

      await byKeyboard("a.txt")

      expect(focused()).toBe("remove b.txt")

      await byKeyboard("c.txt")

      expect(focused()).toBe("remove b.txt")

      await byKeyboard("b.txt")

      expect(chips().length).toBe(0)
      expect(focused()).toBe("input")
    })

    it("a pointer's press moves focus to no other control, whether or not the browser focused the button it pressed", async () => {
      await mount({ multiple: true })
      await pick(file("a.txt"), file("b.txt"), file("c.txt"))

      await byPointer("a.txt")

      expect(focused()).toBe("the page")

      el("clear").focus()
      await byPointer("b.txt", { takesFocus: false })

      expect(chips().length).toBe(1)
      expect(focused()).toBe("clear")
    })

    it("a removal by keyboard made while focus is elsewhere leaves it there", async () => {
      await mount({ multiple: true })
      await pick(file("a.txt"), file("b.txt"))
      el("clear").focus()

      removeOf("a.txt").click()
      await nextFrame()

      expect(chips().length).toBe(1)
      expect(focused()).toBe("clear")
    })

    it("focus a host moved as the selection changed stays where the host put it", async () => {
      await mount({ multiple: true })
      await pick(file("a.txt"), file("b.txt"))
      el("zone").addEventListener("poetry:file-input:change", () => el("clear").focus())

      await byKeyboard("a.txt")

      expect(focused()).toBe("clear")
    })

    it("chips: a refused chip hands focus on as an accepted one does, and the file that takes a removed one's place is the chip that follows", async () => {
      await mount({ multiple: true, maxFiles: 2, accept: ".txt", rejections: "chips" })
      await drop(file("a.txt"), file("b.txt"), file("c.txt"), file("d.png", 10, "image/png"), file("e.png", 10, "image/png"))

      expect(chips().map((chip) => chip.hasAttribute("data-rejected"))).toEqual([false, false, true, true, true])

      // b.txt goes, c.txt waited for the count and takes the place, as a new chip.
      await byKeyboard("b.txt")

      expect(chips().map((chip) => chip.hasAttribute("data-rejected"))).toEqual([false, false, true, true])
      expect(focused()).toBe("remove c.txt")

      await byKeyboard("d.png")

      expect(focused()).toBe("remove e.png")

      await byKeyboard("e.png")

      expect(focused()).toBe("remove c.txt")
    })

    it("in a zone that takes one file the file that waited takes the place and the focus", async () => {
      await mount({ rejections: "chips" })
      await drop(file("first.png"), file("second.png"))

      await byKeyboard("first.png")

      expect(chips().length).toBe(1)
      expect(focused()).toBe("remove second.png")
    })

    it("with no chip left and an input that cannot take focus, focus goes to a trigger that opens the picker", async () => {
      await mount({ multiple: true })
      el("input").hidden = true
      el("zone").insertAdjacentHTML("beforeend", `
        <button id="off" type="button" disabled data-action="click->poetry--core--file-drop#open">Browse</button>
        <span hidden><button id="unseen" type="button" data-action="poetry--core--file-drop#open">Browse</button></span>
        <button id="browse" type="button" data-action="pointerdown->x#hold click->poetry--core--file-drop#open">Browse</button>`)
      await pick(file("a.txt"))

      await byKeyboard("a.txt")

      expect(focused()).toBe("browse")
    })

    it("with no chip left and nothing that adds files able to take focus, focus is left to the page", async () => {
      await mount({ multiple: true, disabled: false })
      await pick(file("a.txt"))
      el("input").disabled = true

      await byKeyboard("a.txt")

      expect(focused()).toBe("the page")
    })
  })

  // The clear button is hidden with the selection it clears, and a hidden
  // button drops focus to the page as a removed one does. It follows the
  // chips' rule: pressed from the keyboard it hands focus to the control
  // that adds files, and a pointer's press moves focus nowhere. jsdom
  // leaves focus on a hidden element, where a browser drops it to the
  // page, so "left alone" reads here as focus still on the button.
  describe("focus after the selection is cleared", () => {
    const focused = () => (document.activeElement === document.body ? "the page" : document.activeElement.id)
    const press = async (control, detail) => {
      control.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, detail }))
      await nextFrame()
    }
    // A hidden element loses focus to the page when the page next draws,
    // in a browser as here, so focus is read once a frame has been drawn.
    const drawn = async () => {
      await new Promise((resolve) => requestAnimationFrame(resolve))
      await nextFrame()
    }

    it("Enter or Space on the clear button hands focus to the native input", async () => {
      await mount({ multiple: true })
      await pick(file("a.txt"), file("b.txt"))
      el("clear").focus()
      el("input").files = []

      await press(el("clear"), 0)

      expect(chips().length).toBe(0)
      expect(el("clear").hidden).toBe(true)
      expect(focused()).toBe("input")
    })

    it("a refused file listed alone is cleared the same way", async () => {
      await mount({ accept: ".txt", rejections: "chips" })
      el("zone").dispatchEvent(drag("drop", [file("d.png", 10, "image/png")]))
      await nextFrame()
      expect(el("clear").hidden).toBe(false)
      el("clear").focus()

      await press(el("clear"), 0)

      expect(chips().length).toBe(0)
      expect(el("clear").hidden).toBe(true)
      expect(focused()).toBe("input")
    })

    it("a pointer's press hands focus nowhere, whether or not the browser focused the button", async () => {
      await mount({ multiple: true })
      await pick(file("a.txt"))
      el("clear").focus()
      el("input").files = []

      await press(el("clear"), 1)
      await drawn()

      expect(el("clear").hidden).toBe(true)
      expect(focused()).toBe("the page")

      await pick(file("b.txt"))
      el("form").insertAdjacentHTML("beforeend", `<button id="beside" type="button">Beside</button>`)
      el("beside").focus()
      el("input").files = []

      await press(el("clear"), 1)
      await drawn()

      expect(focused()).toBe("beside")
    })

    it("cleared from the keyboard while focus is elsewhere, focus stays there", async () => {
      await mount({ multiple: true })
      await pick(file("a.txt"))
      el("form").insertAdjacentHTML("beforeend", `<button id="beside" type="button">Beside</button>`)
      el("beside").focus()
      el("input").files = []

      await press(el("clear"), 0)

      expect(el("clear").hidden).toBe(true)
      expect(focused()).toBe("beside")
    })

    it("a host's control that clears and stays on the page keeps focus", async () => {
      await mount({ multiple: true })
      el("zone").insertAdjacentHTML("beforeend",
        `<button id="reset" type="button" data-action="click->poetry--core--file-input#clear">Start over</button>`)
      await pick(file("a.txt"))
      el("reset").focus()
      el("input").files = []

      await press(el("reset"), 0)

      expect(chips().length).toBe(0)
      expect(focused()).toBe("reset")
    })

    it("with an input that cannot take focus, focus goes to a trigger that opens the picker", async () => {
      await mount({ multiple: true })
      await pick(file("a.txt"))
      el("zone").insertAdjacentHTML("beforeend",
        `<button id="browse" type="button" data-action="click->poetry--core--file-drop#open">Browse</button>`)
      el("clear").focus()
      el("input").files = []
      el("input").disabled = true

      await press(el("clear"), 0)

      expect(focused()).toBe("browse")
    })
  })

  describe("upload: on_submit", () => {
    it("follows Rails' direct-upload events on the input, chip by chip, and cancels the alert", async () => {
      await mount({ multiple: true, upload: "on_submit" })
      const a = file("a.txt")
      const b = file("b.txt")
      await pick(a, b)

      expect(el("input").getAttribute("name")).toBe("post[files][]")
      expect(chips().map((chip) => chip.getAttribute("data-upload-state"))).toEqual(["done", "done"])

      const rails = (type, detail) => {
        const event = new CustomEvent(type, { bubbles: true, cancelable: true, detail })
        el("input").dispatchEvent(event)
        return event
      }
      rails("direct-upload:initialize", { id: 1, file: a })
      rails("direct-upload:start", { id: 1, file: a })

      expect(chips()[0].getAttribute("data-upload-state")).toBe("uploading")

      rails("direct-upload:progress", { id: 1, file: a, progress: 40 })

      expect(chips()[0].querySelector("[data-slot=attachment-progress]").getAttribute("aria-valuenow")).toBe("40")

      rails("direct-upload:end", { id: 1, file: a })
      rails("direct-upload:initialize", { id: 2, file: b })
      const error = rails("direct-upload:error", { id: 2, file: b, error: "Status: 500" })

      expect(error.defaultPrevented).toBe(true)
      expect(chips().map((chip) => chip.getAttribute("data-upload-state"))).toEqual(["done", "error"])
      expect(chips()[1].querySelector("[data-slot=attachment-description]").textContent).toBe("b.txt failed")
    })
  })
})
