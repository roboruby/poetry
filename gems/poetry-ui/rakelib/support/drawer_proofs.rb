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
    appears_at_once_in_the_rig: "under reduced motion as the browser tasks see it, with the preview layout's " \
                                "override in place, a drawer is at rest as soon as it is drawn in the window",
    honours_reduced_motion_in_an_app: "under reduced motion with that override deleted, as in an app, a drawer " \
                                      "still does not travel: bottom, edge and snap points are at rest as soon " \
                                      "as they are drawn, run no transition and close in the same breath as Escape",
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
  OPENER = '[data-action*="drawer#open"]'

  # Deletes the preview layout's reduced-motion rule from the page and
  # answers how many rules it deleted. The rule switches every transition
  # and animation off for the browser tasks' pictures. An app has no such
  # rule, and with it in place nothing can tell a drawer that honours the
  # preference from one that does not.
  UNRIG_JS = <<~JS
    (() => {
      let deleted = 0;
      for (const sheet of document.styleSheets) {
        let rules;
        try { rules = sheet.cssRules; } catch (error) { continue; }
        for (let index = rules.length - 1; index >= 0; index -= 1) {
          const rule = rules[index];
          if (rule instanceof CSSMediaRule && /prefers-reduced-motion/.test(rule.conditionText) &&
              /transition:\\s*none\\s*!important/.test(rule.cssText)) { sheet.deleteRule(index); deleted += 1; }
        }
      }
      return deleted;
    })()
  JS

  # What a page runs before any script of its own, so a drawer that opens
  # as the page arrives is watched from its first frame: the transitions
  # the drawer's dialog runs, cuts short and ends, and on every frame that
  # draws it where it is and how much of it is inside the window.
  WATCH_JS = <<~JS
    (() => {
      const entry = { frames: [], runs: [], cuts: [], ends: [] };
      const dialog = () => document.querySelector(%<selector>s);
      const inside = (box) => {
        const wide = Math.max(0, Math.min(box.right, innerWidth) - Math.max(box.left, 0));
        const tall = Math.max(0, Math.min(box.bottom, innerHeight) - Math.max(box.top, 0));
        return (wide * tall) / Math.max(1, box.width * box.height);
      };
      for (const [type, list] of [["transitionrun", entry.runs], ["transitioncancel", entry.cuts],
                                  ["transitionend", entry.ends]]) {
        document.addEventListener(type, (event) => {
          if (event.target === dialog() && !event.pseudoElement) list.push([event.propertyName, event.elapsedTime]);
        }, true);
      }
      const tick = () => {
        const node = dialog();
        if (node && node.open) {
          const box = node.getBoundingClientRect();
          entry.frames.push({ top: box.top, left: box.left, inside: inside(box),
                              starting: node.hasAttribute("data-starting-style") });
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

  # The rig's own state: reduced motion, where the preview layout switches
  # every transition off. The drawer wears its starting style for its first
  # frames, out of the window, and is at rest on the first frame without it.
  # This holds whatever the drawer's own styles say, which is why the next
  # proof exists.
  def appears_at_once_in_the_rig
    raise "the rig is not emulating reduced motion" unless reduced_motion?

    at_rest_at_once(watch("/previews/poetry/ui/drawer/default", ends: false) { open_and_wait_out_the_start })
  end

  # Reduced motion as an app has it: the preference, and nothing but the
  # drawer's own styles to honour it. On the way in the drawer is at rest
  # on the first frame without its starting style; on the way out it is
  # closed by the time Escape has been sent, where a drawer that still
  # travelled would be held open through 400ms of exit.
  def honours_reduced_motion_in_an_app
    raise "the rig is not emulating reduced motion" unless reduced_motion?

    %w[default right_edge with_snap_points].each do |example|
      entry = watch("/previews/poetry/ui/drawer/#{example}", ends: false) do
        deleted = @session.evaluate_script(UNRIG_JS)
        raise "#{deleted} rules deleted, not the layout's one: this would prove nothing" unless deleted == 1

        open_and_wait_out_the_start
      end
      at_rest_at_once(entry, example)

      @session.send_keys(:escape)
      still = @session.evaluate_script("document.querySelector(arguments[0]).open", DRAWER)
      ran = @session.evaluate_script("window.__drawerEntry").values_at("runs", "cuts", "ends").flatten(1)
      raise "#{example}: still open once Escape was sent, held through an exit" if still
      raise "#{example}: a transition ran on the way out: #{ran.inspect}" unless ran.empty?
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

  # Presses the page's first drawer trigger and waits until the drawer has
  # shed its starting style and three more frames have been drawn.
  def open_and_wait_out_the_start
    open_drawer
    @session.assert_no_selector("#{DRAWER}[data-starting-style]", visible: :all)
    3.times { next_frame }
  end

  # Holds one watched opening to no motion at all: no transition ran, and
  # every frame drawn without the starting style has the drawer where it
  # rests, in the window.
  def at_rest_at_once(entry, what = "it")
    ran = entry.values_at("runs", "cuts", "ends").flatten(1)
    raise "#{what}: a transition ran under reduced motion: #{ran.inspect}" unless ran.empty?

    drawn = entry["frames"].reject { |frame| frame["starting"] }
    raise "#{what}: no frame drew it without its starting style" if drawn.empty?

    rest = drawn.last
    moved = drawn.find { |frame| distance(frame, rest) > 0.5 }
    raise "#{what}: it was drawn #{distance(moved, rest).round}px from rest after its starting frames" if moved
    raise "#{what}: it rests with #{percent(rest["inside"])} of it in the window" unless rest["inside"] > 0.3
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
  def watch(url, selector: DRAWER, ends: true)
    page = @session.driver.browser.page
    watching = page.command("Page.addScriptToEvaluateOnNewDocument",
                            source: format(WATCH_JS, selector: selector.to_json))
    visit(url)
    yield if block_given?
    settle if ends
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

  # Whether the page sees a request for reduced motion.
  def reduced_motion?
    @session.evaluate_script("matchMedia('(prefers-reduced-motion: reduce)').matches")
  end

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
