# frozen_string_literal: true

# The morph state gate's transcript (rake test:morph_state), on a page of
# its own (/mgate/thread): the reader's place through a page that comes
# back. The first message in sight, and how much of it, is the same after
# a refresh that morphs the page or replaces it, after Back and after the
# browser's reload, in a list that opens at its end and in one that opens
# at its start. A reader at the end is at the end. A visit opens the
# list where it asks to be opened. Messages that came since leave the
# reader where they were, and the jump button says how many until they
# are in sight.
class PoetryMorphThread
  # The first message in sight and where it is, once that stands still.
  PLACE = <<~JS
    const done = arguments[arguments.length - 1]
    const read = () => {
      const viewport = document.querySelector("[data-slot=message-scroller-viewport]")
      const top = viewport.getBoundingClientRect().top
      const row = [...viewport.querySelectorAll("[data-message-id]")].find((each) => each.getBoundingClientRect().bottom > top)
      const end = viewport.scrollHeight - viewport.clientHeight - viewport.scrollTop < 2
      const hidden = getComputedStyle(viewport).visibility === "hidden"
      return hidden ? "hidden" : end ? "end" : `${row.dataset.messageId} ${Math.round(row.getBoundingClientRect().top - top)}`
    }
    let last = null, same = 0
    const look = () => {
      const now = read()
      same = now === last ? same + 1 : 0
      last = now
      same > 12 ? done(now) : setTimeout(look, 25)
    }
    look()
  JS

  LOADED = "const done = arguments[arguments.length - 1]; " \
           "document.addEventListener('turbo:load', () => done(true), { once: true }); "

  RETURNS = {
    "a morph" => ->(gate) { gate.refresh("morph") },
    "a refresh" => ->(gate) { gate.refresh("replace") },
    "Back" => lambda(&:back),
    "a reload" => lambda(&:reload)
  }.freeze

  def initialize(session)
    @session = session
    @failures = []
  end

  # @return [Array<String>] what went wrong, a line for each step
  def failures
    %w[end start].each do |opens|
      RETURNS.each { |name, come_back| returned(opens, name, come_back) }
      visited(opens)
    end
    replied
    @failures
  ensure
    cookie("")
  end

  def refresh(method)
    @session.evaluate_async_script("#{LOADED} document.querySelector('meta[name=turbo-refresh-method]').content = " \
                                   "'#{method}'; Turbo.session.refresh(location.href)")
  end

  def back
    away
    @session.evaluate_async_script("#{LOADED} history.back()")
  end

  def reload
    @session.refresh
    ready
  end

  private

  def returned(opens, name, come_back)
    [-> { scroll("start") }, -> { scroll(700) }, -> { scroll("end") }].each do |go|
      start(opens)
      go.call
      before = place
      come_back.call(self)
      expect("#{name}, a list that opens at its #{opens}", before)
    end
  end

  def visited(opens)
    start(opens)
    scroll(700)
    away
    @session.evaluate_async_script("#{LOADED} Turbo.visit('/mgate/thread')")
    expect("a visit, a list that opens at its #{opens}", opens == "end" ? "end" : "message-0 0")
  end

  # Two messages more, on a page that comes back: the reader stays, and is
  # told of them; one at the end is taken to them.
  def replied
    RETURNS.each do |name, come_back|
      next if name == "Back"

      start("end")
      scroll(700)
      before = place
      cookie("end.32")
      come_back.call(self)
      expect("#{name} with two messages more", before)
      told("#{name} with two messages more", "2 new messages")
      jump
      expect("a jump to them", "end")
      told("a jump to them", "")

      start("end")
      cookie("end.32")
      come_back.call(self)
      expect("#{name} with two messages more, at the end", "end")
      told("#{name} with two messages more, at the end", "")
    end
  end

  def jump = @session.find("[data-slot='message-scroller-button']").click

  # The button's words, whether they are seen, and its name.
  def told(step, words)
    found, shown, name, width, height = @session.evaluate_script(<<~JS)
      (() => {
        const button = document.querySelector("[data-slot=message-scroller-button]")
        const words = button.querySelector("[data-slot=message-scroller-new]")
        return [words.textContent, getComputedStyle(words).display !== "none", button.getAttribute("aria-label"), button.offsetWidth, button.offsetHeight]
      })()
    JS
    right = found == words && shown == !words.empty? && name.start_with?(words) &&
            name.end_with?("Scroll to latest messages") && (words.empty? ? width == height : width > height)
    return if right

    said = [found, shown, name, width, height]
    @failures << "thread path: #{step}: the button says #{said}, not #{words.inspect}"
  end

  def start(opens)
    cookie("#{opens}.30")
    @session.visit("/mgate/thread")
    ready
    place
  end

  # As a reader does: the wheel is what says it is one.
  def scroll(to)
    @session.execute_script(<<~JS, to)
      const viewport = document.querySelector("[data-slot=message-scroller-viewport]")
      viewport.dispatchEvent(new WheelEvent("wheel"))
      viewport.scrollTop = arguments[0] === "end" ? viewport.scrollHeight : arguments[0] === "start" ? 0 : arguments[0]
    JS
  end

  def away = @session.evaluate_async_script("#{LOADED} Turbo.visit('/mgate/calls/away')")

  def place = @session.evaluate_async_script(PLACE)

  def ready
    raise "thread path: the page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)
  end

  def cookie(thread) = @session.execute_script("document.cookie = 'thread=#{thread}; path=/'")

  def expect(step, wanted)
    found = place
    @failures << "thread path: #{step}: the reader is at #{found}, not #{wanted}" unless found == wanted
  end
end
