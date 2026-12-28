# frozen_string_literal: true

# The morph state gate's fields with no id (rake test:morph_state), on a
# page of their own (/mgate/orders): two or three of each kind a person
# types in, in the order the order cookie names. A morph has nothing to
# pair them by but their place.
#
# What is typed in one is in that one alone after every render, by its
# name, with the focus and the caret; it goes when its field goes, and
# never shows up in another. No render tells an app of a change. The page
# is morphed whole, then the frame around the fields alone.
class PoetryMorphOrders
  # What each field shows and posts, by its name, once where the two are
  # the same text; and the name of the one that has focus.
  READ = <<~JS
    (() => {
      const said = {}
      const root = (element) => element.closest("[data-gate-field]")
      for (const input of document.querySelectorAll("#gate-orders [name]")) {
        const segments = root(input).querySelector("[role=group]:has([data-slot=date-field-segment])")
        const cells = [...root(input).querySelectorAll("[data-slot=input-otp-slot]")]
        const visible = root(input).querySelector("[aria-roledescription='Number field']")
        const shown = segments ? segments.textContent.replace(/[\\u2066\\u2069]/g, "").replace(/\\u202f/g, " ").replace(/–/g, "-")
          : cells.length > 0 ? cells.map((cell) => cell.textContent.trim()).join("") : (visible ?? input).value
        said[input.name] = shown === input.value ? shown : `${shown} = ${input.value}`
      }
      said.focus = root(document.activeElement)?.dataset.gateField ?? ""
      return said
    })()
  JS

  WATCH = <<~JS
    window.__mgateMorphs = 0; window.__mgateHeard = []
    document.addEventListener("turbo:morph", () => { window.__mgateMorphs += 1 })
    document.addEventListener("turbo:frame-render", () => { window.__mgateMorphs += 1 })
    for (const type of ["input", "change", "poetry:date-field:change", "poetry:otp:change", "poetry:mask:change",
                        "poetry:number-field:change", "poetry:number-field:commit"]) {
      // A browser sends the change of a control a morph takes away.
      document.addEventListener(type, (event) => { if (type !== "change" || !event.isTrusted) window.__mgateHeard.push(type) })
    }
  JS

  # What a person types, what it looks like, what one more digit makes of
  # it, and what is in a field no one has typed in.
  KINDS = {
    "text" => ["1", "1", "12", ""], "area" => ["1", "1", "12", ""], "code" => ["1", "1", "12", ""],
    "number" => ["1", "1", "12", ""], "search" => ["1", "1", "12", ""], "mask" => ["1", "1_-__", "12-__", ""],
    "date" => ["1", "1/dd/yyyy = ", "12/dd/yyyy = ", "mm/dd/yyyy = "],
    "time" => ["1", "1:-- AM = ", "12:-- AM = ", "--:-- AM = "]
  }.freeze

  # From one page to the next, by the numbers of the fields: the same,
  # one before, another order, one between, and the typed one gone.
  PAGES = [
    [%w[1 2], %w[1 2]], [%w[1 2], %w[0 1 2]], [%w[1 2], %w[2 1]], [%w[1 2 3], %w[3 1 2]], [%w[1 2], %w[2]]
  ].freeze

  def initialize(session)
    @session = session
    @failures = []
  end

  # @return [Array<String>] what went wrong, a line for each step
  def failures
    %w[page frame].each do |part|
      @part = part
      KINDS.each_key do |kind|
        PAGES.each { |from, to| typed_on(kind, from, to) }
        left(kind)
      end
    end
    @failures
  ensure
    @session.execute_script("document.cookie = 'order=; path=/'")
  end

  private

  # A person in the middle of the first field goes on in it.
  def typed_on(kind, from, to)
    typed, shown, longer, empty = KINDS.fetch(kind)
    names = to.map { |number| kind + number }
    own = "#{kind}1"
    step = "#{kind}, #{from.join} to #{to.join}"

    start(from.map { |number| kind + number })
    focus(own)
    keyboard.type(typed)
    serve(step, names)
    stays = names.include?(own)
    rest = names.to_h { |name| [name, empty] }
    expect(step, rest.merge(stays ? { own => shown, "focus" => own } : { "focus" => "" }))
    return unless stays

    keyboard.type("2")
    expect("#{step}, typed on", rest.merge(own => longer))
  end

  # One who has left both fields finds each text in its own.
  def left(kind)
    typed, _shown, _longer, empty = KINDS.fetch(kind)
    start(["#{kind}1", "#{kind}2"])
    { "#{kind}1" => typed, "#{kind}2" => "3" }.each do |name, text|
      focus(name)
      keyboard.type(text)
    end
    @session.execute_script("document.activeElement.blur()")
    mine = @session.evaluate_script(READ)
    serve("#{kind}, both left", ["#{kind}2", "#{kind}0", "#{kind}1"])
    expect("#{kind}, both left", mine.merge("#{kind}0" => empty))
  end

  def start(names)
    order(names)
    @session.visit("/mgate/orders")
    raise "orders path: the page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    @session.execute_script(WATCH)
    return if @part == "page"

    # A frame is morphed once it has loaded what it is asked to load again.
    render("const frame = document.querySelector('turbo-frame'); frame.setAttribute('refresh', 'morph'); " \
           "frame.src = location.href")
  end

  def render(script)
    @session.execute_script("window.__mgateHeard = []; window.__mgateMorphs = 0; #{script}")
    Timeout.timeout(10) { sleep 0.02 until @session.evaluate_script("window.__mgateMorphs") == 1 }
    settle
  end

  def serve(step, names)
    order(names)
    render(@part == "page" ? "Turbo.session.refresh(location.href)" : "document.querySelector('turbo-frame').reload()")
    told = @session.evaluate_script("window.__mgateHeard")
    @failures << "orders path: the #{@part}, #{step}: the render sent #{told.inspect}" if told.any?
  end

  # Focus where a person types: a segment, the visible number, the input.
  def focus(name)
    @session.execute_script(<<~JS, name)
      const root = document.querySelector(`[data-gate-field="${arguments[0]}"]`)
      root.querySelector("[data-slot=date-field-segment], input[type=text], input:not([type=number]), textarea").focus()
    JS
  end

  def keyboard = @session.driver.browser.keyboard

  def order(names)
    @session.execute_script("document.cookie = 'order=#{names.join(",")}; path=/'")
  end

  def settle
    @session.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(() => arguments[0]()))")
  end

  def expect(step, wanted)
    found = @session.evaluate_script(READ)
    wrong = wanted.reject { |name, state| found[name] == state }
    return if wrong.empty?

    said = wrong.map { |name, state| "#{name} is #{found[name].inspect}, not #{state.inspect}" }
    @failures << "orders path: the #{@part}, #{step}: #{said.join("; ")}"
  end
end
