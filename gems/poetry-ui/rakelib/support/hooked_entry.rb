# frozen_string_literal: true

require_relative "motion_gate"

# A dialog given an entry of its own through the starting-style hook, seen
# in a real browser with motion on. A Sheet and the Sidebar's dialog for a
# narrow window wear data-starting-style for their first frames, so that a
# host's stylesheet or a class of the caller's can say where the entry
# starts and let a transition run it from there. A browser works out a
# dialog's style inside showModal(), so the attribute has to be on by
# then: put on after it, the dialog is drawn at rest, moves toward its
# starting style and is back two frames later.
#
# No theme styles these two through the hook (they enter by keyframes), so
# no preview can show it and the motion gate's table, which is held on
# previews, has no row for it. The page here is a preview dressed as a
# host would dress it: the theme's keyframes off, and a transition from a
# place outside the window. It is watched as a row of the gate is (the
# gate's own watch, from before the page's first script, on a page the
# gate's own question finds free to move) and judged from the page's
# frames and transition events, never from a clock.
class PoetryHookedEntry
  # What a host says, in the layer its utilities are in.
  CSS = <<~CSS
    @layer utilities {
      dialog[data-slot="%<slot>s"] { animation: none; transition: translate 0.3s ease-out, opacity 0.3s ease-out; }
      dialog[data-slot="%<slot>s"][data-starting-style] { translate: %<from>s 0; opacity: 0; }
    }
  CSS

  # Adds a style block to the page.
  DRESS_JS = <<~JS
    (() => {
      const style = document.createElement("style");
      style.textContent = arguments[0];
      document.head.append(style);
    })()
  JS

  # An entry watched through the rig's session.
  def initialize(session)
    @session = session
  end

  # Opens the dialog of a preview dressed through the hook and raises with
  # everything that was wrong with its entry. slot: the dialog's part name.
  # from: where its starting style puts it, as a translate ("100%" is its
  # own width to the right). opener: what is pressed. window: [width,
  # height] where the default window will not do.
  def hold(url, slot:, from:, opener:, window: nil)
    watch = watched(url, %(dialog[data-slot="#{slot}"]), window) do
      @session.execute_script(DRESS_JS, format(CSS, slot: slot, from: from))
      @session.find(opener, match: :first).click
    end
    complaints = travel(watch.fetch("frames")) +
                 PoetryMotion::Verdict.moved(watch, entry: { transition: "translate" }, exit: nil)
    raise complaints.join(", and ") unless complaints.empty?
  end

  private

  # Visits the page with motion on and the gate's watch in place, runs the
  # block (the dressing and the press), waits for the dialog to be open
  # and at rest, and returns what the page kept. ended: what the page
  # says once the visit has got where it goes, where that is not open. The
  # rig is put back as it was: reduced motion, and its own window.
  def watched(url, part, window, ended: PoetryMotionGate::OPEN_JS)
    page = @session.driver.browser.page
    @session.current_window.resize_to(*window) if window
    prefer("no-preference")
    watching = page.command("Page.addScriptToEvaluateOnNewDocument",
                            source: PoetryMotionGate.watch_js(part: part, form: nil, phase: "open"))
    poetry_ui_visit_preview(@session, url)
    network = @session.driver.browser.network
    network.respond_to?(:wait_idle) ? network.wait_idle : network.wait_for_idle
    yield
    wait("#{part} never came to rest") do
      @session.evaluate_script(ended) && @session.evaluate_script(PoetryMotionGate::SETTLED_JS)
    end
    2.times { @session.evaluate_async_script("requestAnimationFrame(() => arguments[0](true))") }
    @session.evaluate_script("window.__motionWatch").tap { |watch| free!(watch, url) }
  ensure
    page.command("Page.removeScriptToEvaluateOnNewDocument", identifier: watching["identifier"]) if watching
    prefer("reduce")
    @session.current_window.resize_to(*POETRY_BROWSER_VIEWPORT) if window
  end

  # Holds the visit to a page that was free to move: the browser took the
  # preference, nothing on the page stills an element with no part name,
  # and a frame drew the dialog.
  def free!(watch, url)
    reduced = @session.evaluate_script("matchMedia('(prefers-reduced-motion: reduce)').matches")
    raise "the page at #{url} says reduced motion is asked for: this would prove nothing" if reduced

    free = @session.evaluate_script(PoetryMotionGate::FREE_JS)
    raise "a rule at #{url} stills everything (#{free}): this would prove nothing" unless free == "1s free"
    raise "no frame drew the dialog at #{url}" if watch.fetch("frames").empty?
  end

  # What the frames say of the way in: the first one draws the dialog
  # where its starting style puts it, its own width from rest and not to
  # be seen, and no frame after is further from rest, or fainter, than the
  # one before.
  def travel(frames)
    rest = frames.last
    away = frames.map { |frame| [PoetryMotion::Verdict.distance(frame, rest), rest["opacity"] - frame["opacity"]] }
    complaints = []
    far, faint = away.first
    unless far >= rest["width"] - 0.5 && faint >= 0.99
      complaints << "the first frame drew it #{far.round(1)}px from rest at #{frames.first["opacity"].round(2)} " \
                    "of its opacity, not where its starting style puts it"
    end
    stepped = away.each_cons(2).count { |before, after| after[0] > before[0] + 0.5 || after[1] > before[1] + 0.01 }
    complaints << "#{stepped} of its frames drew it further from rest than the frame before" if stepped.positive?
    complaints
  end

  # Tells the browser what the person prefers; it holds across navigations.
  def prefer(value)
    @session.driver.browser.page.command("Emulation.setEmulatedMedia",
                                         features: [{ "name" => "prefers-reduced-motion", "value" => value }])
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
end
