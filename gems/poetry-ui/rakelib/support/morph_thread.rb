# frozen_string_literal: true

# The morph state gate's transcript (rake test:morph_state), on a page of
# its own (/mgate/thread): the reader's place through a page that comes
# back. The first message in sight, and how much of it, is the same after
# a refresh that morphs the page or replaces it, after Back and after the
# browser's reload, in a list that opens at its end and in one that opens
# at its start. A reader at the end is at the end. A visit opens the
# list where it asks to be opened, and so does a page that ends with
# another message, put in place of this one.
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

  # A message the page was replaced for is what it opens at.
  def replied
    start("end")
    scroll(700)
    cookie("end.31")
    refresh("replace")
    expect("a refresh with a message more", "end")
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
