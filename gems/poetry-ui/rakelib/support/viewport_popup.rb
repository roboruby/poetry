# frozen_string_literal: true

require_relative "hooked_entry"

# The popup of a Navigation Menu's viewport, seen in a real browser with
# motion on: how it comes in on a cold open, what size it is drawn at
# while one panel takes another's place, and how it leaves when the menu
# closes. Each is visited and watched as a
# hooked entry is (motion on, the motion gate's own watch from before the
# page's first script, on a page free to move) and judged from the
# page's frames and transition events, never from a clock.
#
# The entry and the exit are the theme's to give. The eight ported themes
# start the popup at nine tenths of its size and transparent, and end it
# there; the default theme gives it neither style, and there nothing moves. The dictionary says
# which properties ease, so one stylesheet can show both: in a theme that
# gives the popup no starting style the proof first holds that it is at
# rest from its first frame, then dresses the page with the ported themes'
# starting style, in the layer a theme is in, and holds the entry. The
# exit is held the same way: gone at once first, then dressed. In a
# ported theme (POETRY_THEME=luma, with the assets built for it) nothing
# is dressed and what is held is the theme's own.
class PoetryViewportPopup < PoetryHookedEntry
  PAGE = "/previews/poetry/ui/navigation_menu/viewport"
  POPUP = '[data-slot="navigation-menu-popup"]'
  FIRST = '[aria-controls$="panel-products"]'
  SECOND = '[aria-controls$="panel-company"]'
  # What the popup's starting and ending styles change, which its transition has to name.
  EASED = %w[opacity scale].freeze
  # The two sides of a size.
  SIDES = %w[width height].freeze

  # How long the eight ported themes take over the exit, in seconds, where
  # the dictionary's own length is 0.35.
  EXIT_SECONDS = 0.15

  # The starting and the ending style the eight ported themes give the
  # popup, the length written as duration-150 compiles.
  THEMED_CSS = <<~CSS
    @layer base {
      [data-slot="navigation-menu-popup"][data-ending-style] {
        scale: 0.9; opacity: 0; --tw-duration: 150ms; transition-duration: 150ms;
      }
      [data-slot="navigation-menu-popup"][data-starting-style] { scale: 0.9; opacity: 0; }
    }
  CSS

  # Whether the page's theme gives the popup a starting style of its own:
  # what the popup computes while it wears the attribute, closed.
  THEMED_JS = <<~JS
    (() => {
      const popup = document.querySelector(arguments[0]);
      popup.setAttribute("data-starting-style", "");
      const themed = getComputedStyle(popup).opacity === "0";
      popup.removeAttribute("data-starting-style");
      return themed;
    })()
  JS

  # Whether the second panel has been told to open.
  SECOND_OPEN_JS = %(document.querySelector('[id$="panel-company"]').hasAttribute("data-open"))

  # Whether the menu has closed and its popup with it.
  SHUT_JS = %(document.querySelector('[data-slot="navigation-menu-positioner"]').hidden)

  # Opens the menu cold and raises with everything that was wrong with the
  # popup's way in.
  def enters
    themed = nil
    watch = cold_open { themed = @session.evaluate_script(THEMED_JS, POPUP) }
    complaints = []
    unless themed
      complaints.concat(unmoved(watch))
      watch = cold_open { @session.execute_script(DRESS_JS, THEMED_CSS) }
    end
    complaints.concat(eased(watch))
    return if complaints.empty?

    how = themed ? "in the theme's own style" : "dressed as a ported theme dresses it"
    raise "#{complaints.join(", and ")} (#{how})"
  end

  # Opens the menu, closes it with Escape and raises with everything that
  # was wrong with the popup's way out.
  def leaves
    themed = nil
    watch = shut { themed = @session.evaluate_script(THEMED_JS, POPUP) }
    complaints = []
    unless themed
      held = watch.fetch("frames").count { |frame| frame["closed"] }
      complaints << "#{held} frames drew it after it was told to close, in a theme that ends it nowhere" if
        held.positive?
      watch = shut { @session.execute_script(DRESS_JS, THEMED_CSS) }
    end
    complaints.concat(faded(watch))
    return if complaints.empty?

    how = themed ? "in the theme's own style" : "dressed as a ported theme dresses it"
    raise "#{complaints.join(", and ")} (#{how})"
  end

  # Opens the first panel, lets the second take its place, and raises when
  # a frame of the change drew the popup smaller than both the size it had
  # and the size it came to: a popup that collapses and grows from nothing.
  def keeps_its_size_through_a_change
    watch = watched(PAGE, POPUP, nil) do
      @session.find(FIRST, match: :first).click
      rest
      @session.execute_script("window.__motionWatch.phase = 'change'")
      @session.find(SECOND, match: :first).hover
      wait("the second panel never opened") { @session.evaluate_script(SECOND_OPEN_JS) }
    end
    complaints = between(watch.fetch("frames"))
    raise complaints.join(", and ") unless complaints.empty?
  end

  private

  # A visit that opens the first panel cold; the block, when one is given,
  # runs on the page before the press. Returns what the page kept.
  def cold_open
    watched(PAGE, POPUP, nil) do
      yield if block_given?
      @session.find(FIRST, match: :first).click
    end
  end

  # A visit that opens the first panel, lets it rest and closes the menu;
  # the block runs on the page before the press. Returns what the page kept.
  def shut
    watched(PAGE, POPUP, nil, ended: SHUT_JS) do
      yield
      @session.find(FIRST, match: :first).click
      rest
      @session.execute_script("window.__motionWatch.phase = 'close'")
      @session.send_keys(:escape)
    end
  end

  # Waits for the popup to be open with nothing on the page still running.
  def rest
    wait("the popup never came to rest") do
      @session.evaluate_script(PoetryMotionGate::OPEN_JS) && @session.evaluate_script(PoetryMotionGate::SETTLED_JS)
    end
    2.times { @session.evaluate_async_script("requestAnimationFrame(() => arguments[0](true))") }
  end

  # A popup whose theme gives it no starting style: every frame draws it
  # where it rests, and it runs no transition of its own.
  def unmoved(watch)
    frames = watch.fetch("frames")
    at_rest = frames.last
    away = frames.count do |frame|
      PoetryMotion::Verdict.distance(frame, at_rest) > 0.5 || (frame["opacity"] - at_rest["opacity"]).abs > 0.01
    end
    complaints = PoetryMotion::Verdict.moved(watch, entry: nil, exit: nil)
    complaints << "#{away} of its frames drew it away from rest, in a theme that gives it no starting style" if
      away.positive?
    complaints
  end

  # A popup that has a starting style: the first frame draws it there,
  # smaller than at rest and not to be seen, no frame after is fainter or
  # smaller than the one before, and each property the starting style
  # changes runs one transition, whole.
  def eased(watch)
    frames = watch.fetch("frames")
    first = frames.first
    at_rest = frames.last
    complaints = []
    unless first["starting"] && first["opacity"] <= 0.01 && first["width"] < at_rest["width"] - 1
      complaints << "the first frame drew it #{first["width"].round(1)}px wide of #{at_rest["width"].round(1)} at " \
                    "#{first["opacity"].round(2)} of its opacity, not at its starting style"
    end
    back = frames.each_cons(2).count do |before, after|
      after["opacity"] < before["opacity"] - 0.01 || after["width"] < before["width"] - 0.5
    end
    complaints << "#{back} of its frames drew it fainter or smaller than the frame before" if back.positive?
    complaints + EASED.flat_map { |property| PoetryMotion::Verdict.moved(watch, entry: { transition: property }, exit: nil) }
  end

  # A popup that has an ending style: it is drawn after it was told to
  # close, no frame draws it stronger or larger than the one before, none
  # smaller than the ending style's nine tenths, the last hardly shows it,
  # and each property the ending style changes runs one transition, whole
  # and as long as the theme says.
  def faded(watch)
    at_rest = watch.fetch("frames").reverse.find { |frame| frame["open"] }
    leaving = watch.fetch("frames").select { |frame| frame["closed"] && frame["phase"] == "close" }
    return ["no frame drew it after it was told to close"] if leaving.empty?

    complaints = []
    back = [at_rest, *leaving].each_cons(2).count do |before, after|
      after["opacity"] > before["opacity"] + 0.01 || after["width"] > before["width"] + 0.5
    end
    complaints << "#{back} of its frames drew it stronger or larger than the frame before" if back.positive?
    least = SIDES.find { |side| leaving.any? { |frame| frame[side] < (at_rest[side] * 0.9) - 1 } }
    complaints << "a frame drew it under nine tenths of its #{least}" if least
    complaints << "it was gone at #{leaving.last["opacity"].round(2)} of its opacity" if leaving.last["opacity"] > 0.05
    own = watch.fetch("events").select { |event| event["own"] && event["pseudo"].empty? && event["phase"] == "close" }
    complaints.concat(EASED.flat_map { |property| PoetryMotion::Verdict.ran(own, { transition: property }, "exit") })
    ended = own.select { |event| event["type"] == "transitionend" && EASED.include?(event["what"]) }
    long = ended.find { |event| (event["elapsed"] - EXIT_SECONDS).abs > 0.002 }
    if long
      complaints << "its #{long["what"]} took #{long["elapsed"].round(3)}s to leave, not the theme's #{EXIT_SECONDS}s"
    end
    complaints
  end

  # The frames of a change of panel against the two sizes it goes between:
  # the popup as it rested with the first panel and as it rests with the
  # second.
  def between(frames)
    from = frames.reverse.find { |frame| frame["phase"] == "open" }
    change = frames.select { |frame| frame["phase"] == "change" }
    return ["no frame drew the popup before the change or through it"] if from.nil? || change.empty?

    to = change.last
    return ["the two panels size the popup alike: this would prove nothing"] if
      SIDES.all? { |side| (from[side] - to[side]).abs < 1 }

    small = change.select { |frame| SIDES.any? { |side| frame[side] < [from[side], to[side]].min - 0.5 } }
    return [] if small.empty?

    least = small.min_by { |frame| frame["width"] }
    ["#{small.size} of its frames drew it smaller than both the size it had (#{size(from)}) and the size it came " \
     "to (#{size(to)}), down to #{size(least)}"]
  end

  # A frame's size, for a message.
  def size(frame) = "#{frame["width"].round(1)}x#{frame["height"].round(1)}"
end
