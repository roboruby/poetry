# frozen_string_literal: true

# Whether motion is reduced on a page is asked of data-motion on <html>
# first ("reduce" or "full"), an app's own setting, and then of the
# system's preference. Here the charts are held to it in a real browser,
# in the four cases of page and system: an entrance the stylesheet draws,
# one a script draws, a chart that waits for its first layout, and a live
# update; and the setting changed while a page is open.
#
# A page is watched from before its first script: which entrance keyframes
# started, and which states the charts said they were in. The judgement
# reads those, never a clock.
class PoetryMotionSetting
  # Each case: the system's preference, what <html> says, and whether the
  # charts have to be still.
  CASES = {
    "the system asks for less" => ["reduce", nil, true],
    "nobody asks for less" => ["no-preference", nil, false],
    'the page says data-motion="reduce"' => ["no-preference", "reduce", true],
    'the page says data-motion="full" and the system asks for less' => ["reduce", "full", false]
  }.freeze

  # The pages whose charts enter as they arrive, and the keyframes each
  # starts: none where a script draws the entrance.
  ENTRANCES = {
    "/previews/poetry/charts/area_chart/default" => "poetry-chart-reveal",
    "/previews/poetry/charts/line_chart/default" => "poetry-chart-draw",
    "/previews/poetry/charts/bar_chart/default" => "poetry-chart-grow-y",
    "/previews/poetry/charts/pie_chart/donut" => nil,
    "/fit" => "poetry-chart-draw"
  }.freeze

  SVG = '[data-slot="chart-svg"]'

  # Says data-motion on <html> as soon as there is one, and keeps what the
  # charts start and say from then on.
  def self.watch_js(setting)
    <<~JS
      (() => {
        const setting = #{setting.to_json}
        const watch = (window.__chartMotion = { started: [], said: [] })
        document.addEventListener("animationstart", (event) => {
          if (event.animationName.startsWith("poetry-chart")) watch.started.push(event.animationName)
        }, true)
        const parsing = new MutationObserver(() => {
          if (!document.documentElement) return
          if (setting) document.documentElement.setAttribute("data-motion", setting)
          parsing.disconnect()
        })
        parsing.observe(document, { childList: true })
        new MutationObserver((records) => {
          for (const { target } of records) {
            if (target.matches('[data-slot="chart-svg"]')) watch.said.push(target.getAttribute("data-motion"))
          }
        }).observe(document, { subtree: true, attributes: true, attributeFilter: ["data-motion"] })
      })()
    JS
  end

  # Held through the browser session.
  def initialize(session)
    @session = session
  end

  # Raises with every case a chart got wrong.
  def hold
    complaints = CASES.flat_map do |label, (system, setting, still)|
      found = ENTRANCES.flat_map { |url, keyframes| entrance(url, keyframes, system, setting, still) }
      found.concat(live_update(system, setting, still))
      found.map { |complaint| "where #{label}, #{complaint}" }
    end
    complaints.concat(changed_while_open)
    raise complaints.join("; ") unless complaints.empty?
  ensure
    prefer("no-preference")
  end

  private

  # What was wrong with the way one page's charts came in.
  def entrance(url, keyframes, system, setting, still)
    arrive(url, system, setting)
    settled!(url)
    watch = kept
    return moved(url, watch) if still

    complaints = []
    complaints << "#{url} never said it was entering" unless watch["said"].include?("entrance")
    complaints << "#{url} never started #{keyframes}" if keyframes && !watch["started"].include?(keyframes)
    complaints
  end

  # What moved on a page that had to be still.
  def moved(url, watch)
    seen = (watch["started"] + (watch["said"] - ["settled"])).uniq
    seen.empty? ? [] : ["#{url} moved (#{seen.join(", ")})"]
  end

  # What was wrong with a live chart's update, which a script tweens.
  def live_update(system, setting, still)
    arrive("/fit", system, setting)
    settled!("/fit")
    said = update
    return [] if said.include?("morph") != still

    ["a live update #{still ? "moved" : "did not move"}"]
  end

  # The setting changed on an open page: an entrance under way ends where
  # it was going, and the next update is as the page says by then.
  def changed_while_open
    complaints = []
    arrive("/previews/poetry/charts/area_chart/default", "no-preference", nil)
    wait("the area chart never started its entrance") { kept["started"].any? }
    say("reduce")
    left = @session.evaluate_script("document.querySelector('#{SVG}').getAnimations({ subtree: true }).length")
    complaints << "an entrance under way went on (#{left} animations) once the page said reduce" if left.positive?

    arrive("/fit", "no-preference", nil)
    settled!("/fit")
    say("reduce")
    complaints << "a live update moved once the page said reduce" if update.include?("morph")
    say(nil)
    complaints << "a live update did not move once the page said nothing again" unless update.include?("morph")
    complaints
  end

  # Hands the live chart new rows and returns the states it said.
  def update
    @rows = @rows == 120 ? 260 : 120
    @session.execute_script(<<~JS, @rows)
      window.__chartMotion.said = []
      const rows = ["January", "February", "March", "April", "May", "June"].map((month, index) => (
        { month, desktop: arguments[0] - index * 9, mobile: 60 + index * 11 }
      ))
      document.querySelector('[data-slot="demo-fit-live"] [data-controller~="poetry--charts--live"]')
        .dispatchEvent(new CustomEvent("poetry-chart:update", { detail: { data: rows } }))
    JS
    wait("a live update never settled") { kept["said"].include?("settled") }
    kept["said"]
  end

  # Visits a page in one case, watched from before its first script.
  def arrive(url, system, setting)
    prefer(system)
    page = @session.driver.browser.page
    watching = page.command("Page.addScriptToEvaluateOnNewDocument", source: self.class.watch_js(setting))
    @session.visit(url)
    raise "#{url} never became ready" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    said = @session.evaluate_script("document.documentElement.getAttribute('data-motion')")
    raise "#{url} says data-motion=#{said.inspect}, not #{setting.inspect}" unless said == setting
  ensure
    page.command("Page.removeScriptToEvaluateOnNewDocument", identifier: watching["identifier"]) if watching
  end

  # Waits for every animated chart on the page to say it has settled.
  def settled!(url)
    wait("#{url} never settled") do
      @session.evaluate_script(<<~JS)
        [...document.querySelectorAll('#{SVG}[data-animate]')].every((svg) => svg.dataset.motion === "settled")
      JS
    end
  end

  # What the page kept.
  def kept = @session.evaluate_script("window.__chartMotion")

  # Says data-motion on an open page, or nothing.
  def say(setting)
    @session.execute_script(<<~JS, setting)
      if (arguments[0]) document.documentElement.setAttribute("data-motion", arguments[0])
      else document.documentElement.removeAttribute("data-motion")
    JS
  end

  # Waits for the block to hold; the clock only gives up on a page that did nothing.
  def wait(what, seconds: 10)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    until yield
      raise what if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.05
    end
  end

  # Tells the browser what the system asks for; it holds across visits.
  def prefer(system)
    @session.driver.browser.page.command("Emulation.setEmulatedMedia",
                                         features: [{ "name" => "prefers-reduced-motion", "value" => system }])
  end
end
