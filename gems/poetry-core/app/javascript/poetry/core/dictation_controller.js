import { Controller } from "@hotwired/stimulus"
import { announce } from "@poetry/controllers/helpers/announce"

const EVENT_PREFIX = "poetry:dictation"

// What the recognizer reports, by the message that answers it. An error
// with no entry here is said as "failed"; "aborted" is this controller's
// own doing and is not an error to anyone.
const MESSAGE_FOR = {
  "not-allowed": "refused",
  "service-not-allowed": "refused",
  "audio-capture": "unavailable",
  "no-speech": "unheard"
}

/**
 * Dictation for a text field: a button that writes what is said into the
 * field, through the browser's own speech recognition (the Web Speech
 * API). Poetry sends nothing anywhere itself; the browser decides where
 * the sound is turned into words, and some send it to a service of their
 * maker's. A browser with no recognition has no dictation: the button is
 * rendered hidden and is shown only where there is something behind it.
 *
 * A press starts listening and a second press stops. The words go where
 * the caret was when listening began, over the selection if there was
 * one, and each thing heard is written as it arrives: a phrase still
 * being heard is rewritten until the recognizer settles on it. Every
 * write is a real input event, so whatever watches the field (a composer
 * reading its emptiness, an autosizing field) sees dictation as typing.
 *
 * Typing while listening ends it at once and keeps the field as the
 * person has it, since the next phrase heard would otherwise write over
 * what they typed. A message that goes ends it too.
 *
 * The button is a toggle (aria-pressed), pressed from the moment the
 * recognizer says it is listening, which is after the browser's question
 * about the microphone. Listening and stopping are said in the shared
 * live region, since a pointer press leaves focus in the field. A
 * failure is written to the status target, an alert, where everyone can
 * read why nothing is being written.
 */
export default class DictationController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:dictation:start", "poetry:dictation:end", "poetry:dictation:error"]

  static targets = ["button", "input", "status"]

  static values = {
    // The language to listen for, as a BCP 47 tag ("en-US"). Empty, the
    // page's own language, then the browser's.
    lang: String,
    // What is said and shown: listening, stopped, refused (the
    // microphone was not allowed), unavailable (there is no microphone),
    // unheard (nothing was said) and failed (anything else).
    messages: { type: Object, default: {} }
  }

  #recognition = null
  #listening = false
  #said = "" // the reason shown
  #writing = false
  #before = ""
  #after = ""

  /** Shows the button where the browser can recognize speech. */
  connect() {
    this.#reflect()
  }

  /** Stops listening when the field leaves the page. */
  disconnect() {
    this.#drop()
  }

  /**
   * The button's click action: starts listening, or stops and keeps what
   * was heard.
   */
  toggle() {
    if (this.#recognition) this.#recognition.stop()
    else this.#start()
  }

  /**
   * The field's input action: typing while listening ends it and keeps
   * the field as typed. The controller's own writes pass.
   */
  typed() {
    if (!this.#writing) this.#drop()
  }

  /**
   * The action for a message that went (the composer's sent event):
   * stops listening, so nothing heard later lands in the next message.
   */
  sent() {
    this.#drop()
  }

  /**
   * The root's turbo:morph-element action: a morph puts the server's
   * attributes back on the button, which is rendered hidden and
   * unpressed, and empties the status, so they are written again from
   * what is true now.
   *
   * @param {Event} event
   */
  restore(event) {
    if (event.target === this.element || event.target === this.buttonTarget) this.#reflect()
    if (this.hasStatusTarget && event.target === this.statusTarget) this.#say(this.#said)
  }

  /**
   * The browser's recognizer, under either name it goes by.
   *
   * @returns {Function | null} the recognizer's constructor, or null where there is none
   */
  #engine() {
    return window.SpeechRecognition ?? window.webkitSpeechRecognition ?? null
  }

  /**
   * Starts a recognizer that keeps listening and reports phrases as they
   * form, and remembers where its words go.
   */
  #start() {
    const Engine = this.#engine()
    const field = this.inputTarget

    if (!Engine || field.disabled || field.readOnly) return

    const recognition = new Engine()
    const start = field.selectionStart ?? field.value.length
    const end = field.selectionEnd ?? start

    recognition.lang = this.langValue || document.documentElement.lang || navigator.language || ""
    recognition.continuous = true
    recognition.interimResults = true
    recognition.onstart = () => this.#started(recognition)
    recognition.onresult = (event) => this.#heard(recognition, event)
    recognition.onerror = (event) => this.#failed(recognition, event)
    recognition.onend = () => this.#ended(recognition)

    this.#before = field.value.slice(0, start)
    this.#after = field.value.slice(end)
    this.#recognition = recognition
    this.#say("")

    try {
      recognition.start()
    } catch {
      this.#recognition = null
    }
  }

  /**
   * The recognizer is listening: the button is pressed, and it is said.
   *
   * @param {Object} recognition - the recognizer reporting
   */
  #started(recognition) {
    if (recognition !== this.#recognition) return

    this.#listening = true
    this.#reflect()
    this.#announce("listening")
    this.dispatch("start", { prefix: EVENT_PREFIX })
  }

  /**
   * Writes everything heard so far between what stood before the caret
   * and what stood after it, with a space on either side where the text
   * needs one, and puts the caret after the words.
   *
   * @param {Object} recognition - the recognizer reporting
   * @param {Object} event - its result event: every phrase so far, settled or not
   */
  #heard(recognition, event) {
    if (recognition !== this.#recognition) return

    let heard = ""

    for (let index = 0; index < event.results.length; index += 1) heard += event.results[index][0].transcript

    const said = heard.replace(/\s+/g, " ").trim()
    const lead = said && this.#before && !/\s$/.test(this.#before) ? " " : ""
    const trail = said && this.#after && !/^[\s.,;:!?)\]]/.test(this.#after) ? " " : ""
    const head = this.#before + lead + said
    const field = this.inputTarget

    if (field.value === head + trail + this.#after) return

    field.value = head + trail + this.#after
    field.setSelectionRange?.(head.length, head.length)
    this.#writing = true
    field.dispatchEvent(new Event("input", { bubbles: true }))
    this.#writing = false
  }

  /**
   * The recognizer failed: the reason is shown and reported. A stop this
   * controller asked for is not a failure.
   *
   * @param {Object} recognition - the recognizer reporting
   * @param {Object} event - its error event; event.error names the reason
   */
  #failed(recognition, event) {
    if (recognition !== this.#recognition || event.error === "aborted") return

    this.#say(this.messagesValue[MESSAGE_FOR[event.error] ?? "failed"] ?? "")
    this.dispatch("error", { prefix: EVENT_PREFIX, detail: { error: event.error } })
  }

  /**
   * The recognizer has stopped, by a press, by itself or by a failure:
   * the button is released. Stopping is said only when listening had
   * begun and nothing is shown that already says why it ended.
   *
   * @param {Object} recognition - the recognizer reporting
   */
  #ended(recognition) {
    if (recognition !== this.#recognition) return

    const listened = this.#listening
    const silent = this.hasStatusTarget && this.statusTarget.textContent !== ""

    this.#recognition = null
    this.#listening = false
    this.#reflect()
    if (listened && !silent) this.#announce("stopped")
    this.dispatch("end", { prefix: EVENT_PREFIX, detail: { text: this.inputTarget.value } })
  }

  /**
   * Ends listening at once and discards what the recognizer has not
   * reported yet. Its late events find no recognizer of theirs and are
   * ignored.
   */
  #drop() {
    const recognition = this.#recognition

    if (!recognition) return

    this.#recognition = null
    this.#listening = false
    recognition.abort()
    if (this.element.isConnected) this.#reflect()
  }

  /**
   * The button's two facts, written from what is true now: shown where
   * there is a recognizer, pressed while it listens.
   */
  #reflect() {
    if (!this.hasButtonTarget) return

    this.buttonTarget.hidden = !this.#engine()
    this.buttonTarget.setAttribute("aria-pressed", String(this.#listening))
  }

  /**
   * Says one of the messages in the shared live region, when the page
   * gave it words.
   *
   * @param {string} key - the message's name
   */
  #announce(key) {
    const message = this.messagesValue[key]

    if (message) announce(message)
  }

  /**
   * Shows a reason in the status target, or clears it and hides it.
   *
   * @param {string} message - the reason; empty clears
   */
  #say(message) {
    this.#said = message
    if (!this.hasStatusTarget) return

    this.statusTarget.textContent = message
    this.statusTarget.hidden = message === ""
  }
}
