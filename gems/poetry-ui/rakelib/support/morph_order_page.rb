# frozen_string_literal: true

# The page of fields with no id (/mgate/orders) under the morph state gate:
# opens it with the fields the order cookie names, and has the server
# render another order, by a morph of the whole page, of the frame around
# the fields alone, or of the form by a stream.
class PoetryMorphOrderPage
  # The page in Chrome, as a gate's READ finds it, says what it was told.
  WATCH = <<~JS
    window.__mgateMorphs = 0; window.__mgateHeard = []
    document.addEventListener("turbo:morph", () => { window.__mgateMorphs += 1 })
    document.addEventListener("turbo:frame-render", () => { window.__mgateMorphs += 1 })
    const controls = ["radio-group", "select", "combobox", "slider", "calendar", "checkbox", "switch", "date-field", "otp", "mask", "number-field"]
    for (const type of ["input", "change", "poetry:number-field:commit", "poetry:slider:commit", "poetry:tag-group:selection-change",
                        ...controls.map((name) => `poetry:${name}:change`)]) {
      // A browser sends the change of a control a morph takes away.
      document.addEventListener(type, (event) => { if (type !== "change" || !event.isTrusted) window.__mgateHeard.push(type) })
    }
  JS

  STREAM = <<~JS
    fetch(location.href).then((response) => response.text()).then((html) => {
      const form = new DOMParser().parseFromString(html, "text/html").getElementById("gate-orders")
      Turbo.renderStreamMessage(`<turbo-stream action="replace" method="morph" target="gate-orders"><template>${form.outerHTML}</template></turbo-stream>`)
      requestAnimationFrame(() => requestAnimationFrame(() => { window.__mgateMorphs += 1 }))
    })
  JS

  RENDERS = {
    "page" => "Turbo.session.refresh(location.href)",
    "frame" => "document.querySelector('turbo-frame').reload()",
    "stream" => STREAM
  }.freeze

  # @param session [Capybara::Session]
  def initialize(session)
    @session = session
  end

  # Opens the page with these fields, for renders of one part of it.
  #
  # @param names [Array<String>]
  # @param part [String] a key of RENDERS
  def start(names, part)
    @part = part
    order(names)
    @session.visit("/mgate/orders")
    raise "orders path: the page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    @session.execute_script(WATCH)
    return unless part == "frame"

    # A frame is morphed once it has loaded what it is asked to load again.
    render("const frame = document.querySelector('turbo-frame'); frame.setAttribute('refresh', 'morph'); " \
           "frame.src = location.href")
  end

  # Has the server render these fields.
  #
  # @param names [Array<String>]
  # @return [Array<String>] the events of a change the render sent
  def serve(names)
    order(names)
    render(RENDERS.fetch(@part))
    @session.evaluate_script("window.__mgateHeard")
  end

  # Waits for what a page does on its next frames.
  def settle
    @session.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(() => arguments[0]()))")
  end

  # Takes the cookie off again.
  def leave = @session.execute_script("document.cookie = 'order=; path=/'")

  private

  def order(names)
    @session.execute_script("document.cookie = 'order=#{names.join(",")}; path=/'")
  end

  def render(script)
    @session.execute_script("window.__mgateHeard = []; window.__mgateMorphs = 0; #{script}")
    Timeout.timeout(10) { sleep 0.02 until @session.evaluate_script("window.__mgateMorphs") == 1 }
    settle
  end
end
