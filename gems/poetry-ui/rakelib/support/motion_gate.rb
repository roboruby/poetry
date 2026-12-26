# frozen_string_literal: true

require "json"
require_relative "motion_rows"

# The motion gate's driver: it takes one row of the table
# (rakelib/support/motion_rows.rb says what a row is) through each of its
# states in a real browser and hands what the page did to the judgement.
#
# Two things about the rig every browser task shares would let a row hold
# for the wrong reason, and the driver undoes both. The rig emulates
# reduced motion: each state tells the browser its own preference, and the
# rig is put back when the gate is done. And the preview layout switches
# every transition and animation off under that preference, for the
# pictures, where an app has no such rule: a page here deletes that rule
# before anything is drawn, and goes on where it finds none. Whatever
# words such a rule is written in, every page is then asked whether an
# element with no part name is free to move, and the row stops where
# it is not.
#
# A part that comes and goes is watched from before the page's first
# script: every transition and animation event in the document, and on
# every frame that draws the part where it is, how opaque, and which
# state it says it is in. The judgement reads those, never a clock; the
# waits below only say when to stop waiting for a page that did nothing.
class PoetryMotionGate
  DESKTOP = [1024, 768].freeze

  # What a page runs before any script of its own. It says data-motion on
  # <html> as soon as there is one, deletes the layout's rule as soon as its
  # style block is parsed, and keeps the two lists the judgement reads.
  #
  # The part is the first element the row's selector finds, and it is
  # held from then on: a menu moves its list to the end of the page as it
  # opens, where the selector would find its neighbour's instead. The
  # events are heard at the document and on the part itself, since one
  # sent to a part that has just left the page (a toast at the end of its
  # exit) never reaches the document.
  def self.watch_js(part:, form:, phase:)
    <<~JS
      (() => {
        const SELECTOR = #{part.to_json};
        const FORM = #{form.to_json};
        const KEPT = #{PoetryMotion::KEPT.to_json};
        const TYPES = ["transitionrun", "transitionend", "transitioncancel",
                       "animationstart", "animationend", "animationcancel"];
        const watch = { frames: [], events: [], phase: #{phase.to_json}, unrigged: 0 };
        const heard = new WeakSet();
        const kept = (element) => KEPT.some((kind) => (element.getAttribute("class") || "").includes(kind));
        const seconds = (list) => Math.max(0, ...String(list).split(",").map((time) => {
          const value = parseFloat(time);
          return Number.isNaN(value) ? 0 : (time.trim().endsWith("ms") ? value / 1000 : value);
        }));

        let held = null;
        const hear = (event) => {
          const target = event.target;
          if (heard.has(event) || !(target instanceof Element)) return;
          heard.add(event);
          const own = target === part();
          const style = own ? getComputedStyle(target, event.pseudoElement || null) : null;
          const lasts = style && (event.type.startsWith("animation") ? style.animationDuration : style.transitionDuration);
          watch.events.push({
            type: event.type, what: event.propertyName || event.animationName, slot: target.getAttribute("data-slot"),
            pseudo: event.pseudoElement || "", kept: kept(target), own, phase: watch.phase,
            elapsed: event.elapsedTime, declared: style ? seconds(lasts) : null
          });
        };
        const part = () => {
          if (held && held.isConnected) return held;
          const found = document.querySelector(SELECTOR);
          if (found) for (const type of TYPES) found.addEventListener(type, hear, true);
          return found ? (held = found) : held;
        };
        for (const type of TYPES) document.addEventListener(type, hear, true);
        window.__motionPart = () => { const node = part(); return node && node.isConnected ? node : null; };

        const shown = (node) => {
          if (node.tagName === "DIALOG") return node.open;
          const box = node.getBoundingClientRect();
          return getComputedStyle(node).display !== "none" && box.width > 0 && box.height > 0;
        };
        const tick = () => {
          const node = part();
          if (node && shown(node)) {
            const box = node.getBoundingClientRect();
            watch.frames.push({
              phase: watch.phase, top: box.top, left: box.left, width: box.width, height: box.height,
              opacity: Number(getComputedStyle(node).opacity), starting: node.hasAttribute("data-starting-style"),
              open: node.hasAttribute("data-open"), closed: node.hasAttribute("data-closed")
            });
          }
          if (watch.frames.length < 1500) requestAnimationFrame(tick);
        };
        requestAnimationFrame(tick);

        const unrig = () => {
          for (const sheet of document.styleSheets) {
            if (!sheet.ownerNode || sheet.ownerNode.tagName !== "STYLE") continue;
            for (let index = sheet.cssRules.length - 1; index >= 0; index -= 1) {
              const rule = sheet.cssRules[index];
              if (rule instanceof CSSMediaRule && /prefers-reduced-motion/.test(rule.conditionText) &&
                  /transition:\\s*none\\s*!important/.test(rule.cssText)) {
                sheet.deleteRule(index);
                watch.unrigged += 1;
              }
            }
          }
        };
        const prepare = () => {
          if (FORM && document.documentElement) document.documentElement.setAttribute("data-motion", FORM);
          unrig();
          part();
        };
        const parsing = new MutationObserver(prepare);
        parsing.observe(document, { childList: true, subtree: true });
        document.addEventListener("DOMContentLoaded", () => { prepare(); parsing.disconnect(); }, { once: true });
        window.__motionWatch = watch;
      })()
    JS
  end

  # Whether the part is open and has shed its starting style.
  OPEN_JS = <<~JS
    (() => {
      const node = window.__motionPart();
      if (!node || !node.hasAttribute("data-open") || node.hasAttribute("data-starting-style")) return false;
      return node.tagName === "DIALOG" ? node.open : getComputedStyle(node).display !== "none";
    })()
  JS

  # Whether the part is gone: out of the page, closed, or not displayed.
  GONE_JS = <<~JS
    (() => {
      const node = window.__motionPart();
      if (!node) return true;
      return node.tagName === "DIALOG" ? !node.open : getComputedStyle(node).display === "none";
    })()
  JS

  # Whether everything on the page that ends has ended. What repeats for
  # ever and what follows a scroll never ends, and is not waited for.
  SETTLED_JS = <<~JS
    document.getAnimations().every((animation) => {
      const timing = animation.effect && animation.effect.getComputedTiming();
      return !timing || timing.iterations === Infinity || animation.timeline !== document.timeline ||
             animation.playState !== "running";
    })
  JS

  # What the browser computed for a part, or for one of its pseudo-elements.
  DECLARED_JS = <<~JS
    (() => {
      const node = document.querySelector(arguments[0]);
      if (!node) return { found: false };
      const style = getComputedStyle(node, arguments[1]);
      const seconds = Math.max(0, ...style.transitionDuration.split(",").map((time) => {
        const value = parseFloat(time);
        return Number.isNaN(value) ? 0 : (time.trim().endsWith("ms") ? value / 1000 : value);
      }));
      return { found: true, property: style.transitionProperty, seconds, animation: style.animationName };
    })()
  JS

  # The animations of a part and of everything inside it: each one's name,
  # its state, and whether it follows a scroll and not the clock.
  RUNNING_JS = <<~JS
    (() => {
      const node = document.querySelector(arguments[0]);
      if (!node) return [];
      return node.getAnimations({ subtree: true }).map((animation) => (
        { name: animation.animationName || animation.transitionProperty || "?", state: animation.playState,
          scroll: animation.timeline !== document.timeline }
      ));
    })()
  JS

  # What the page lets an element with no part name do: the length of a
  # transition and the name of an animation it is given in its own style
  # attribute. "1s free" on a page where nothing stills everything.
  FREE_JS = <<~JS
    (() => {
      const probe = document.createElement("div");
      probe.style.transition = "opacity 1s";
      probe.style.animation = "1s free";
      document.body.append(probe);
      const style = getComputedStyle(probe);
      const allowed = `${style.transitionDuration} ${style.animationName}`;
      probe.remove();
      return allowed;
    })()
  JS

  # How many visits found the layout's rule and deleted it.
  attr_reader :unrigged

  # A gate over the rig's session.
  def initialize(session)
    @session = session
    @unrigged = 0
  end

  # Takes one row through its states and raises with everything that was
  # wrong, each complaint under the state it was seen in.
  def hold(row)
    complaints = row.kind == :opens ? comes_and_goes(row) : stays(row)
    raise complaints.join(". ") unless complaints.empty?
  ensure
    tell("reduce")
    resize(DESKTOP)
  end

  private

  # A part that comes and goes: a visit of its own in each state.
  def comes_and_goes(row)
    row.states.flat_map do |state|
      facts = PoetryMotion::STATES.fetch(state)
      watch = watched(row, facts)
      found = if facts[:still] then PoetryMotion::Verdict.still(watch)
              else PoetryMotion::Verdict.moved(watch, entry: row.entry, exit: row.exit)
              end
      said(facts, found)
    end
  end

  # A part that is always there: one visit, read in each state in turn.
  def stays(row)
    arrive(row, form: nil, phase: "before")
    row.before.to_a.each { |step| take(step) }
    row.states.flat_map do |state|
      facts = PoetryMotion::STATES.fetch(state)
      enter_state(facts)
      said(facts, read(row, facts))
    end
  ensure
    @session.execute_script("document.documentElement.removeAttribute('data-motion')")
  end

  # One state's complaints as one clause of the row's failure.
  def said(facts, complaints)
    complaints.empty? ? [] : ["#{facts[:label]}, #{complaints.join(", and ")}"]
  end

  # What one state shows of a part that is always there.
  def read(row, facts)
    if row.kind == :keeps
      PoetryMotion::Verdict.keeps(@session.evaluate_script(RUNNING_JS, row.part), row.runs)
    else
      reading = @session.evaluate_script(DECLARED_JS, row.part, row.pseudo)
      if facts[:still] then PoetryMotion::Verdict.declares_none(reading)
      else PoetryMotion::Verdict.declares_motion(reading, row.moves)
      end
    end
  end

  # Opens the row's part and closes it again in one state, and returns
  # what the page kept of it.
  def watched(row, facts)
    tell(facts[:media])
    arrive(row, form: facts[:form], phase: row.open.first == :arrival ? "open" : "before")
    told!(facts)
    row.before.each do |step|
      take(step)
      settle
    end
    phase("open")
    take(row.open)
    wait("#{row.part} never opened") { @session.evaluate_script(OPEN_JS) }
    settle
    phase("close")
    take(row.close)
    wait("#{row.part} was still there") { @session.evaluate_script(GONE_JS) }
    settle
    @session.evaluate_script("window.__motionWatch")
  end

  # Visits the row's page with the watch in place from its first script,
  # in the row's window, and holds the page to the state it was asked for.
  def arrive(row, form:, phase:)
    resize(row.viewport || DESKTOP)
    pointer.move(x: 1, y: 1)
    page = @session.driver.browser.page
    source = self.class.watch_js(part: row.part, form: form, phase: phase)
    watching = page.command("Page.addScriptToEvaluateOnNewDocument", source: source)
    poetry_ui_visit_preview(@session, row.url)
    network = @session.driver.browser.network
    network.respond_to?(:wait_idle) ? network.wait_idle : network.wait_for_idle
    deleted = @session.evaluate_script("window.__motionWatch.unrigged")
    raise "#{deleted} rules deleted from #{row.url}, not the layout's one: this would prove nothing" if deleted > 1

    @unrigged += deleted
    said = @session.evaluate_script("document.documentElement.getAttribute('data-motion')")
    raise "#{row.url} says data-motion=#{said.inspect}, not #{form.inspect}" unless said == form

    free = @session.evaluate_script(FREE_JS)
    return if free == "1s free"

    raise "an element with no part name is not free to move at #{row.url} (#{free}): a rule of the page's own " \
          "still switches everything off, and a row here would prove nothing"
  ensure
    page.command("Page.removeScriptToEvaluateOnNewDocument", identifier: watching["identifier"]) if watching
  end

  # Puts a page that is already there in a state: the preference, and
  # what <html> says.
  def enter_state(facts)
    tell(facts[:media])
    @session.execute_script(<<~JS, facts[:form])
      if (arguments[0]) document.documentElement.setAttribute("data-motion", arguments[0]);
      else document.documentElement.removeAttribute("data-motion");
    JS
    2.times { next_frame }
    told!(facts)
  end

  # Holds the page to the preference the state told the browser: a state
  # the browser never took would be judged as another.
  def told!(facts)
    reduced = @session.evaluate_script("matchMedia('(prefers-reduced-motion: reduce)').matches")
    return if reduced == (facts[:media] == "reduce")

    raise "the page says reduced motion is #{reduced ? "asked for" : "not asked for"}, #{facts[:label]}"
  end

  # One step of a row.
  def take(step)
    kind, what = step
    case kind
    when :press then @session.find(what, match: :first).click
    when :hover then @session.find(what, match: :first).hover
    when :context then @session.find(what, match: :first).right_click
    when :focus then @session.execute_script("document.querySelector(arguments[0]).focus()", what)
    when :key then @session.send_keys(what)
    when :away then pointer.move(x: 1, y: 1)
    when :arrival then nil
    else raise ArgumentError, "no step is called #{kind.inspect}"
    end
  end

  # Waits for everything that ends to end, then for two frames, so the
  # last frame watched is the page at rest.
  def settle
    wait("the page never came to rest") { @session.evaluate_script(SETTLED_JS) }
    2.times { next_frame }
  end

  # Waits for the block to hold. The clock here only gives up on a page
  # that did nothing; no judgement reads it.
  def wait(what, seconds: 10)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    until yield
      raise "#{what} after #{seconds}s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.02
    end
  end

  # Names the phase the events and frames that follow belong to.
  def phase(name)
    @session.execute_script("window.__motionWatch.phase = arguments[0]", name)
  end

  # Waits for the page's next frame.
  def next_frame
    @session.evaluate_async_script("requestAnimationFrame(() => arguments[0](true))")
  end

  # Tells the browser what the person prefers; it holds across navigations.
  def tell(media)
    @session.driver.browser.page.command("Emulation.setEmulatedMedia",
                                         features: [{ "name" => "prefers-reduced-motion", "value" => media }])
  end

  # Sizes the window, when it is not that size already.
  def resize(size)
    return if @size == size

    @session.current_window.resize_to(*size)
    @size = size
  end

  # The browser's pointer.
  def pointer = @session.driver.browser.page.mouse
end
