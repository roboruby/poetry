# frozen_string_literal: true

require "timeout"

# The morph state gate's panels (rake test:morph_state), on two pages of
# their own: everything that opens (/mgate/panels) and a sidebar in its
# mobile sheet (/mgate/shell). The round cookie is in all their text, and
# an even round has news above them. With the ids cookie saying changing,
# no caller gives an id, and each render makes new ones.
#
# Each is opened as a person would, and the server renders again, as a
# morph of the page, of a frame and of a stream. What was open is open,
# once, where it stood and with the new round in it; its trigger and its
# aria say so; focus, the page's lock and its scrim are as they were; no
# event was sent. Then Escape closes it, and leaves the page as it was
# before.
class PoetryMorphPanels
  # What each is opened by, and how: a press, a key, the right button.
  OPENED = {
    "popover" => "[data-slot=popover-trigger]", "modal" => "[data-slot=popover]:nth-of-type(2) button",
    "menu" => "[data-slot=dropdown-menu-trigger]", "submenu" => "[data-slot=dropdown-menu-trigger]",
    "context" => "[data-slot=context-menu-trigger]", "bar" => "[data-slot=menubar-trigger]",
    "select" => "[data-slot=select-trigger]", "combobox" => "[data-slot=combobox-trigger]",
    "date" => "[data-slot=date-picker] button", "autocomplete" => "[name=city]",
    "card" => "[data-slot=hover-card-trigger]", "tooltip" => "[data-slot=tooltip-trigger]",
    "dialog" => "Dialog", "alert" => "Alert", "command" => "Command", "contained" => "Contained",
    "sheet" => "Sheet", "drawer" => "Drawer",
    "apart" => "[data-slot=navigation-menu][data-viewport=false] button",
    "shared" => "[data-slot=navigation-menu][data-viewport=true] button"
  }.freeze

  READ = <<~JS
    (() => {
      const parts = [...document.querySelectorAll("dialog, [data-slot$=-content][data-open]")]
        .filter((part) => part.matches("dialog") ? part.open : true)
      const said = (element) => element === document.body ? "nothing" : element.name || element.getAttribute("aria-label") ||
        `${element.dataset.slot || element.localName} ${element.textContent.replace(/round \\d+/g, "").replace(/\\s+/g, " ").trim().slice(0, 20)}`
      const ids = [...document.querySelectorAll("[id]")].map((element) => element.id)
      const comments = document.createTreeWalker(document.body, NodeFilter.SHOW_COMMENT)
      let marks = 0
      while (comments.nextNode()) if (comments.currentNode.data.startsWith("poetry-portal")) marks += 1
      return {
        open: parts.map((part) => [
          part.dataset.slot, "in", part.parentElement.dataset.slot || part.parentElement.localName,
          part.checkVisibility() ? "seen" : "unseen", part.matches(":modal") ? "modal" : "",
          (part.dataset.controller || "").split(" ").sort().join(),
          [...document.querySelectorAll(`[aria-controls="${part.id}"], [aria-describedby="${part.id}"]`)]
            .filter((trigger) => part.id && trigger.getClientRects().length > 0)
            .map((trigger) => `${trigger.dataset.slot} ${trigger.getAttribute("aria-expanded")} ${trigger.hasAttribute("data-popup-open")}`).join()
        ].join(" ")),
        focus: said(document.activeElement),
        body: `${document.body.style.overflow}|${document.body.style.pointerEvents}`,
        outside: [...document.body.children].map((child) => child.dataset.slot || child.localName).join(),
        marks,
        twice: ids.filter((id, index) => ids.indexOf(id) !== index),
        borrowed: ids.filter((id) => id.startsWith("poetry-morph-"))
      }
    })()
  JS

  # The round each open part names, where it names one.
  ROUNDS = <<~JS
    [...new Set([...document.querySelectorAll("dialog[open], [data-slot$=-content][data-open]")]
      .flatMap((part) => part.textContent.match(/round \\d+/g) || []))]
  JS

  WATCH = <<~JS
    window.__mgateMorphs = 0; window.__mgateHeard = []
    document.addEventListener("turbo:morph", () => { window.__mgateMorphs += 1 })
    window.addEventListener("error", (event) => {
      if (!event.message.startsWith("ResizeObserver loop")) window.__mgateHeard.push(event.message)
    })
    for (const name of ["popover", "menu", "select", "combobox", "hover-card", "tooltip", "autocomplete"]) {
      for (const type of ["open", "closed"]) document.addEventListener(`poetry:${name}:${type}`, () => window.__mgateHeard.push(`${name} ${type}`))
    }
    for (const type of ["input", "change", "poetry:menubar:value-changed", "poetry:sidebar:mobile-toggle"]) {
      document.addEventListener(type, () => window.__mgateHeard.push(type))
    }
  JS

  SHEET = <<~JS
    (() => {
      const rows = (name) => document.querySelectorAll(`[data-slot=${name}] [id^=gate-row]`).length
      const dialog = document.querySelector("dialog")
      return [
        dialog.matches(":modal") ? "open" : "closed", `sheet ${rows("sidebar-mobile-inner")}`, `column ${rows("sidebar-inner")}`,
        document.getElementById("gate-row-0").textContent.trim(), document.activeElement.id || "no focus",
        `scroll ${document.querySelector("[data-slot=sidebar-content]").scrollTop}`, document.body.style.overflow || "free"
      ].join(", ")
    })()
  JS

  KINDS = %w[page frame stream].freeze

  # The middle of an element, and the buttons that say something.
  FIND = <<~JS
    const middle = (element) => {
      const box = element.getBoundingClientRect()
      return [box.x + box.width / 2, box.y + box.height / 2]
    }
    const saying = (text) => [...document.querySelectorAll("button")].filter((button) => button.textContent.trim() === text)
  JS

  def initialize(session)
    @session = session
    @failures = []
  end

  # @return [Array<String>] what went wrong, a line for each step
  def failures
    @session.visit("/mgate/panels") # the cookies are this page's
    browser.resize(width: 1024, height: 2400)
    %w[stable changing].product(KINDS).each { |ids, kind| stays_open(ids, kind) }
    KINDS.each do |kind|
      twins(kind)
      another_record(kind)
      typed_beside(kind)
    end
    %w[popover menu select served].product(%w[stable changing]).each { |name, ids| the_servers_word(name, ids) }
    browser.resize(width: 500, height: 700)
    %w[stable changing].product(KINDS).each { |ids, kind| sheet(ids, kind) }
    cookies(round: 1, ids: "stable", open: "", twins: "", record: "")
    @failures
  ensure
    browser.resize(width: 1024, height: 768)
  end

  private

  def stays_open(ids, kind)
    start("panels", kind, ids: ids)
    OPENED.each_key do |name|
      step = "#{name}, #{ids} ids, #{kind}"
      rest = read
      open_up(name)
      opened = read
      next @failures << "panels path: #{step}: never opened" if opened["open"].empty?

      heard { serve(kind) }.then { |told| @failures << "panels path: #{step}: sent #{told.inspect}" if told.any? }
      expect("#{step}: through the morph", opened, read)
      card_links("#{step}: open", nil) if name == "card"
      rounds = @session.evaluate_script(ROUNDS)
      @failures << "panels path: #{step}: says #{rounds.inspect}, not round #{@round}" if rounds.any? do |round|
        round != "round #{@round}"
      end

      keyboard.type(:escape)
      settle
      keyboard.type(:escape) if name == "submenu" && read["open"].any?
      settle
      expect("#{step}: closed after it", rest.except("focus"), read.except("focus"))
      card_links("#{step}: closed", "One") if name == "card"
    end
  end

  # The links Tab stops at in the hover card: none while it is open, those
  # the morph brought among them, and all of them once it has closed.
  def card_links(step, first)
    found = @session.evaluate_script(<<~JS)
      [...document.querySelectorAll("[data-slot=hover-card-content] a")]
        .filter((link) => link.tabIndex >= 0).map((link) => link.textContent)
    JS
    wanted = first ? [first, *("Two" if @round.even?)] : []
    @failures << "panels path: #{step}: Tab stops at #{found.inspect}, not #{wanted.inspect}" if found != wanted
  end

  # Two of a kind no one can tell apart: the one that is open is closed,
  # and neither is opened in its place.
  def twins(kind)
    %w[Twin Pair].each do |name|
      start("panels", kind, ids: "changing", twins: "1")
      rest = read
      press_button(name)
      @failures << "panels path: #{name} twins, #{kind}: never opened" if read["open"].empty?
      serve(kind)
      expect("#{name} twins, #{kind}: closed by the morph", rest.except("focus"), read.except("focus"))
      focus = read["focus"]
      @failures << "panels path: #{name} twins, #{kind}: focus is on #{focus}" unless focus.end_with?(name)
    end
  end

  # Text in the open dialog of a record, and in one of the rows beside it
  # that no one can tell apart. With the same record again the dialog's
  # stays; another's dialog never holds it. The render brings a row more,
  # so the row's own is let go, whatever the open dialog had moved.
  def typed_beside(kind)
    { "1" => "typed", "2" => "" }.each do |record, title|
      start("panels", kind, ids: "changing", record: "1")
      @session.execute_script("document.querySelector('[name=\"rows[][note]\"]').focus()")
      keyboard.type("noted")
      press_button("Rename")
      @session.execute_script("document.querySelector('dialog[open] [name=title]').focus()")
      keyboard.type("typed")
      settle
      cookies(record: record)
      serve(kind)
      found = @session.evaluate_script(<<~JS)
        ({ record: document.querySelector("form[action='/mgate/rename'] [name=record]").value,
           open: document.querySelectorAll("dialog[open]").length,
           title: document.querySelector("[name=title]").value,
           rows: [...document.querySelectorAll('[name="rows[][note]"]')].map((row) => row.value) })
      JS
      wanted = { "record" => record, "open" => title.empty? ? 0 : 1, "title" => title, "rows" => ["", "", ""] }
      next if found == wanted

      step = "text in the dialog of a record, then of #{record}, #{kind}"
      @failures << "panels path: #{step}: #{found}, not #{wanted}"
    end
  end

  # One record's dialog and menu, and then another's in their place with a
  # link in common: the open one closes, and no key deletes the other. With
  # the same record again it stays.
  def another_record(kind)
    { "Delete" => "dialog", "Actions" => "menu" }.each do |name, what|
      record("#{what} of a record, then the same, #{kind}", kind, name, "1") { |_, opened| opened }
      record("#{what} of a record, then of another, #{kind}", kind, name, "2") { |rest, _| rest }
    end
  end

  # Opens what is record 1's, has the server render the record named, and
  # expects the page the block picks of the two before. Where that is the
  # one with nothing open, Enter must open and send nothing.
  def record(step, kind, name, record)
    start("panels", kind, ids: "changing", record: "1")
    rest = read
    press_button(name)
    opened = read
    @failures << "panels path: #{step}: never opened" if opened["open"].empty?
    cookies(record: record)
    serve(kind)
    wanted = yield(rest, opened)
    expect(step, wanted.except("focus"), read.except("focus"))
    return if wanted.equal?(opened)

    address = @session.evaluate_script("location.href")
    2.times { keyboard.type(:enter) }
    settle
    now = @session.evaluate_script("location.href")
    @failures << "panels path: #{step}: Enter went to #{now}" if now != address
    @failures << "panels path: #{step}: Enter opened #{read["open"].inspect}" if read["open"].any?
  end

  # A person's close stays while the server says open as before; once it
  # has said closed, its next open opens.
  def the_servers_word(name, ids)
    step = "#{name}, #{ids} ids"
    start("panels", "page", ids: ids, open: name)
    states = [read["open"].size]
    keyboard.type(:escape)
    settle
    states << read["open"].size
    [name, "", name, name, ""].each do |open|
      cookies(open: open)
      serve("page")
      states << read["open"].size
    end
    wanted = [1, 0, 0, 0, 1, 1, 0]
    if states != wanted
      @failures << "panels path: #{step}: the server's word: open #{states.inspect}, not #{wanted.inspect}"
    end
    left = read
    return unless left["marks"].positive? || left["body"] != "|"

    @failures << "panels path: #{step}: the server's word left #{left.inspect}"
  end

  def sheet(ids, kind)
    start("shell", kind, ids: ids)
    step = "the sidebar's sheet, #{ids} ids, #{kind}"
    @session.execute_script("document.querySelector('[data-slot=sidebar-trigger]').click()")
    settle
    @session.execute_script("document.querySelector('[data-slot=sidebar-content]').scrollTop = 90; " \
                            "document.getElementById('gate-row-4').focus({ preventScroll: true })")
    told = heard { serve(kind) }
    @failures << "panels path: #{step}: sent #{told.inspect}" if told.any?
    sheet_says("#{step}: through the morph",
               "open, sheet 12, column 0, Row 0 round #{@round}, gate-row-4, scroll 90, hidden")
    keyboard.type(:escape)
    settle
    sheet_says("#{step}: closed", "closed, sheet 0, column 12, Row 0 round #{@round}", "free")
    @session.execute_script("document.querySelector('[data-slot=sidebar-trigger]').click()")
    settle
    serve(kind)
    browser.resize(width: 1100, height: 700)
    settle
    sheet_says("#{step}: widened", "closed, sheet 0, column 12, Row 0 round #{@round}", "free")
    browser.resize(width: 500, height: 700)
  end

  def sheet_says(step, *wanted)
    found = @session.evaluate_script(SHEET)
    @failures << "panels path: #{step}: #{found}, not #{wanted.join(" .. ")}" unless wanted.all? do |part|
      found.include?(part)
    end
  end

  def open_up(name)
    how = OPENED.fetch(name)
    spot = @session.evaluate_script(<<~JS)
      (() => {
        #{FIND}
        const opener = #{how.start_with?("[") ? "document.querySelector(#{how.to_json})" : "saying(#{how.to_json})[0]"}
        #{"opener.focus()" unless %w[context].include?(name)}
        return middle(opener)
      })()
    JS
    case name
    when "context"
      browser.mouse.click(x: spot[0], y: spot[1], button: :right)
      # Left there, a render could bring a tooltip's trigger under it and
      # away again, which closes it.
      browser.mouse.move(x: 1, y: 1)
    when "autocomplete" then keyboard.type("o")
    when "card", "tooltip" then nil
    else keyboard.type(:enter)
    end
    settle
    return unless name == "submenu"

    on_sub = -> { @session.evaluate_script("document.activeElement.dataset.slot") == "dropdown-menu-sub-trigger" }
    3.times { keyboard.type(:down) unless on_sub.call }
    keyboard.type(:right)
    settle
  end

  # The last button that says so, by the pointer, which then leaves.
  def press_button(name)
    spot = @session.evaluate_script("(() => { #{FIND} return middle(saying(#{name.to_json}).at(-1)) })()")
    browser.mouse.click(x: spot[0], y: spot[1])
    settle
    browser.mouse.move(x: 1, y: 1)
  end

  # Visits a page; a frame is loaded once, since only what it loads again
  # is morphed.
  def start(page, kind, ids:, open: "", twins: "", record: "")
    @round = 1
    cookies(round: @round, ids: ids, open: open, twins: twins, record: record)
    browser.mouse.move(x: 1, y: 1)
    @session.visit("/mgate/#{page}")
    raise "panels page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    @session.execute_script(WATCH)
    if kind == "frame"
      @session.execute_script(<<~JS)
        const frame = document.getElementById("gate-panels")
        frame.addEventListener("turbo:frame-load", () => { window.__mgateFramed = true })
        frame.setAttribute("refresh", "morph")
        frame.src = location.href
      JS
      wait_for("the frame") { @session.evaluate_script("window.__mgateFramed === true") }
    end
    settle
  end

  # The server renders the next round.
  def serve(kind)
    cookies(round: @round += 1)
    case kind
    when "page"
      morphs = @session.evaluate_script("window.__mgateMorphs")
      @session.execute_script("Turbo.session.refresh(location.href)")
      wait_for("a morph") { @session.evaluate_script("window.__mgateMorphs") > morphs }
    when "frame" then @session.execute_script("document.getElementById('gate-panels').reload()")
    when "stream"
      @session.execute_script(<<~JS)
        fetch(location.href).then((response) => response.text()).then((html) => {
          const body = new DOMParser().parseFromString(html, "text/html").getElementById("gate-panels-body")
          Turbo.renderStreamMessage(`<turbo-stream action="replace" method="morph" target="gate-panels-body"><template>${body.outerHTML}</template></turbo-stream>`)
        })
      JS
    end
    wait_for("round #{@round}") do
      @session.evaluate_script("document.getElementById('gate-panels-body').dataset.round") == @round.to_s
    end
    settle
  end

  def heard
    @session.execute_script("window.__mgateHeard = []")
    yield
    @session.evaluate_script("window.__mgateHeard")
  end

  def expect(step, wanted, found)
    wanted.each do |name, state|
      if found[name] != state
        @failures << "panels path: #{step}: #{name} is #{found[name].inspect}, not #{state.inspect}"
      end
    end
  end

  def wait_for(what)
    Timeout.timeout(10) { sleep 0.02 until yield }
  rescue Timeout::Error
    raise "panels path: #{what} never came"
  end

  def read = @session.evaluate_script(READ)
  def browser = @session.driver.browser
  def keyboard = browser.keyboard

  def cookies(**values)
    values.each { |name, value| @session.execute_script("document.cookie = '#{name}=#{value}; path=/'") }
  end

  # Two frames after a moment: what a morph and a closing leave for later.
  def settle
    @session.evaluate_async_script(<<~JS)
      const done = arguments[0]
      setTimeout(() => requestAnimationFrame(() => requestAnimationFrame(() => done())), 60)
    JS
  end
end
