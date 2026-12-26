# frozen_string_literal: true

# What a drawer does that only a browser with motion on can show: one
# method per proof, each raising on the first thing that is not so. The
# rig every other browser task shares emulates reduced motion, where a
# drawer is drawn at rest and its entry cannot be seen at all, so the
# proofs about the entry turn motion on for themselves and put the rig
# back as it was.
#
# The entry is read from the page's own frames and events, never from a
# clock, so a loaded machine cannot fail it: where the drawer is on the
# first frame that draws it, that every frame after is no further from
# rest than the one before, and that one transition ran its whole
# declared length and was never cut short.
#
# The backdrop is read the same way, frame by frame and by the events of
# its own transition: that it fades in and out with its drawer, and that
# under a swipe, where it has always followed the hand, the two fades
# meet without a jump.
#
# Where a drawer stands is the other thing only a browser lays out. The
# proofs of a drawer inside another keep the rig's reduced motion, so
# every box they read is a drawer at rest.
class PoetryDrawerProofs
  # Each proof method with the name its result prints under.
  PROOFS = {
    enters_from_below: "a bottom drawer comes up from under the window, opened by a press or from the keyboard",
    enters_from_each_other_edge: "a drawer comes in from outside the window on the edge it opens from: " \
                                 "top, left and right",
    enters_without_the_top_layer: "a drawer that is not modal comes in from outside the window too",
    enters_to_its_first_snap_point: "a sheet with snap points comes up from under the window to its first point, " \
                                    "never from above it",
    enters_with_overscroll: "a drawer that gives at its open edge comes up from under the window",
    enters_when_the_server_opens_it: "a drawer the server opens comes up from under the window as the page arrives",
    backdrop_fades_in_and_out_with_the_drawer: "a drawer's backdrop fades in with it, from clear, and out with " \
                                               "it, each by one transition as long as the drawer's own",
    backdrop_follows_a_swipe_and_fades_from_where_it_is_let_go: "under a swipe the backdrop is one less the " \
                                                                "swipe's progress; let go short it comes " \
                                                                "back, let go past half way it fades out " \
                                                                "from where the swipe left it",
    focus_on_the_way_in_is_judged_at_rest: "a control focused while a sheet with snap points is on its way in is " \
                                           "judged by where it rests: one in view leaves the sheet at its first " \
                                           "point, one under the window raises it",
    nested_sheet_stands_where_alone: "a bottom sheet opened from inside a sheet that rests at a snap point stands " \
                                     "where it stands alone, in the window",
    nested_edge_panel_stands_where_alone: "an edge panel opened from inside that sheet stands where it stands alone",
    nested_sheet_rests_at_its_own_point: "a sheet with snap points of its own, opened from inside that sheet, " \
                                         "rests at its own first point"
  }.freeze

  DRAWER = 'dialog[data-slot="drawer-content"]'
  # Whether the page's drawer is open.
  OPEN_JS = "document.querySelector(#{DRAWER.to_json}).open".freeze
  OPENER = '[data-action*="drawer#open"]'

  # What a page runs before any script of its own, so a drawer that opens
  # as the page arrives is watched from its first frame: the transitions
  # the drawer's dialog runs, cuts short and ends, those of its backdrop
  # apart (veil), and on every frame that draws it where it is, how much
  # of it is inside the window and how opaque its backdrop is.
  WATCH_JS = <<~JS
    (() => {
      const entry = { frames: [], runs: [], cuts: [], ends: [], veil: { runs: [], cuts: [], ends: [] } };
      const dialog = () => document.querySelector(%<selector>s);
      const inside = (box) => {
        const wide = Math.max(0, Math.min(box.right, innerWidth) - Math.max(box.left, 0));
        const tall = Math.max(0, Math.min(box.bottom, innerHeight) - Math.max(box.top, 0));
        return (wide * tall) / Math.max(1, box.width * box.height);
      };
      for (const [type, list] of [["transitionrun", "runs"], ["transitioncancel", "cuts"], ["transitionend", "ends"]]) {
        document.addEventListener(type, (event) => {
          if (event.target !== dialog()) return;
          if (!event.pseudoElement) entry[list].push([event.propertyName, event.elapsedTime]);
          if (event.pseudoElement === "::backdrop") entry.veil[list].push([event.propertyName, event.elapsedTime]);
        }, true);
      }
      const tick = () => {
        const node = dialog();
        if (node && node.open) {
          const box = node.getBoundingClientRect();
          entry.frames.push({ top: box.top, left: box.left, inside: inside(box),
                              backdrop: Number(getComputedStyle(node, "::backdrop").opacity) });
        }
        if (entry.frames.length < 900) requestAnimationFrame(tick);
      };
      requestAnimationFrame(tick);
      window.__drawerEntry = entry;
    })()
  JS

  # Proofs driven through the browser session.
  def initialize(session)
    @session = session
  end

  # The plain bottom sheet, opened by a press on its trigger and by Enter
  # with the trigger focused: the keyboard reaches the same entry.
  def enters_from_below
    url = "/previews/poetry/ui/drawer/default"
    with_motion do
      entered_from_outside(watch(url) { open_drawer }, "opened by a press")
      entered_from_outside(watch(url) { open_drawer(via: :keyboard) }, "opened by Enter")
    end
  end

  # The three other edges a drawer opens from.
  def enters_from_each_other_edge
    with_motion do
      %w[top_sheet left_edge right_edge].each do |example|
        entered_from_outside(watch("/previews/poetry/ui/drawer/#{example}") { open_drawer }, example)
      end
    end
  end

  # modal: false opens with show(), outside the top layer.
  def enters_without_the_top_layer
    with_motion { entered_from_outside(watch("/previews/poetry/ui/drawer/non_modal") { open_drawer }) }
  end

  # A sheet with snap points rests at its first point, 40% of the window
  # here: it gets there from under the window, and is never drawn above it.
  def enters_to_its_first_snap_point
    with_motion do
      entry = watch("/previews/poetry/ui/drawer/with_snap_points") { open_drawer }
      entered_from_outside(entry)
      rest = entry["frames"].last["top"]
      above = entry["frames"].map { |frame| frame["top"] }.min
      raise "it was drawn #{(rest - above).round}px above its first point on the way in" if above < rest - 0.5
      # A theme that floats the drawer rests it its inset higher.
      raise "it rests at #{rest.round}px of a #{window_height}px window, not at its first point" unless
        (rest - (window_height * 0.6)).abs < 10
    end
  end

  # overscroll: true changes what clips the drawer, not how it comes in.
  def enters_with_overscroll
    with_motion { entered_from_outside(watch("/previews/poetry/ui/drawer/overscroll") { open_drawer }) }
  end

  # open: true - nothing is pressed, the drawer opens as its controller connects.
  def enters_when_the_server_opens_it
    with_motion { entered_from_outside(watch("/previews/poetry/ui/drawer/opened_by_the_server")) }
  end

  # The backdrop comes and goes with its drawer: clear on the first frame
  # that draws it, never clearer than on the frame before on the way in,
  # full at rest, by one transition of its opacity that lasts as long as
  # the drawer's own; and on the way out one more, to its end. A drawer
  # the server opens brings its backdrop in the same way.
  def backdrop_fades_in_and_out_with_the_drawer
    with_motion do
      %w[default right_edge with_snap_points].each do |example|
        entry = watch("/previews/poetry/ui/drawer/#{example}") { open_drawer }
        backdrop_came_in(entry, example)

        @session.send_keys(:escape)
        backdrop_went_out(closed_since(entry), example)
      end
      backdrop_came_in(watch("/previews/poetry/ui/drawer/opened_by_the_server"), "opened by the server")
    end
  end

  # Under a swipe the backdrop is one less the swipe's progress, with no
  # transition of its own, as before. Let go short of half way, it comes
  # back to full with the drawer. Let go past half way, it goes on from
  # where the swipe left it to clear, over the exit's own length, and is
  # never drawn fuller again on the way.
  def backdrop_follows_a_swipe_and_fades_from_where_it_is_let_go
    with_motion do
      resting = watch("/previews/poetry/ui/drawer/default") { open_drawer }
      held = pulled(0.2, since: resting)
      pointer.up
      swipe_over
      backdrop_came_back(since(held.fetch("at")))

      held = pulled(0.7, since: watched)
      pointer.up
      gone = closed_since(held.fetch("at"))
      backdrop_never_above(gone, held["backdrop"])
      backdrop_went_out(gone, "after a swipe past half way")
    end
  end

  # The gate's outer sheet rests at half the window. Focus is moved in the
  # same breath as the press that opens it, when the sheet is still under
  # the window, and again part of the way up.
  def focus_on_the_way_in_is_judged_at_rest
    with_motion do
      focused_on_the_way_in("#outer-first", "0", "a control in the half that shows")
      focused_on_the_way_in("#outer-save", "1", "a control in the half under the window")
      focused_part_of_the_way_up
    end
  end

  # The gate's plain bottom sheet. Inside the outer sheet it read that
  # sheet's snap offset and stood that far under its place, out of the
  # window.
  def nested_sheet_stands_where_alone
    box = nested_stands_where_alone("plain")
    raise "it ends #{box[0] + box[3] - window_height}px under the window" if box[0] + box[3] > window_height
  end

  # The gate's panel on the right edge, which moves on the other axis: it
  # took the outer sheet's whole move down.
  def nested_edge_panel_stands_where_alone
    nested_stands_where_alone("edge")
  end

  # The gate's sheet with snap points [0.25, 1]: its own offset, a quarter
  # of the window showing, whatever the sheet around it rests at.
  def nested_sheet_rests_at_its_own_point
    top, = nested_stands_where_alone("snapped")
    point = snap_point("nested-snapped")
    raise "it says it rests at point #{point.inspect}" unless point == "0"
    raise "it rests at #{top}px of a #{window_height}px window, not with a quarter showing" unless
      (top - (window_height * 0.75)).abs < 10
  end

  private

  # Opens one of the gate's drawers alone, then its twin from inside the
  # outer sheet, and holds the twin to the same box and the outer sheet to
  # the place and the point it had. Under the rig's reduced motion, so
  # every box is read at rest. Returns the nested drawer's box.
  def nested_stands_where_alone(kind)
    visit("/dgate")
    alone = opened("alone-#{kind}")
    @session.send_keys(:escape)
    @session.assert_no_selector("#alone-#{kind} > #{DRAWER}[open]", visible: :all)

    outer = [opened("outer"), snap_point]
    nested = opened("nested-#{kind}")
    raise "inside the sheet it stands at #{place(nested)}; alone, at #{place(alone)}" unless nested == alone

    now = [box("outer"), snap_point]
    raise "the outer sheet went from #{place(outer[0])}, point #{outer[1]}, to #{place(now[0])}, point #{now[1]}" unless
      now == outer

    nested
  end

  # Presses a gate drawer's trigger, waits for it to be drawn at rest and
  # returns its box.
  def opened(id)
    @session.find("##{id} > #{OPENER}").click
    @session.assert_selector("##{id} > #{DRAWER}[data-open]:not([data-starting-style])", visible: :all)
    2.times { next_frame }
    box(id)
  end

  # A gate drawer's dialog as [top, left, width, height], in whole px.
  def box(id)
    @session.evaluate_script(<<~JS, "##{id} > #{DRAWER}")
      (({ top, left, width, height }) => [top, left, width, height].map(Math.round))(
        document.querySelector(arguments[0]).getBoundingClientRect())
    JS
  end

  # A box for a message.
  def place(box) = "top #{box[0]} left #{box[1]}, #{box[2]}x#{box[3]}"

  # Opens the outer sheet and focuses a control inside it at once, then
  # holds the sheet to the snap point it should rest at.
  def focused_on_the_way_in(control, point, what)
    visit("/dgate")
    @session.execute_script(<<~JS, "#outer > #{OPENER}", control)
      document.querySelector(arguments[0]).click();
      document.querySelector(arguments[1]).focus();
    JS
    focused = @session.evaluate_script("document.activeElement.matches(arguments[0])", control)
    raise "#{what} did not take focus" unless focused

    at = snap_point
    raise "#{what}, focused as the sheet opened, left it at point #{at.inspect}, not #{point}" unless at == point

    settle
    raise "#{what}: the sheet moved to point #{snap_point.inspect} after its entry" unless snap_point == point
  end

  # Focus that arrives once the starting style is off and the sheet is
  # moving. A machine too loaded to catch it moving proves nothing here,
  # and fails nothing.
  def focused_part_of_the_way_up
    visit("/dgate")
    @session.find("#outer > #{OPENER}").click
    @session.assert_no_selector("#outer > #{DRAWER}[data-starting-style]", visible: :all)
    @session.execute_script("document.querySelector(arguments[0]).focus()", "#outer-first")
    raise "a control in view at rest, focused part of the way up, raised the sheet to #{snap_point.inspect}" unless
      snap_point == "0"
  end

  # The snap point one of the gate's sheets says it rests at.
  def snap_point(id = "outer")
    @session.evaluate_script("document.querySelector(arguments[0]).getAttribute('data-snap-index')",
                             "##{id} > #{DRAWER}")
  end

  # Holds one watched entry to the designed one.
  def entered_from_outside(entry, what = "it")
    frames = entry["frames"]
    first = frames.first
    rest = frames.last
    raise "#{what}: #{percent(first["inside"])} of it was in the window on the first frame that drew it" unless
      first["inside"].zero?
    raise "#{what}: it rests with #{percent(rest["inside"])} of it in the window" unless rest["inside"] > 0.3

    one_whole_transition(entry, what)
    frames.each_cons(2) do |before, after|
      next if distance(after, rest) <= distance(before, rest) + 0.5

      raise "#{what}: it moved away from rest on the way in (#{distance(before, rest).round}px, then " \
            "#{distance(after, rest).round}px)"
    end
  end

  # One transition of the transform, as long as the drawer declares, and
  # none cut short: a drawer that starts at rest runs one toward its closed
  # place, cuts it and runs a short one back.
  def one_whole_transition(entry, what)
    runs, cuts, ends = entry.values_at("runs", "cuts", "ends")
    raise "#{what}: a transition was cut short (#{cuts.inspect})" unless cuts.empty?
    raise "#{what}: #{runs.size} transitions ran (#{runs.map(&:first).join(", ")}), not one of the transform" unless
      runs.map(&:first) == ["transform"]

    lasted = ends.find { |property, _| property == "transform" }&.last
    declared = @session.evaluate_script(<<~JS)
      Math.max(...getComputedStyle(document.querySelector(#{DRAWER.to_json})).transitionDuration.split(",").map(parseFloat))
    JS
    raise "#{what}: its transition lasted #{lasted}s of the #{declared}s it declares" unless
      lasted && (lasted - declared).abs < 0.001
  end

  # Visits a page with the watch in place from its first script, runs the
  # block (the press that opens the drawer, when one is needed), waits for
  # the entry to end and returns what was watched, at rest.
  def watch(url, selector: DRAWER)
    page = @session.driver.browser.page
    watching = page.command("Page.addScriptToEvaluateOnNewDocument",
                            source: format(WATCH_JS, selector: selector.to_json))
    visit(url)
    yield if block_given?
    settle
    @session.evaluate_script("window.__drawerEntry").tap do |entry|
      raise "no frame drew the drawer at #{url}" if entry["frames"].empty?
    end
  ensure
    page.command("Page.removeScriptToEvaluateOnNewDocument", identifier: watching["identifier"]) if watching
  end

  # Opens the page's first drawer by its trigger: a press, or Enter with
  # the trigger focused.
  def open_drawer(via: :press)
    trigger = @session.find(OPENER, match: :first)
    via == :keyboard ? trigger.send_keys(:enter) : trigger.click
  end

  # Waits for the starting style to leave, then for everything the page
  # was running to end, then for two frames, so the last frame watched is
  # the drawer at rest.
  def settle
    @session.assert_no_selector("#{DRAWER}[data-starting-style]", visible: :all)
    rested = 100.times.any? do
      @session.evaluate_script("document.getAnimations().length === 0") || (sleep(0.05) && false)
    end
    raise "the drawer's entry never ended" unless rested

    2.times { next_frame }
  end

  # Holds one watched entry's backdrop to the designed fade.
  def backdrop_came_in(entry, what)
    veil = entry["frames"].map { |frame| frame["backdrop"] }
    raise "#{what}: its backdrop was at #{veil.first.round(2)} of its opacity on the first frame that drew it" unless
      veil.first < 0.01
    raise "#{what}: its backdrop rests at #{veil.last.round(2)} of its opacity" unless veil.last > 0.995

    never_fuller(entry["frames"].reverse, "#{what}: on its way in, read backwards, the backdrop")
    one_whole_fade(entry, what)
  end

  # Holds what was watched of a drawer leaving to a backdrop that went
  # with it: never fuller than on the frame before, and its fade run to
  # its end. The last frame drawn is not asked how clear it was: a loaded
  # machine draws few, and the fade's own end says it got there.
  def backdrop_went_out(leaving, what)
    never_fuller(leaving["frames"], "#{what}: on its way out, the backdrop")
    one_whole_fade(leaving, what)
  end

  # A drawer let go after a short swipe: still open, its backdrop full
  # again, and on the way back never clearer than on the frame before.
  def backdrop_came_back(back)
    rest = back["frames"].last["backdrop"]
    raise "let go a fifth of the way down, the drawer closed" unless @session.evaluate_script(OPEN_JS)
    raise "let go a fifth of the way down, its backdrop came back to #{rest.round(2)}" unless rest > 0.995

    never_fuller(back["frames"].reverse, "on its way back from a short swipe, read backwards, the backdrop")
  end

  # A drawer let go past half way: no frame draws its backdrop fuller than
  # the swipe left it.
  def backdrop_never_above(leaving, held)
    fullest = leaving["frames"].map { |frame| frame["backdrop"] }.max
    return unless fullest && fullest > held + 0.01

    raise "let go past half way, its backdrop was drawn at #{fullest.round(2)}, fuller than the " \
          "#{held.round(2)} the swipe left it at"
  end

  # Frames in the order given, each no fuller than the one before it.
  def never_fuller(frames, what)
    frames.map { |frame| frame["backdrop"] }.each_cons(2) do |before, after|
      raise "#{what} went from #{before.round(3)} to #{after.round(3)}" if after > before + 0.005
    end
  end

  # One transition of the backdrop's opacity, never cut short, that lasted
  # as long as the transition of the drawer's transform it ran beside.
  def one_whole_fade(watched, what)
    runs, cuts, ends = watched.fetch("veil").values_at("runs", "cuts", "ends")
    ran = runs.map(&:first)
    raise "#{what}: its backdrop ran #{ran.size} transitions (#{ran.join(", ")}), not one of its opacity" unless
      ran == ["opacity"]
    raise "#{what}: its backdrop's fade was cut short (#{cuts.inspect})" unless cuts.empty?

    lasted = ends.find { |property, _| property == "opacity" }&.last
    beside = watched["ends"].find { |property, _| property == "transform" }&.last
    return if lasted && beside && (lasted - beside).abs < 0.001

    raise "#{what}: its backdrop's fade lasted #{lasted.inspect}s beside a drawer that moved for #{beside.inspect}s"
  end

  # Presses the drawer's handle, drags it down by a share of the drawer's
  # height and holds it there. The hold is a real one: the controller
  # forgets a move older than 80ms, so letting go after it is no flick,
  # and only how far the drawer was pulled decides what it does. Returns
  # what the page says of the swipe, with what it had watched when the
  # pointer came to rest, and holds the backdrop to the swipe's progress.
  def pulled(share, since:)
    left, top, tall = @session.evaluate_script(<<~JS, DRAWER)
      (() => {
        const drawer = document.querySelector(arguments[0]);
        const handle = drawer.querySelector('[data-slot="drawer-swipe-handle"]').getBoundingClientRect();
        return [handle.x + handle.width / 2, handle.y + handle.height / 2, drawer.offsetHeight];
      })()
    JS
    pointer.move(x: left, y: top)
    pointer.down
    1.upto(8) { |step| pointer.move(x: left, y: top + (tall * share * step / 8)) }
    sleep 0.2
    2.times { next_frame }

    held = @session.evaluate_script(<<~JS, DRAWER).merge("at" => watched)
      (() => {
        const drawer = document.querySelector(arguments[0]);
        return { swiping: drawer.hasAttribute("data-swiping"),
                 progress: Number(getComputedStyle(drawer).getPropertyValue("--drawer-swipe-progress")),
                 backdrop: Number(getComputedStyle(drawer, "::backdrop").opacity) };
      })()
    JS
    swipe_held(held, share, since(since))
  end

  # Holds a held swipe to what the drawer says of it: swiping, about as
  # far along as it was pulled, the backdrop one less that, and no
  # transition of the backdrop's run to get there.
  def swipe_held(held, share, pulling)
    progress, backdrop = held.values_at("progress", "backdrop")
    raise "pulled #{percent(share)} of its height, the drawer does not say it is swiping" unless held["swiping"]
    raise "pulled #{percent(share)} of its height, the swipe says it is #{percent(progress)} along" unless
      (progress - share).abs < 0.05
    raise "#{percent(progress)} along a swipe, its backdrop is at #{backdrop.round(2)}, not one less that" unless
      (backdrop - (1 - progress)).abs < 0.01
    raise "under a swipe its backdrop ran a transition (#{pulling["veil"]["runs"].inspect})" unless
      pulling["veil"]["runs"].empty?

    held
  end

  # Waits for a drawer let go to say its swipe is over, which it does on
  # the frame after the pointer leaves it, then for the page to come to
  # rest.
  def swipe_over
    over = 100.times.any? do
      @session.evaluate_script(<<~JS, DRAWER) || (sleep(0.05) && false)
        Number(getComputedStyle(document.querySelector(arguments[0])).getPropertyValue("--drawer-swipe-progress")) === 0
      JS
    end
    raise "let go a fifth of the way down, the drawer never said its swipe was over" unless over

    settle
  end

  # Waits for the drawer to close, and returns what the page watched since
  # an earlier reading of it.
  def closed_since(earlier)
    @session.assert_no_selector("#{DRAWER}[open]", visible: :all)
    2.times { next_frame }
    since(earlier)
  end

  # What the page has watched so far.
  def watched = @session.evaluate_script("window.__drawerEntry")

  # What the page has watched since an earlier reading of it.
  def since(earlier)
    now = watched
    later = %w[frames runs cuts ends].to_h { |list| [list, now[list].drop(earlier[list].size)] }
    later.merge("veil" => now["veil"].to_h { |list, events| [list, events.drop(earlier["veil"][list].size)] })
  end

  # The browser's pointer.
  def pointer = @session.driver.browser.page.mouse

  # Waits for the page's next frame.
  def next_frame
    @session.evaluate_async_script("requestAnimationFrame(() => arguments[0](true))")
  end

  # How far a watched frame is from another, in px.
  def distance(frame, other)
    (frame["top"] - other["top"]).abs + (frame["left"] - other["left"]).abs
  end

  # A fraction as a whole percentage, for a message.
  def percent(fraction) = "#{(fraction * 100).round}%"

  # The window's height, as the page has it.
  def window_height = @session.evaluate_script("innerHeight")

  # Runs the block with motion on, then puts back the reduced motion the
  # rig emulates for every other check.
  def with_motion
    emulate_motion("no-preference")
    yield
  ensure
    emulate_motion("reduce")
  end

  # Tells the browser what the person prefers; it holds across navigations.
  def emulate_motion(value)
    @session.driver.browser.page.command("Emulation.setEmulatedMedia",
                                         features: [{ "name" => "prefers-reduced-motion", "value" => value }])
  end

  # Visits a page and waits for Stimulus and for the network to go idle:
  # a press aimed before the stylesheet has landed misses.
  def visit(url)
    poetry_ui_visit_preview(@session, url)
    network = @session.driver.browser.network
    network.respond_to?(:wait_idle) ? network.wait_idle : network.wait_for_idle
  end
end
