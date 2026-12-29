# frozen_string_literal: true

# The morph state gate's marks (rake test:morph_state), on a page of their
# own (/mgate/marks): what controllers write on their own elements and the
# server cannot render, from the button of a carousel with nothing left on
# its side to the sizes a person gave two panels. The marks cookie (a or
# b) is what the server renders.
#
# A render that changes nothing changes nothing, by a page refresh and by
# streams, before a person has done anything and after. One that does
# change something is what the page then says, in every part, and none of
# it sends an event an app would take for the person's.
class PoetryMorphMarks
  # Every element by its section, with the attributes it says something
  # with, and the words of a live region. Ids of the render's own making are
  # left out, and so is what names them; what is on or off is on or off
  # however it is written.
  READ = <<~JS
    (() => {
      const loose = ["id", "aria-controls", "aria-labelledby", "aria-describedby", "for", "data-action"]
      const flags = ["hidden", "inert", "disabled", "readonly", "checked"]
      // How tall a panel was as it last moved, and a spacer of no height: they show in nothing at rest.
      const idle = /^(--accordion-panel-height: \\d+px|height: 0px)$/
      return Object.fromEntries([...document.querySelectorAll("section[id^=mark-]")].map((section) => [
        section.id.replace("mark-", ""),
        [...section.querySelectorAll("*")].filter((element) => !element.closest("svg")).map((element) =>
          [element.dataset.slot || element.localName, ...[...element.attributes]
            .filter(({ name, value }) => !loose.includes(name) && !(name === "style" && idle.test(value.replace(/;$/, ""))))
            .map(({ name, value }) => flags.includes(name) ? name : `${name}=${value.replace(/;$/, "")}`).sort(),
            ...(element.role === "status" ? [`says ${element.textContent.trim()}`] : [])].join(" | "))
      ]))
    })()
  JS

  WATCH = <<~JS
    window.__mgateMorphs = 0; window.__mgateHeard = []
    document.addEventListener("turbo:morph", () => { window.__mgateMorphs += 1 })
    // Words that land in a live region are read out, though they are the ones that stood.
    new MutationObserver((records) => {
      for (const { target, addedNodes } of records) {
        if (target.role === "status" && addedNodes.length) window.__mgateHeard.push(`${target.dataset.slot} says ${target.textContent}`)
      }
    }).observe(document.body, { childList: true, subtree: true })
    for (const type of ["input", "change", "poetry:accordion:open", "poetry:accordion:close", "poetry:tabs:change",
                        "poetry:carousel:select", "poetry:resizable:resize", "poetry:sidebar:toggle", "poetry:command:highlight",
                        "poetry:message-scroller:mode", "poetry:message-scroller:scrollable",
                        "poetry:sensitive-input:reveal", "poetry:sensitive-input:mask"]) {
      document.addEventListener(type, (event) => window.__mgateHeard.push(`${type} ${event.target.dataset?.slot}`))
    }
  JS

  # The same page asked for again, a stream for each section.
  STREAMS = <<~JS
    const done = arguments[0]
    fetch(location.href).then((response) => response.text()).then((html) => {
      const page = new DOMParser().parseFromString(html, "text/html")
      for (const section of page.querySelectorAll("section[id^=mark-]")) {
        Turbo.renderStreamMessage(`<turbo-stream action="replace" method="morph" target="${section.id}"><template>${section.outerHTML}</template></turbo-stream>`)
      }
      setTimeout(done, 100)
    })
  JS

  # A person at each section.
  ACT = <<~JS
    const within = (name, selector, index = 0) => document.querySelectorAll(`#mark-${name} ${selector}`)[index]
    const press = (element, key) => element.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))
    const type = (input, value) => { input.value = value; input.dispatchEvent(new Event("input", { bubbles: true })) }
    within("accordion", "[data-slot=accordion-trigger]", 1).click()
    within("nameless", "[data-slot=accordion-trigger]", 1).click()
    within("tabs", "[data-slot=tabs-trigger]", 1).click()
    within("collapsible", "[data-slot=collapsible-trigger]").click()
    within("carousel", "[data-slot=carousel-next]").click()
    press(within("resizable", "[data-slot=resizable-handle]"), "ArrowRight")
    within("transcript", "[data-slot=message-scroller-viewport]").dispatchEvent(new WheelEvent("wheel", { bubbles: true }))
    within("transcript", "[data-slot=message-scroller-viewport]").scrollTop = 0
    type(within("command", "input"), "cal")
    press(within("command", "input"), "ArrowDown")
    type(within("search", "input"), "ruby")
    press(within("secret", "[data-poetry--core--sensitive-input-target=mask]"), "Enter")
    within("density", "[role=radio]", 1).click()
    within("sidebar", "[data-slot=sidebar-trigger]").click()
  JS

  # A person shows the secret and writes their own over it.
  TYPE_SECRET = <<~JS
    const [mask, input] = ["[data-poetry--core--sensitive-input-target=mask]", "input"].map((part) => document.querySelector(`#mark-secret ${part}`))
    mask.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true }))
    input.value = "my own"
    input.dispatchEvent(new Event("input", { bubbles: true }))
  JS

  # What stands open, chosen or sized, as the parts say it.
  CHOSEN = <<~JS
    (() => {
      const all = (name, selector) => [...document.querySelectorAll(`#mark-${name} ${selector}`)]
      const places = (elements, test) => elements.map((element, index) => test(element) ? index + 1 : 0).filter(Boolean).join()
      const secret = () => {
        const [field, input] = [all("secret", "[data-slot=sensitive-input]")[0], all("secret", "input")[0]]
        const focus = field.contains(document.activeElement) ? document.activeElement.dataset.slot : "elsewhere"
        return [field.dataset.state, input.type, input.value, focus].join(" ")
      }
      return {
        accordion: [places(all("accordion", "[data-slot=accordion-trigger]"), (trigger) => trigger.hasAttribute("data-panel-open")),
                    places(all("accordion", "[data-slot=accordion-content]"), (panel) => !panel.hidden)].join(" "),
        tabs: [places(all("tabs", "[role=tab]"), (tab) => tab.hasAttribute("data-active")),
               places(all("tabs", "[role=tabpanel]"), (panel) => !panel.hidden)].join(" "),
        collapsible: String(!all("collapsible", "[data-slot=collapsible-content]")[0].hidden),
        resizable: all("resizable", "[data-slot=resizable-handle]")[0].getAttribute("aria-valuenow"),
        secret: secret(),
        sidebar: all("sidebar", "[data-slot=sidebar]")[0].dataset.state
      }
    })()
  JS

  def initialize(session)
    @session = session
    @failures = []
  end

  # @return [Array<String>] what went wrong, a line for each step
  def failures
    start
    stands("as it arrived")
    @session.execute_script(ACT)
    sleep 1 # the slide's scroll, and the panels on their way
    count = @session.evaluate_script("document.querySelector('#mark-command [role=status]').textContent")
    @failures << "marks path: the command counts #{count.inspect}, not 2 results" if count != "2 results"
    stands("as a person left it")
    serve("b", :refresh)
    # The person's own accordion item is what the server would close; the
    # other choices are the server's new word.
    says("the server renders others", "accordion" => "2 2", "tabs" => "3 3", "collapsible" => "false",
                                      "resizable" => "30", "sidebar" => "collapsed",
                                      "secret" => "masked password rotated sensitive-input-mask")
    @session.execute_script(TYPE_SECRET)
    serve("a", :refresh)
    says("the server renders another secret under text of the person's own",
         "secret" => "revealed text my own input-group-control")
    start
    serve("b", :refresh)
    says("no one had touched them, the server renders others",
         "accordion" => "3 3", "tabs" => "3 3", "collapsible" => "false", "resizable" => "30", "sidebar" => "collapsed",
         "secret" => "masked password rotated elsewhere")
    @failures
  ensure
    @session.execute_script("document.cookie = 'marks=a; path=/'")
  end

  private

  def start
    cookie("a")
    @session.visit("/mgate/marks")
    raise "marks path: the page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    sleep 0.3 # what a controller answers a frame after it connects
    @session.execute_script(WATCH)
  end

  def stands(step)
    before = @session.evaluate_script(READ)
    %i[refresh streams refresh].each do |by|
      serve("a", by)
      after = @session.evaluate_script(READ)
      before.each do |name, elements|
        gone = elements - after[name]
        new = after[name] - elements
        next if gone.empty? && new.empty?

        @failures << "marks path: #{step}, #{by}: #{name} said #{gone.inspect}, and says #{new.inspect}"
      end
    end
  end

  def says(step, wanted)
    found = @session.evaluate_script(CHOSEN)
    wrong = wanted.reject { |name, state| found[name] == state }
    return if wrong.empty?

    said = wrong.map { |name, state| "#{name} is #{found[name].inspect}, not #{state.inspect}" }
    @failures << "marks path: #{step}: #{said.join("; ")}"
  end

  def serve(marks, by)
    cookie(marks)
    @session.execute_script("window.__mgateHeard = []; window.__mgateMorphs = 0")
    if by == :refresh
      @session.execute_script("Turbo.session.refresh(location.href)")
      Timeout.timeout(10) { sleep 0.05 until @session.evaluate_script("window.__mgateMorphs") == 1 }
      sleep 0.1
    else
      @session.evaluate_async_script(STREAMS)
    end
    told = @session.evaluate_script("window.__mgateHeard")
    @failures << "marks path: a render of #{marks}, #{by}, sent #{told.inspect}" if told.any?
  end

  def cookie(marks) = @session.execute_script("document.cookie = 'marks=#{marks}; path=/'")
end
