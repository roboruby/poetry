# frozen_string_literal: true

# The real-browser layer, ported from poetry-ui: rake test:accessibility
# runs axe (wcag2a + wcag2aa) against every charts preview example in
# headless Chrome; rake test:visual screenshots the same corpus against
# committed baselines. Neither joins the default gate - they need Chrome.
# The corpus is the preview classes directly (the registry roster takes
# over when the charts registry lands).

POETRY_BROWSER_VIEWPORT = [1024, 768].freeze
POETRY_AXE_RULESETS = %w[wcag2a wcag2aa].freeze

# Preview examples with known, reviewed axe violations - the ONLY skip
# mechanism (no silent skips). A key that stops producing violations fails
# the run so this list can't go stale.
POETRY_AXE_SKIPS = {}.freeze

def poetry_charts_dummy_assets_dir
  Poetry::Charts.root.join("test/dummy/public/assets")
end

# [component, example, url] for every example of every charts preview.
def poetry_charts_preview_pages
  previews = ViewComponent::Preview.descendants
                                   .select { |preview| preview.name&.start_with?("Poetry::Charts::") }
                                   .sort_by(&:name)
  abort "no charts preview classes loaded" if previews.empty?

  previews.flat_map do |preview|
    key = preview.preview_name
    component = key.split("/").last
    preview.examples.sort.map { |example| [component, example, "/previews/#{key}/#{example}"] }
  end
end

def poetry_charts_browser_session(reduced_motion: false)
  require "capybara/cuprite"
  require_relative "../../../tools/visual/running"

  Capybara.register_driver(:poetry_cuprite) do |app|
    Capybara::Cuprite::Driver.new(app, window_size: POETRY_BROWSER_VIEWPORT,
                                       headless: true, timeout: 30, process_timeout: 30)
  end
  Capybara.server = :puma, { Silent: true }
  session = Capybara::Session.new(:poetry_cuprite, Rails.application)

  # The visual + axe passes emulate prefers-reduced-motion: reduce (CDP,
  # persists across navigations): deterministic screenshots regardless of
  # entrance animation, AND a standing proof that reduced-motion users get
  # the untouched chart - the motion-tier baselines must match the
  # pre-motion recordings. The interaction task keeps real motion.
  # Nothing in the preview layout stills a page under the preference: the
  # charts' own stylesheet and Poetry's rule do, and a walk that reads a
  # page looks for what still moves (poetry_charts_still), from a watch
  # that keeps what each page starts from its first script.
  if reduced_motion
    session.driver.browser.page.command(
      "Emulation.setEmulatedMedia",
      features: [{ "name" => "prefers-reduced-motion", "value" => "reduce" }]
    )
    session.driver.browser.page.command("Page.addScriptToEvaluateOnNewDocument", source: Visual::Running::WATCH_JS)
  end
  session
end

# Stills the page the session is on, as the layout's own rule did until
# December 2026: every animation and transition a stylesheet still runs is
# cancelled, so a picture does not depend on when it was taken. Answers
# what moved since the page was last asked and is not of a kind that stays
# under reduced motion, one line each: what a walk fails on.
def poetry_charts_still(session)
  Visual::Running.unexpected(session.evaluate_script(Visual::Running::STILL_JS))
end

# Visit a preview page and wait for readiness (stamped inline while the
# chrome is static; flips to the Stimulus-booted flag when controllers land).
def poetry_charts_visit_preview(session, url)
  session.visit(url)
  raise "HTTP #{session.status_code} at #{url}" unless session.status_code == 200
  raise "preview never became ready at #{url}" unless session.has_css?("html[data-poetry-ready]", wait: 10)
end

# What a page runs before any script of its own: a list of everything the
# Content Security Policy refuses, each with its directive, the element it
# was about and the part that element belongs to.
POETRY_REFUSALS_JS = <<~JS
  window.__poetryRefusals = [];
  document.addEventListener("securitypolicyviolation", (event) => {
    const element = event.target instanceof Element ? event.target : null;
    const part = element && element.closest("[data-slot]");
    window.__poetryRefusals.push([
      event.effectiveDirective,
      element ? element.tagName.toLowerCase() : "document",
      part ? part.getAttribute("data-slot") : "-"
    ].join(" "));
  });
JS

# What the policy refused on the page the session is on. A page the policy
# never reached, or one the listener never ran on, is a walk that checked
# nothing, and stops the run.
def poetry_charts_refusals(session, url)
  policy = session.response_headers.find { |name, _value| name.casecmp?("content-security-policy") }&.last.to_s
  unless policy.include?("style-src-attr")
    abort "no Content Security Policy with style-src-attr at #{url} - the walk would pass on anything"
  end

  refusals = session.evaluate_script("window.__poetryRefusals")
  abort "the refusal listener never ran at #{url}" unless refusals.is_a?(Array)

  refusals
end

namespace :browser do
  desc "Generate the static assets the component_preview layout serves (compiled Tailwind + " \
       "the charts controllers + importmap) into test/dummy/public/assets"
  task :assets do
    poetry_charts_boot!
    require "fileutils"
    require "json"

    dir = poetry_charts_dummy_assets_dir
    FileUtils.mkdir_p(dir)

    # (a) The real stylesheet: the exact css:verify_compiled build.
    File.write(dir.join("poetry.css"), poetry_charts_compile_tailwind(extra_sources: poetry_charts_preview_sources))

    # (b) The controllers, verbatim, plus the Stimulus dist the gem
    # develops against.
    js_src = Poetry::Charts.root.join("app/javascript/poetry/charts")
    js_dest = dir.join("poetry/charts")
    FileUtils.rm_rf(js_dest)
    FileUtils.mkdir_p(js_dest.dirname)
    FileUtils.cp_r(js_src, js_dest)

    stimulus = Poetry::Charts.root.join("node_modules/@hotwired/stimulus/dist/stimulus.js")
    abort "missing #{stimulus} - run npm install in poetry-charts" unless stimulus.exist?
    FileUtils.cp(stimulus, dir.join("stimulus.js"))

    # Turbo drives the /interactive morph demo: the form submit
    # becomes a same-context body swap, so the motion registry survives.
    turbo = Poetry::Charts.root.join("node_modules/@hotwired/turbo/dist/turbo.es2017-esm.js")
    abort "missing #{turbo} - run npm install in poetry-charts" unless turbo.exist?
    FileUtils.cp(turbo, dir.join("turbo.js"))

    # (c) The importmap resolving the bare specifiers to the copied files.
    imports = {
      "@hotwired/stimulus" => "/assets/stimulus.js",
      "@hotwired/turbo" => "/assets/turbo.js",
      "@poetry/charts" => "/assets/poetry/charts/index.js"
    }
    Dir.glob("**/*.js", base: js_dest).sort.each do |rel|
      next if rel == "index.js"

      imports["@poetry/charts/#{rel.delete_suffix(".js")}"] = "/assets/poetry/charts/#{rel}"
    end
    File.write(dir.join("importmap.json"), JSON.pretty_generate({ "imports" => imports }))

    puts "browser assets generated in #{dir}"
  end
end

def poetry_charts_axe_source
  require "axe/configuration"
  Axe::Configuration.instance.jslib
end

def poetry_charts_axe_violations(session)
  session.execute_script(poetry_charts_axe_source) unless session.evaluate_script("typeof window.axe !== 'undefined'")
  session.execute_script(<<~JS)
    window.__poetryAxe = null;
    axe.run(document, { runOnly: { type: "tag", values: #{POETRY_AXE_RULESETS.to_json} } })
      .then(results => { window.__poetryAxe = { violations: JSON.parse(JSON.stringify(results.violations)) }; })
      .catch(error => { window.__poetryAxe = { error: String(error) }; });
  JS

  result = nil
  100.times do
    result = session.evaluate_script("window.__poetryAxe")
    break if result

    sleep 0.1
  end
  raise "axe.run timed out" unless result
  raise "axe.run failed: #{result["error"]}" if result["error"]

  result["violations"]
end

namespace :test do
  desc "Run axe (#{POETRY_AXE_RULESETS.join(", ")}) against every charts preview example " \
       "in headless Chrome (not in the default gate - needs Chrome)"
  task accessibility: :"browser:assets" do
    session = poetry_charts_browser_session(reduced_motion: true)

    failures = []
    moving = []
    skipped = []
    stale_skips = []
    pages = poetry_charts_preview_pages

    # The census of motion rides the walk: on every page nothing has moved
    # by itself under the preference but the kinds that stay. Reading it
    # stills the page for the audit.
    pages.each do |component, example, url|
      key = "#{component}/#{example}"
      poetry_charts_visit_preview(session, url)
      moving.concat(poetry_charts_still(session).map { |line| "#{key.ljust(32)} #{line}" })
      violations = poetry_charts_axe_violations(session)

      if POETRY_AXE_SKIPS.key?(key)
        if violations.empty?
          stale_skips << key
        else
          skipped << "#{key} (#{violations.map { |v| v["id"] }.uniq.join(", ")}): #{POETRY_AXE_SKIPS[key]}"
        end
        next
      end

      violations.each do |violation|
        violation["nodes"].each do |node|
          failures << [key.ljust(32), violation["impact"].to_s.ljust(12),
                       violation["id"].ljust(28), Array(node["target"]).join(" ")].join(" ")
        end
      end
    end

    skipped.each { |line| puts "SKIPPED (known violation) #{line}" }

    unless stale_skips.empty?
      abort "stale POETRY_AXE_SKIPS entries (no violations any more - remove them):\n  #{stale_skips.join("\n  ")}"
    end

    unless failures.empty?
      header = ["component/example".ljust(32), "impact".ljust(12), "rule".ljust(28), "selector"].join(" ")
      abort "axe violations (#{POETRY_AXE_RULESETS.join("/")}):\n#{header}\n#{failures.join("\n")}"
    end

    unless moving.empty?
      abort "moving by itself under reduced motion (#{moving.size}): on a page nothing was done to, only a " \
            "spinner, a pulse, the caret's blink and a scroll fade may run\n#{moving.join("\n")}"
    end

    puts "accessibility: #{pages.size} preview pages clean against #{POETRY_AXE_RULESETS.join("+")} " \
         "(#{skipped.size} documented skips); nothing moved by itself on any of them"
  end

  desc "Load every charts preview example under the Content Security Policy the docs tell an app to set " \
       "and fail on anything the browser refuses (not in the default gate - needs Chrome)"
  task :content_security_policy do
    # The dummy reads the switch as it boots, so nothing may have booted it.
    if defined?(Rails) && Rails.application&.initialized?
      abort "test:content_security_policy: the test app is already booted without the policy - run this task on its own"
    end

    ENV["POETRY_CONTENT_SECURITY_POLICY"] = "1"
    Rake::Task["browser:assets"].invoke
    session = poetry_charts_browser_session(reduced_motion: true)
    session.driver.browser.page.command("Page.addScriptToEvaluateOnNewDocument", source: POETRY_REFUSALS_JS)

    failures = []
    pages = poetry_charts_preview_pages
    pages.each do |component, example, url|
      poetry_charts_visit_preview(session, url)
      key = "#{component}/#{example}".ljust(40)
      failures.concat(poetry_charts_refusals(session, url).map { |refusal| "#{key}#{refusal}" })
    end

    unless failures.empty?
      header = "#{"component/example".ljust(40)}directive, element, part"
      abort "refused by the Content Security Policy (#{failures.size}):\n#{header}\n#{failures.join("\n")}"
    end

    puts "content security policy: #{pages.size} preview pages, nothing refused"
  end

  desc "Screenshot every charts preview example and compare against test/visual_baselines " \
       "(VISUAL_REBASELINE=1 re-records; not in the default gate - needs Chrome)"
  task visual: :"browser:assets" do
    require "fileutils"

    session = poetry_charts_browser_session(reduced_motion: true)
    # Per-theme goldens: the default set stays flat; non-default
    # themes keep their own subdirectory (POETRY_THEME=<name>).
    theme = poetry_charts_theme_name
    baseline_dir = Poetry::Charts.root.join("test/visual_baselines")
    baseline_dir = baseline_dir.join(theme) unless theme == "default"
    diffs_dir = Poetry::Charts.root.join("tmp/visual_diffs")
    rebaseline = ENV["VISUAL_REBASELINE"] == "1"
    FileUtils.mkdir_p(baseline_dir)

    created = []
    failures = []
    missing = []
    shot = []
    compared = 0

    poetry_charts_preview_pages.each do |component, example, url|
      name = "#{component}--#{example}.png"
      shot << name
      baseline = baseline_dir.join(name)
      poetry_charts_visit_preview(session, url)

      candidate = Poetry::Charts.root.join("tmp", "visual_candidate.png")
      FileUtils.mkdir_p(candidate.dirname)
      # The walk is a detector of motion: what moved since the page loaded
      # and is not of a kind that stays fails the shot. What still runs is
      # cancelled first, so the picture is the same whenever it is taken.
      moved = poetry_charts_still(session)
      failures << "#{name}: moved under reduced motion - #{moved.join("; ")}" unless moved.empty?
      session.driver.save_screenshot(candidate.to_s, full: true)

      if rebaseline
        FileUtils.mv(candidate, baseline)
        created << name
      elsif !baseline.exist?
        # An example with no picture fails: recorded unseen, a picture
        # would bless whatever the example drew. Its candidate waits in
        # tmp/visual_diffs to be looked at, then recorded on purpose.
        FileUtils.mkdir_p(diffs_dir)
        FileUtils.mv(candidate, diffs_dir.join(name))
        missing << name
      else
        compared += 1
        if (diff = poetry_charts_visual_diff(baseline, candidate))
          FileUtils.mkdir_p(diffs_dir)
          FileUtils.mv(candidate, diffs_dir.join(name))
          failures << "#{name}: #{diff} (candidate in tmp/visual_diffs/#{name})"
        else
          FileUtils.rm_f(candidate)
        end
      end
    end

    puts "visual: #{created.size} baselines re-recorded" unless created.empty?

    set = baseline_dir.relative_path_from(Poetry::Charts.root)
    differing = failures.size
    # A picture no example shot belongs to an example renamed or removed.
    leftovers = baseline_dir.glob("*.png").map { |path| path.basename.to_s } - shot
    failures += missing.map do |name|
      "#{name}: no picture in #{set} " \
        "(candidate in tmp/visual_diffs/#{name}; look at it, then move it in or record with VISUAL_REBASELINE=1)"
    end
    failures += leftovers.sort.map { |name| "#{name}: in #{set} but no example shot it (delete it)" }
    unless failures.empty?
      failures, drifted = poetry_visual_changed_first(failures)
      note = drifted.positive? ? "\nMarked text drift (#{drifted}): #{POETRY_VISUAL_DRIFT_NOTE}" : ""
      abort "visual regressions (#{differing} of #{compared} compared differ, #{missing.size} with no picture, " \
            "#{leftovers.size} left over):\n  #{failures.join("\n  ")}#{note}"
    end

    puts "visual: #{compared} screenshots match test/visual_baselines (tolerance #{POETRY_VISUAL_PIXEL_TOLERANCE})"
  end
end

# Pixel tolerance when the byte-compare misses: identical dimensions and at
# most this fraction of differing pixels still passes (sub-pixel AA jitter).
POETRY_VISUAL_PIXEL_TOLERANCE = 0.001

# Per-file overrides for KNOWN nondeterministic renders - each entry
# carries its reason; anything else rides the global tolerance.
POETRY_VISUAL_TOLERANCES = {}.freeze

def poetry_charts_visual_diff(baseline_path, candidate_path)
  baseline = baseline_path.binread
  candidate = candidate_path.binread
  return nil if baseline == candidate

  require "chunky_png"
  old_png = ChunkyPNG::Image.from_blob(baseline)
  new_png = ChunkyPNG::Image.from_blob(candidate)
  return "dimensions changed #{old_png.width}x#{old_png.height} -> #{new_png.width}x#{new_png.height}" unless
    old_png.width == new_png.width && old_png.height == new_png.height

  total = old_png.width * old_png.height
  diff = 0
  old_png.height.times do |y|
    old_row = old_png.row(y)
    new_row = new_png.row(y)
    old_row.each_index { |x| diff += 1 unless old_row[x] == new_row[x] }
  end
  tolerance = POETRY_VISUAL_TOLERANCES.fetch(File.basename(baseline_path.to_s), POETRY_VISUAL_PIXEL_TOLERANCE)
  return nil if diff <= total * tolerance

  # Changed, or text drawn a fraction of a pixel apart (the repository's
  # tools/visual/drift.rb, read only when a picture differs).
  require_relative "../../../tools/visual/drift"
  drift = Visual::Drift.measure(old_png.width, old_png.height, old_png.pixels, new_png.pixels)
  "#{diff}/#{total} pixels differ (#{(diff * 100.0 / total).round(2)}%), #{drift.label}"
end

# The line a failed walk ends with when some pictures are text drift.
POETRY_VISUAL_DRIFT_NOTE = "the picture blurs away, as text drawn a fraction of a pixel apart does after a " \
                           "browser update. A change with as little ink, such as a light one-pixel border " \
                           "added or removed, blurs away too, so look before recording."

# The failure lines with the changed pictures first, then the drift.
def poetry_visual_changed_first(failures)
  drift, rest = failures.partition { |line| line.include?("text drift (blurs away)") }
  [rest + drift, drift.size]
end
