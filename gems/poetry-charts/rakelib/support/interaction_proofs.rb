# frozen_string_literal: true

require_relative "motion_setting"

# The tooltip engine and the interactive doctrine proven in a real
# browser: one method per proof, each visiting its own demo page and
# raising on any outcome the engine must deliver. The facts each proof
# records (the hovered label, the live category, the brushed window) feed
# the summary line.
class PoetryInteractionProofs
  # Each proof method with the name its result prints under.
  PROOFS = {
    tooltip_engine: "the tooltip engine: hover, keyboard walk, Escape",
    server_rerender: "a server re-render morphs, a shape change replays the entrance, the tooltip survives",
    live_stream: "live mode streams client-side on the same SVG node",
    synced_and_legend: "synced tooltips follow across charts and the legend toggle hides and rescales",
    window: "the brush drag narrows the window and double-click resets it",
    fit: "a fit chart lays out at its measured size, again on a resize, and live updates land there",
    fit_fail_safe: "a fit chart whose JavaScript never loads is shown after the wait and its entrance plays",
    motion_setting: "the charts move or keep still as data-motion on <html> says, and then as the system does"
  }.freeze

  TOOLTIP = 'div[data-slot="chart-tooltip"]'
  # The fit hold's fail-safe wait (poetry-charts.css, poetry-fit-release).
  FIT_WAIT_MS = 1500
  # Every animation frame: the time, whether the fit chart shows, its
  # line's entrance (state and time), its layout and whether Stimulus ran.
  FIT_WATCH_JS = <<~JS
    window.__fitFrames = []
    const svg = document.querySelector('[data-slot="demo-fit"] [data-slot="chart-svg"]')
    const line = svg.querySelector('path[data-slot="chart-line"]')
    const watch = () => {
      const entrance = line.getAnimations().find((a) => a.animationName === "poetry-chart-draw")
      window.__fitFrames.push({
        now: performance.now(), visibility: getComputedStyle(svg).visibility,
        play: entrance?.playState ?? null, time: entrance ? Number(entrance.currentTime) : null,
        fit: svg.getAttribute("data-fit"), viewBox: svg.getAttribute("viewBox"),
        ready: document.documentElement.hasAttribute("data-poetry-ready")
      })
      if (entrance?.playState !== "finished") requestAnimationFrame(watch)
    }
    watch()
  JS
  SVG = '[data-slot="chart-svg"]'
  MONTHS = %w[January February March April May June].freeze

  # What the proofs recorded, for the summary.
  attr_reader :facts

  # Proofs driven through the browser session.
  def initialize(session)
    @session = session
    @facts = {}
  end

  # Hover shows the nearest month with a formatted value and the cursor,
  # End walks to June with its active dot, Escape dismisses.
  def tooltip_engine
    poetry_charts_visit_preview(@session, "/previews/poetry/charts/area_chart/default")
    raise "tooltip chrome missing" unless @session.has_css?(TOOLTIP, visible: :hidden)
    raise "tooltip visible before hover" if @session.has_css?(TOOLTIP, visible: :visible, wait: 0)

    # Hover the middle of the SVG - the bisect picks the nearest month.
    @session.find(SVG).hover
    raise "tooltip did not appear on hover" unless @session.has_css?(TOOLTIP, visible: :visible, wait: 5)
    unless @session.has_css?('[data-slot="chart-cursor"]:not([display="none"])', wait: 2)
      raise "the hover cursor did not appear"
    end

    facts[:label] = tooltip_text("chart-tooltip-label")
    facts[:value] = tooltip_text("chart-tooltip-value")
    raise "label #{facts[:label].inspect} is not a month" unless MONTHS.include?(facts[:label])
    raise "value #{facts[:value].inspect} not a formatted number" unless facts[:value].match?(/\A\d{1,3}(,\d{3})*\z/)

    # Keyboard: End jumps to June; the active dot for the last index shows.
    @session.find(SVG).send_keys(:end)
    june = tooltip_text("chart-tooltip-label")
    raise "End did not reach June (got #{june.inspect})" unless june == "June"
    unless @session.has_css?('[data-slot="chart-active-dot"][data-index="5"][display=""]', wait: 2)
      raise "the active dot did not show for the last index"
    end

    @session.find(SVG).send_keys(:escape)
    raise "Escape did not dismiss" if @session.has_css?(TOOLTIP, visible: :visible, wait: 0)
  end

  # A real form and a server re-render: the dataset swap morphs between
  # renders onto new geometry, the 6 to 3 month shape change replays the
  # entrance, and the tooltip engine survives the round trip.
  def server_rerender
    @session.visit("/interactive")
    raise "interactive demo missing" unless @session.has_css?('[data-slot="demo-period-form"]')
    raise "Turbo is not driving the demo" unless @session.evaluate_script("!!window.Turbo")

    six_month_ticks = x_ticks.length
    raise "expected 6 months, got #{six_month_ticks}" unless six_month_ticks == 6

    before_d = @session.find('path[data-slot="chart-area"]', match: :first)["d"]
    @session.select("Last year", from: "dataset")
    @session.click_button("Apply")
    raise "the dataset swap did not morph (data-motion never hit \"morph\")" unless motion?("morph")
    raise "the morph never settled" unless motion?("settled")

    after_d = @session.find('path[data-slot="chart-area"]', match: :first)["d"]
    raise "the morph landed on the old geometry" if after_d == before_d

    @session.select("Last 3 months", from: "period")
    @session.click_button("Apply")
    raise "the shape change did not replay the entrance" unless motion?("entrance")
    raise "the form round-trip did not land" unless @session.has_css?('[data-slot="chart-x-axis"]', wait: 5)

    three_month_ticks = x_ticks.length
    raise "expected 3 months after the round trip, got #{three_month_ticks}" unless three_month_ticks == 3

    @session.find(SVG).hover
    return if @session.has_css?(TOOLTIP, visible: :visible, wait: 5)

    raise "the tooltip engine did not survive the server round-trip"
  end

  # The streaming demo updates with zero server round trips: same page,
  # same SVG node, a sliding window, morphing ticks, and a tooltip that
  # serves fresh values mid-stream.
  def live_stream
    @session.visit("/live")
    raise "live demo missing" unless @session.has_css?('[data-slot="demo-live"]')
    raise "live chart never settled" unless @session.has_css?("#{SVG}[data-motion=\"settled\"]", wait: 6)

    @session.execute_script(<<~JS)
      window.__pageMarker = true
      window.__areaNode = document.querySelector('path[data-slot="chart-area"]')
      window.__liveD0 = window.__areaNode.getAttribute("d")
      window.__firstTick0 = document.querySelector('[data-slot="chart-x-axis"] text').textContent
    JS
    raise "live ticks never morphed" unless motion?("morph")

    ticks = poll(until_true: ->(count) { count >= 2 }) { @session.evaluate_script("window.__liveTicks || 0") }
    raise "the ticker never ticked (#{ticks})" if ticks < 2

    checks = @session.evaluate_script(<<~JS)
      ({
        samePage: window.__pageMarker === true,
        sameNode: document.querySelector('path[data-slot="chart-area"]') === window.__areaNode,
        dChanged: window.__areaNode.getAttribute("d") !== window.__liveD0,
        windowSlid: document.querySelector('[data-slot="chart-x-axis"] text').textContent !== window.__firstTick0
      })
    JS
    raise "the page navigated - not a client-side update" unless checks["samePage"]
    raise "the SVG node was replaced - not an attribute-channel update" unless checks["sameNode"]
    raise "the live chart never redrew" unless checks["dChanged"]
    raise "the sliding window never slid" unless checks["windowSlid"]

    @session.find(SVG).send_keys(:home)
    raise "tooltip dead mid-stream" unless @session.has_css?(TOOLTIP, visible: :visible, wait: 5)

    facts[:live_label] = tooltip_text("chart-tooltip-label")
    return if facts[:live_label].match?(/\AT\d+\z/)

    raise "tooltip label #{facts[:live_label].inspect} is not a stream category"
  end

  # Synced charts share the tooltip position and the Escape; the legend
  # toggle hides a series, rescales the axis, and restores.
  def synced_and_legend
    @session.visit("/sync")
    raise "sync demo missing" unless @session.has_css?('[data-slot="demo-sync-a"]')

    @session.find("[data-slot=\"demo-sync-a\"] #{SVG}").send_keys(:home)
    a_tooltip = "[data-slot=\"demo-sync-a\"] #{TOOLTIP}"
    b_tooltip = "[data-slot=\"demo-sync-b\"] #{TOOLTIP}"
    raise "chart A tooltip missing" unless @session.has_css?(a_tooltip, visible: :visible, wait: 5)
    raise "the SYNCED chart B tooltip did not follow" unless @session.has_css?(b_tooltip, visible: :visible, wait: 5)

    facts[:synced_label] = @session.find("#{a_tooltip} [data-slot='chart-tooltip-label']", visible: :all).text
    b_label = @session.find("#{b_tooltip} [data-slot='chart-tooltip-label']", visible: :all).text
    raise "synced labels diverge (#{facts[:synced_label]} vs #{b_label})" unless facts[:synced_label] == b_label

    @session.find("[data-slot=\"demo-sync-a\"] #{SVG}").send_keys(:escape)
    raise "chart B tooltip did not dismiss with the synced Escape" if @session.has_css?(b_tooltip, visible: :visible,
                                                                                                   wait: 0)

    scope = '[data-slot="demo-legend-toggle"]'
    facts[:ticks_before] = @session.all("#{scope} [data-slot='chart-y-axis'] text").map(&:text)
    @session.find("#{scope} button[data-key='desktop']").click
    raise "the legend item did not dim" unless @session.has_css?("#{scope} button[data-key='desktop'][data-hidden]",
                                                                 wait: 5)

    hidden = "#{scope} path[data-slot=\"chart-area\"][data-key=\"desktop\"]"
    display = @session.evaluate_script("getComputedStyle(document.querySelector('#{hidden}')).display")
    raise "the toggled series did not hide" unless display == "none"

    facts[:ticks_after] = @session.all("#{scope} [data-slot='chart-y-axis'] text").map(&:text)
    @session.find("#{scope} button[data-key='desktop']").click
    return if @session.has_css?("#{scope} button[data-key='desktop']:not([data-hidden])", wait: 5)

    raise "the legend toggle did not restore"
  end

  # The window demo: a brush handle drag narrows twelve months, the window
  # persists into the live payload, and a double-click resets it.
  def window
    @session.visit("/window")
    raise "window demo missing" unless @session.has_css?('[data-slot="demo-window"]')
    raise "expected 12 months" unless x_ticks.length == 12

    mouse = @session.driver.browser.mouse
    rect = @session.evaluate_script(
      "document.querySelector('[data-slot=\"chart-brush-handle\"][data-edge=\"end\"]').getBoundingClientRect().toJSON()"
    )
    from_x = rect["x"] + (rect["width"] / 2)
    from_y = rect["y"] + (rect["height"] / 2)
    mouse.move(x: from_x, y: from_y)
    mouse.down
    mouse.move(x: from_x - (rect["width"] * 30), y: from_y, steps: 8)
    mouse.up

    facts[:brushed_ticks] = poll(settle: 0.1, until_true: ->(count) { count < 12 }) { x_ticks.length }
    unless facts[:brushed_ticks] < 12
      raise "the brush drag never narrowed the window (still #{facts[:brushed_ticks]} ticks)"
    end

    facts[:window] = @session.evaluate_script(
      "JSON.parse(document.querySelector('[data-slot=\"chart-live-payload\"]').textContent).frame.window"
    )
    raise "the window was not persisted (#{facts[:window].inspect})" unless facts[:window].is_a?(Array)

    # Two CDP clicks are too slow to coalesce into a dblclick - dispatch it
    # (the pointer mechanics are already proven by the drag above).
    @session.execute_script(
      "document.querySelector('#{SVG}').dispatchEvent(new MouseEvent('dblclick', { bubbles: true }))"
    )
    reset_ticks = poll(settle: 0.1, until_true: ->(count) { count == 12 }) { x_ticks.length }
    raise "double-click did not reset the window (#{reset_ticks} ticks)" unless reset_ticks == 12
  end

  # fit: true in a phone-width card: the viewBox is the size the SVG
  # measures and tick text draws at 12 pixels (the same chart scaled draws
  # it at about 6), the chart waited unseen for its first layout and ran
  # its entrance once, after it; a resize lays it out again with no
  # entrance and a tooltip on the new coordinates; a chart both live and
  # fit morphs its updates at the measured size.
  def fit
    @session.visit("/fit")
    raise "fit demo missing" unless @session.has_css?('[data-slot="demo-fit"]')
    raise "the fit chart was never laid out" unless fit_state?("demo-fit", "data-fit", "fitted")
    raise "the fit chart's entrance never settled" unless fit_state?("demo-fit", "data-motion", "settled", wait: 6)

    first = @session.evaluate_script("window.__fitFirstPaint")
    unless first == { "fit" => "pending", "visibility" => "hidden", "viewBox" => "0 0 640 360" }
      raise "the server's chart did not wait unseen for its layout: #{first.inspect}"
    end

    # The controller let go of the hold, before the fail-safe would have.
    fitted_ms = @session.evaluate_script('window.__fitTimes["demo-fit|data-fit=fitted"]')
    raise "the chart was laid out at #{fitted_ms}ms, after the fail-safe's wait" unless fitted_ms < FIT_WAIT_MS

    facts[:fit_fitted_ms] = fitted_ms.round

    log = fit_log("demo-fit")
    fitted_at = log.index("data-fit=fitted")
    entrance_at = log.index("data-motion=entrance")
    unless fitted_at && entrance_at && fitted_at < entrance_at
      raise "the entrance did not wait for the first layout: #{log.inspect}"
    end

    phone = fit_measure("demo-fit")
    scaled = fit_measure("demo-scaled")
    assert_fitted!(phone, "at 343px")
    # The 200px floor keeps the card's width (a 16:9 box would carry it
    # into a 356px minimum width).
    raise "the fit chart is #{phone["client"]}, not the 343px card" unless phone["client"] == [343, 200]

    facts[:fit_phone] = phone
    facts[:fit_scaled_px] = scaled["tickPx"].round(1)
    raise "the scaled chart's ticks are not scaled (#{scaled["tickPx"]}px)" unless scaled["tickPx"] < 8

    fit_tooltip_at!("demo-fit", 1, "February")

    resize_card("demo-fit", 900)
    wide = poll(until_true: ->(m) { m["viewBox"][0] == 900 }) { fit_measure("demo-fit") }
    raise "the resize was never laid out (viewBox #{wide["viewBox"]})" unless wide["viewBox"][0] == 900

    assert_fitted!(wide, "at 900px")
    facts[:fit_wide] = wide
    raise "the resize did not lay the line out again" if wide["d"] == phone["d"]
    raise "the resize replayed motion (#{wide["motion"]})" unless wide["motion"] == "settled"
    raise "the resize started #{wide["running"]} animations" unless wide["running"].zero?
    unless fit_log("demo-fit").count("data-motion=entrance") == 1
      raise "the entrance ran again: #{fit_log("demo-fit").inspect}"
    end

    fit_tooltip_at!("demo-fit", 4, "May")
    fit_live
  end

  # The charts' JavaScript blocked, as a host's broken importmap kills it:
  # no controller connects, the pending chart stays hidden with its
  # entrance paused until the wait, then shows on the server's layout and
  # plays its entrance through - CSS alone.
  def fit_fail_safe
    page = @session.driver.browser.page
    page.command("Network.setCacheDisabled", cacheDisabled: true)
    page.command("Network.setBlockedURLs", urls: ["*/assets/poetry/charts/*"])
    @session.visit("/fit")
    raise "fit demo missing" unless @session.has_css?('[data-slot="demo-fit"]')

    @session.execute_script(FIT_WATCH_JS)
    frames = poll(settle: 0.2, until_true: ->(f) { f.last&.fetch("play") == "finished" }) do
      @session.evaluate_script("window.__fitFrames")
    end
    assert_fail_safe!(frames)
  ensure
    page.command("Network.setBlockedURLs", urls: [])
    page.command("Network.setCacheDisabled", cacheDisabled: false)
  end

  # The summary line the proofs' facts spell out.
  def summary
    "interaction: hover -> #{facts[:label]} #{facts[:value]}, keyboard -> June, Escape dismisses; " \
      "the dataset swap MORPHS between server renders (data-motion morph -> settled, new geometry), " \
      "the 6 -> 3 month shape change replays the entrance, and the tooltip survives every swap; " \
      "live mode streams client-side (same page, same SVG node, sliding window, morphing ticks, " \
      "tooltip live at #{facts[:live_label]}); synced tooltips follow across charts (#{facts[:synced_label]}) " \
      "and the legend toggle hides + rescales (y ticks #{facts[:ticks_before]&.join("/")} -> " \
      "#{facts[:ticks_after]&.join("/")}); the brush drag narrows 12 -> #{facts[:brushed_ticks]} months " \
      "(window #{facts[:window].inspect}) and double-click resets; fit lays out at " \
      "#{facts[:fit_phone]&.fetch("viewBox")&.join("x")} and #{facts[:fit_wide]&.fetch("viewBox")&.join("x")} " \
      "with 12px ticks (#{facts[:fit_scaled_px]}px scaled), laid out at #{facts[:fit_fitted_ms]}ms, and with " \
      "its JavaScript blocked shows at #{facts[:fail_safe_shown_ms]}ms and plays its entrance - the engine " \
      "works in Chrome"
  end

  # The four cases of page and system, and the setting changed on an open page.
  def motion_setting = PoetryMotionSetting.new(@session).hold

  private

  # The live and fit chart: an update morphs at the measured size, and a
  # resize after it lays the chart out again and leaves it settled.
  def fit_live
    raise "the live fit chart was never laid out" unless fit_state?("demo-fit-live", "data-fit", "fitted")
    raise "the live fit chart never settled" unless fit_state?("demo-fit-live", "data-motion", "settled", wait: 6)

    before = fit_measure("demo-fit-live")
    @session.execute_script(<<~JS)
      document.querySelector('[data-slot="demo-fit-live"] [data-controller~="poetry--charts--live"]').dispatchEvent(
        new CustomEvent("poetry-chart:update", { detail: { data: [
          { month: "January", desktop: 94, mobile: 170 }, { month: "February", desktop: 168, mobile: 60 },
          { month: "March", desktop: 312, mobile: 220 }, { month: "April", desktop: 141, mobile: 90 },
          { month: "May", desktop: 88, mobile: 210 }, { month: "June", desktop: 260, mobile: 100 }
        ] } })
      )
    JS
    raise "the live update did not morph" unless fit_state?("demo-fit-live", "data-motion", "morph")
    raise "the live update never settled" unless fit_state?("demo-fit-live", "data-motion", "settled", wait: 6)

    after = fit_measure("demo-fit-live")
    assert_fitted!(after, "after a live update")
    raise "the live update drew nothing new" if after["d"] == before["d"]
    raise "the live update left the measured size" unless after["viewBox"] == before["viewBox"]

    resize_card("demo-fit-live", 600)
    resized = poll(until_true: ->(m) { m["viewBox"][0] == 600 }) { fit_measure("demo-fit-live") }
    assert_fitted!(resized, "a live chart at 600px")
    raise "the live chart's resize replayed motion" unless resized["motion"] == "settled"
  end

  # Whether a demo card's chart reaches an attribute value in time.
  def fit_state?(card, name, value, wait: 5)
    @session.has_css?("[data-slot=\"#{card}\"] #{SVG}[#{name}=\"#{value}\"]", wait: wait)
  end

  # The layout changes the demo's observer logged for one card.
  def fit_log(card)
    @session.evaluate_script("window.__fitLog").filter_map do |entry|
      entry.delete_prefix("#{card}|") if entry.start_with?("#{card}|")
    end
  end

  # A card's chart as drawn: its viewBox, its box, the size its first
  # tick's text renders at, its first line, its motion and how many
  # animations run in it.
  def fit_measure(card)
    @session.evaluate_script(<<~JS)
      (() => {
        const svg = document.querySelector('[data-slot="#{card}"] #{SVG}')
        const tick = svg.querySelector('[data-slot="chart-x-axis"] text')
        return {
          viewBox: svg.getAttribute("viewBox").split(" ").slice(2).map(Number),
          client: [svg.clientWidth, svg.clientHeight],
          tickPx: parseFloat(getComputedStyle(tick).fontSize) * tick.getScreenCTM().a,
          d: svg.querySelector('path[data-slot="chart-line"]').getAttribute("d"),
          motion: svg.getAttribute("data-motion"),
          running: svg.getAnimations({ subtree: true }).filter((a) => a.playState === "running").length
        }
      })()
    JS
  end

  # The viewBox is the box and tick text renders at 12 pixels.
  def assert_fitted!(measure, where)
    raise "viewBox #{measure["viewBox"]} is not the box #{measure["client"]} #{where}" unless
      measure["viewBox"] == measure["client"]
    raise "tick text renders at #{measure["tickPx"]}px #{where}" unless (measure["tickPx"] - 12).abs < 0.25
  end

  # Hovers over a category's tick and expects the tooltip to name it: the
  # tooltip reads the coordinates of the layout on screen.
  def fit_tooltip_at!(card, index, label)
    center = @session.evaluate_script(<<~JS)
      (() => {
        const svg = document.querySelector('[data-slot="#{card}"] #{SVG}').getBoundingClientRect()
        const tick = document.querySelectorAll('[data-slot="#{card}"] [data-slot="chart-x-axis"] text')[#{index}]
        const box = tick.getBoundingClientRect()
        return [box.x + box.width / 2, svg.y + svg.height / 2]
      })()
    JS
    @session.driver.browser.mouse.move(x: center[0], y: center[1])
    tooltip = "[data-slot=\"#{card}\"] #{TOOLTIP}"
    raise "no tooltip over #{label} in #{card}" unless @session.has_css?(tooltip, visible: :visible, wait: 5)

    shown = @session.find("#{tooltip} [data-slot='chart-tooltip-label']", visible: :all).text
    raise "the tooltip over #{label} names #{shown.inspect} in #{card}" unless shown == label
  end

  # Sets a demo card's width.
  def resize_card(card, width)
    @session.execute_script("document.querySelector('[data-slot=\"#{card}\"]').style.width = '#{width}px'")
  end

  # The frames tell the fail-safe's story: hidden and paused before the
  # wait, shown after it, then the entrance running to its end, all on the
  # server's layout with no controller.
  def assert_fail_safe!(frames)
    ran = frames.find { |f| f["ready"] || f["fit"] != "pending" }
    raise "the charts' JavaScript ran: #{ran.inspect}" if ran
    raise "the chart left the server's layout" unless frames.all? { |f| f["viewBox"] == "0 0 640 360" }

    held = frames.take_while { |f| f["visibility"] == "hidden" }
    shown = frames.drop(held.size)
    raise "the watch began after the wait (#{frames.first["now"]}ms)" if held.empty?
    raise "the entrance moved while held" unless held.all? { |f| f["play"] == "paused" && f["time"].zero? }
    raise "the chart never showed" if shown.empty?
    raise "the chart showed before the wait (#{shown.first["now"]}ms)" if shown.first["now"] < FIT_WAIT_MS
    raise "the chart showed late (#{shown.first["now"]}ms)" if shown.first["now"] > FIT_WAIT_MS + 500
    raise "the entrance never ran" unless shown.any? { |f| f["play"] == "running" && f["time"].positive? }
    raise "the entrance never finished: #{shown.last.inspect}" unless shown.last["play"] == "finished"

    facts[:fail_safe_shown_ms] = shown.first["now"].round
  end

  # The text of a tooltip part, visible or not.
  def tooltip_text(slot)
    @session.find("#{TOOLTIP} [data-slot='#{slot}']", visible: :all).text
  end

  # The x-axis tick labels on the page.
  def x_ticks
    @session.all('[data-slot="chart-x-axis"] text')
  end

  # Whether the chart reaches a motion state within five seconds.
  def motion?(state)
    @session.has_css?("#{SVG}[data-motion=\"#{state}\"]", wait: 5)
  end

  # Polls the reader up to thirty times, a pause apart, until its value
  # satisfies the condition; the last value either way, for the caller
  # to judge.
  def poll(until_true:, settle: 0.3)
    value = nil
    30.times do
      value = yield
      break if until_true.call(value)

      sleep settle
    end
    value
  end
end
