# frozen_string_literal: true

# The morph state gate's path through the date and time fields (rake
# test:morph_state), on a page of their own (/mgate/dates). The browser
# draws their segments into a group the server renders empty, so a render
# has nothing to say of them. The fields cookie is what the server says.
#
# What the segments show, their aria and the input that posts are one
# value: the person's while it differs from what the server rendered
# last, half of one included, and the server's otherwise. A person in a
# segment stays there with the digits typed so far. A reset gives the
# server's last. None of it sends an event an app would take for the
# person's.
class PoetryMorphDates
  # What each field shows and posts, as "shown = posted", followed by
  # whatever is wrong with it; and the segment that has focus.
  READ = <<~JS
    (() => {
      const said = {}
      for (const input of document.querySelectorAll("#gate-fields input")) {
        const root = input.closest("[data-controller~='poetry--core--date-field']")
        const group = root.querySelector("[role=group]")
        const segments = [...group.querySelectorAll("[data-slot=date-field-segment]")]
        const shown = group.textContent.replace(/[\\u2066\\u2069]/g, "").replace(/\\u202f/g, " ").replace(/–/g, "-")
        const wrong = []
        const each = (words, test) => { if (!segments.every(test)) wrong.push(words) }
        if (!root.hasAttribute("data-enhanced") || group.getClientRects().length === 0) wrong.push("not drawn")
        if (input.getAttribute("aria-hidden") !== "true" || input.tabIndex !== -1) wrong.push("input in the way")
        if (segments.length === 0) wrong.push("no segments")
        each("aria differs", (segment) => {
          const now = segment.getAttribute("aria-valuenow")
          if (segment.hasAttribute("data-placeholder")) return now === null
          return segment.dataset.type === "dayPeriod" ? segment.textContent === ["AM", "PM"][now] : Number(segment.textContent) === Number(now)
        })
        each("disabled differs", (segment) => (segment.getAttribute("aria-disabled") === "true") === input.disabled &&
          segment.hasAttribute("tabindex") === !input.disabled && segment.isContentEditable === !input.disabled)
        each("invalid differs", (segment) => segment.getAttribute("aria-invalid") === input.getAttribute("aria-invalid"))
        const name = document.querySelector(`label[for="${input.id}"]`)?.textContent.trim() ?? input.getAttribute("aria-label")
        each("name differs", (segment) => segment.getAttribute("aria-label").endsWith(", " + name))
        if (group.getAttribute("aria-label") !== name) wrong.push("group name differs")
        said[input.name] = [`${shown} = ${input.value}`, ...wrong].join("; ")
      }
      const active = document.activeElement
      const field = active.closest("[data-controller~='poetry--core--date-field']")
      said.focus = field ? `${field.querySelector("input").name} ${active.dataset.type}` : ""
      return said
    })()
  JS

  # Counts the morphs, and keeps the name of every event of a field.
  WATCH = <<~JS
    window.__mgateMorphs = 0; window.__mgateHeard = []
    document.addEventListener("turbo:morph", () => { window.__mgateMorphs += 1 })
    for (const type of ["input", "change", "poetry:date-field:change"]) {
      document.addEventListener(type, () => window.__mgateHeard.push(type))
    }
  JS

  RENDERED = {
    "due" => "6/10/2026 = 2026-06-10", "empty" => "mm/dd/yyyy = ", "at" => "9:30 AM = 09:30",
    "starts" => "6/10/2026, 9:30 AM = 2026-06-10T09:30", "plain" => "6/10/2026 = 2026-06-10"
  }.freeze

  # The server's word on every field at once, and what that looks like.
  MOVED = {
    "due" => { value: "2026-12-25" }, "empty" => { value: "2026-01-02" }, "at" => { value: "14:05" },
    "starts" => { value: "2026-12-25T00:15" }, "plain" => { value: "2026-12-25" }
  }.freeze
  MOVED_SAYS = {
    "due" => "12/25/2026 = 2026-12-25", "empty" => "1/2/2026 = 2026-01-02", "at" => "2:05 PM = 14:05",
    "starts" => "12/25/2026, 12:15 AM = 2026-12-25T00:15", "plain" => "12/25/2026 = 2026-12-25"
  }.freeze

  # Two fields half filled: a month alone, and a time without its minute.
  HALF = { "empty" => "4/dd/yyyy = ", "at" => "9:-- AM = " }.freeze

  def initialize(session)
    @session = session
    @failures = []
  end

  # @return [Array<String>] what went wrong, a line for each step
  def failures
    untouched
    kept
    changed_back
    half_typed
    in_a_segment
    another_format
    held_day
    passing
    neighbours
    @failures
  ensure
    @session.execute_script("document.cookie = 'fields=; path=/'")
  end

  private

  def untouched
    start
    serve("nothing new", {}, RENDERED)
    serve("other values", MOVED, MOVED_SAYS)
    serve("no values", MOVED.transform_values { { value: nil } },
          "due" => "mm/dd/yyyy = ", "empty" => "mm/dd/yyyy = ", "at" => "--:-- AM = ",
          "starts" => "mm/dd/yyyy, --:-- AM = ", "plain" => "mm/dd/yyyy = ")
    serve("bounds", { "due" => { min: "2026-06-01", max: "2026-06-09" } }, RENDERED)
    over = @session.evaluate_script("document.getElementById('gate-due').validity.rangeOverflow")
    @failures << "dates path: a new max is not held against the value shown" unless over
    serve("disabled", RENDERED.to_h { |name, _| [name, { disabled: true }] }, RENDERED)
    serve("invalid", RENDERED.to_h { |name, _| [name, { invalid: true }] }, RENDERED)
    serve("neither any more", {}, RENDERED)
    serve("another label", { "label" => "Payment due" }, RENDERED)
  end

  # A whole value, one cleared, and a time with its half turned.
  def kept
    mine = { "due" => "7/4/2027 = 2027-07-04", "at" => "9:30 PM = 21:30", "starts" => "mm/dd/yyyy, --:-- AM = ",
             "plain" => "8/10/2026 = 2026-08-10" }
    start
    type_in("due", "month", "7", "4", "2027")
    type_in("at", "dayPeriod", "p")
    type_in("plain", "month", "8")
    %w[month day year hour minute dayPeriod].each { |segment| erase("starts", segment) }
    expect("as the person left it", mine)
    serve("the person's, the server says the same", {}, mine)
    serve("the person's, the server says the same once more", {}, mine)
    serve("the person's, the server says another", MOVED, mine.merge(MOVED_SAYS.slice("empty")))
    reset
    expect("the person's, then a reset", MOVED_SAYS)
    type_in("due", "month", "7", "4", "2027")
    serve("the server came to agree", { "due" => { value: "2027-07-04" } }, mine.slice("due"))
    serve("the server came to agree, then says another", MOVED, MOVED_SAYS)
  end

  def changed_back
    start
    type_in("due", "month", "7", "4", "2027")
    type_in("due", "month", "6", "10", "2026")
    expect("changed and changed back", RENDERED)
    serve("changed and changed back, then the server's", MOVED, MOVED_SAYS)
  end

  def half_typed
    start
    type_in("empty", "month", "4")
    erase("at", "minute")
    expect("half typed", HALF)
    serve("half typed, the server says the same", {}, HALF)
    serve("half typed, the server says another", MOVED, HALF)
    serve("half typed, disabled and back", HALF.to_h { |name, _| [name, { disabled: true }] }, HALF)
    serve("half typed, enabled", {}, HALF)
    type_in("empty", "day", "5", "2026")
    expect("the other half", "empty" => "4/5/2026 = 2026-04-05")
    erase("empty", "day")
    reset
    expect("half typed, then a reset", RENDERED)
  end

  # Focus stays in the segment, with the digit typed so far: the next one
  # joins it.
  def in_a_segment
    start
    type_in("empty", "month", "1")
    serve("a digit typed", {}, "empty" => "1/dd/yyyy = ", "focus" => "empty month")
    serve("a digit typed, the server says another", MOVED, "empty" => "1/dd/yyyy = ", "focus" => "empty month")
    keys("2")
    expect("the second digit", "empty" => "12/dd/yyyy = ", "focus" => "empty day")
    # No value yet, but already the person's.
    keys("0")
    serve("a zero typed", {}, "empty" => "12/0/yyyy = ", "focus" => "empty day")
    keys("7")
    expect("the digit after the zero", "empty" => "12/7/yyyy = ", "focus" => "empty year")
    # A digit that is also the server's: more may follow it.
    start
    serve("another month", { "due" => { value: "2026-01-10" } }, "due" => "1/10/2026 = 2026-01-10")
    type_in("due", "month", "1")
    serve("the server's own digit typed", MOVED, "due" => "1/10/2026 = 2026-01-10", "focus" => "due month")
    keys("1")
    expect("the digit after it", "due" => "11/10/2026 = 2026-11-10", "focus" => "due day")
    # In a segment and nothing typed: the value is the server's.
    start
    focus("due", "day")
    serve("only looking", MOVED, MOVED_SAYS.merge("focus" => "due day"))
    keys(:Up)
    expect("a step from the server's", "due" => "12/26/2026 = 2026-12-26", "focus" => "due day")
  end

  def another_format
    german = { "due" => { locale: "de-DE" }, "empty" => { locale: "de-DE" }, "at" => { hour_cycle: "h23" },
               "starts" => { locale: "en-GB", seconds: true, value: "2026-06-10T21:30:15" } }
    start
    serve("another format", german,
          "due" => "10.6.2026 = 2026-06-10", "empty" => "dd.mm.yyyy = ", "at" => "09:30 = 09:30",
          "starts" => "10/06/2026, 21:30:15 = 2026-06-10T21:30:15")
    serve("the first format", {}, RENDERED)

    start
    type_in("at", "dayPeriod", "p")
    type_in("starts", "hour", "8")
    erase("due", "year")
    type_in("empty", "day", "1")
    serve("another format, the person's", german,
          "due" => "10.6.yyyy = ", "empty" => "1.mm.yyyy = ", "at" => "21:30 = 21:30",
          "starts" => "10/06/2026, 8:30:00 = 2026-06-10T08:30", "focus" => "empty day")
    keys("2")
    expect("another format, the second digit", "empty" => "12.mm.yyyy = ", "focus" => "empty month")
    serve("the first format, the person's", {},
          "due" => "6/10/yyyy = ", "empty" => "mm/12/yyyy = ", "at" => "9:30 PM = 21:30",
          "starts" => "6/10/2026, 8:30 AM = 2026-06-10T08:30", "focus" => "empty month")
  end

  # A day the month does not have is held back from what posts, which
  # stays the 3rd typed on the way to it, until the person leaves the
  # field; then it is made one the month has.
  def held_day
    start
    type_in("due", "day", "31")
    held = { "due" => "6/31/2026 = 2026-06-03" }
    expect("June 31st", held)
    serve("June 31st, the server says the same", {}, held.merge("focus" => "due year"))
    serve("June 31st, the server says another", MOVED, held.merge("focus" => "due year"))
    leave
    expect("June 31st, left", "due" => "6/30/2026 = 2026-06-30")
  end

  # Seconds a field does not show, and ones it shows as 00: a person who
  # goes through it and out changes nothing, and tells no one. One changed
  # and changed back is the server's text again.
  def passing
    served = { "at" => { value: "09:30:15" }, "starts" => { value: "2026-06-10T09:30", seconds: true } }
    texts = { "at" => "9:30 AM = 09:30:15", "starts" => "6/10/2026, 9:30:00 AM = 2026-06-10T09:30" }
    start
    serve("seconds", served, texts)
    texts.each_key do |name|
      focus(name, "hour")
      keys(:Right, :Left)
      leave
    end
    expect("passed through", texts)
    told("passed through", 0)
    focus("at", "minute")
    keys(:Up)
    expect("a minute on", "at" => "9:31 AM = 09:31:15")
    keys(:Down)
    leave
    expect("a minute on and back", texts)
    told("a minute on and back", 2)
    serve("other seconds", { "at" => { value: "14:05:20" } }, "at" => "2:05 PM = 14:05:20")
  end

  # How many changes the page has sent since the last render.
  def told(step, count)
    heard = @session.evaluate_script("window.__mgateHeard").count("poetry:date-field:change")
    @failures << "dates path: #{step}: sent #{heard} changes, not #{count}" unless heard == count
  end

  # Fields put before a field, taken away, and set in another order while
  # a person is in one.
  def neighbours
    start
    type_in("empty", "month", "1")
    mine = { "empty" => "1/dd/yyyy = ", "focus" => "empty month" }
    drawn = RENDERED.merge(mine)
    serve("a field added", { "extra" => { value: "2026-03-09" } }, drawn.merge("extra" => "3/9/2026 = 2026-03-09"))
    serve("a field added, a second render", { "extra" => { value: "2026-03-10" } },
          drawn.merge("extra" => "3/10/2026 = 2026-03-10"))
    serve("a field taken away", { "due" => nil }, drawn.except("due").merge("extra" => nil, "due" => nil))
    serve("a field back", {}, drawn)
    serve("another order", { "order" => %w[starts at empty due plain] }, drawn)
    keys("2")
    expect("another order, the second digit", "empty" => "12/dd/yyyy = ")

    # No one is in a field now, so the morph may carry a field's input to
    # another place alone: what was typed goes with it.
    start
    type_in("empty", "month", "4")
    type_in("at", "dayPeriod", "p")
    erase("due", "year")
    erase("starts", "minute")
    leave
    mine = { "due" => "6/10/yyyy = ", "empty" => "4/dd/yyyy = ", "at" => "9:30 PM = 21:30",
             "starts" => "6/10/2026, 9:-- AM = " }
    expect("typed in every field", mine)
    serve("a field before them all", { "extra" => { value: "2026-03-09" } },
          mine.merge("extra" => "3/9/2026 = 2026-03-09"))
    serve("that field gone, another order", { "order" => %w[starts at empty due plain] }, mine)
    serve("the first order, other values", MOVED, mine)
    serve("the first of them gone", { "due" => nil }, mine.except("due"))
    serve("the first of them back", {}, mine.merge(RENDERED.slice("due")))
    reset
    expect("typed in every field, then a reset", RENDERED)
  end

  def start
    say({})
    @session.visit("/mgate/dates")
    raise "dates path: the page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    @session.execute_script(WATCH)
    expect("arrived", RENDERED)
  end

  # A render that says `fields`, then what the page must say, and that it
  # sent nothing.
  def serve(step, fields, wanted)
    say(fields)
    @session.execute_script("window.__mgateHeard = []; window.__mgateMorphs = 0; Turbo.session.refresh(location.href)")
    Timeout.timeout(10) { sleep 0.02 until @session.evaluate_script("window.__mgateMorphs") == 1 }
    settle
    expect(step, wanted)
    told = @session.evaluate_script("window.__mgateHeard")
    @failures << "dates path: #{step}: the render sent #{told.inspect}" unless told.empty?
  end

  def type_in(field, segment, *texts)
    focus(field, segment)
    texts.each { |text| keys(*text.chars) }
  end

  def erase(field, segment)
    focus(field, segment)
    keys(:Backspace) until @session.evaluate_script("document.activeElement.hasAttribute('data-placeholder')")
  end

  # Focus through the segment, or nothing to type in at all.
  def focus(field, segment)
    @session.execute_script(<<~JS, field, segment)
      const root = document.querySelector(`#gate-fields [name=${arguments[0]}]`).closest("[data-controller~='poetry--core--date-field']")
      root.querySelector(`[data-type=${arguments[1]}]`)?.focus()
    JS
  end

  def leave = @session.execute_script("document.activeElement.blur()")
  def keys(*names) = names.each { |name| @session.driver.browser.keyboard.type(name) }

  def reset
    @session.execute_script("document.getElementById('gate-fields').reset()")
    settle
  end

  def say(fields)
    @session.execute_script("document.cookie = 'fields=' + encodeURIComponent(arguments[0]) + '; path=/'",
                            fields.to_json)
  end

  # Two frames: a reset is answered one frame after it.
  def settle
    @session.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(() => arguments[0]()))")
  end

  def expect(step, wanted)
    found = @session.evaluate_script(READ)
    wrong = wanted.reject { |name, state| found[name] == state }
    return if wrong.empty?

    said = wrong.map { |name, state| "#{name} is #{found[name].inspect}, not #{state.inspect}" }
    @failures << "dates path: #{step}: #{said.join("; ")}"
  end
end
