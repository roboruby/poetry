# frozen_string_literal: true

# The real-browser layer (the poetry-charts rig): rake test:accessibility
# runs axe (wcag2a + wcag2aa) against every effect preview in headless
# Chrome, and rake test:visual screenshots the same pages against
# test/visual_baselines. Both emulate reduced motion, so they capture the
# finished state the server renders and prove the policy leaves it in
# place. Nothing in the preview layout stills a page for them: each walk
# keeps what a page starts from its first script, cancels what a
# stylesheet still runs before it reads the page, and fails on anything
# that moved but the kinds that stay (tools/visual/running.rb). Neither
# joins the default gate - they need Chrome.

POETRY_MOTION_VIEWPORT = [1024, 768].freeze
POETRY_MOTION_AXE_RULESETS = %w[wcag2a wcag2aa].freeze
POETRY_MOTION_PIXEL_TOLERANCE = 0.001
# Previews the headless rig cannot draw, each with its reason. Axe still runs on them.
POETRY_MOTION_VISUAL_SKIPS = {
  "globe--default.png" => "WebGL: headless Chrome in the rig has no GPU context, so the canvas is blank; " \
                          "the globe is proven in a real browser instead"
}.freeze

def poetry_motion_assets_dir = Poetry::Motion.root.join("test/dummy/public/assets")

# [component, example, url] for every example of every effect preview.
def poetry_motion_preview_pages
  previews = ViewComponent::Preview.descendants.select { |preview| preview.name&.start_with?("Poetry::Motion::") }
  abort "no motion preview classes loaded" if previews.empty?

  previews.sort_by(&:name).flat_map do |preview|
    key = preview.preview_name
    preview.examples.sort.map { |example| [key.split("/").last, example, "/previews/#{key}/#{example}"] }
  end
end

def poetry_motion_compile_tailwind
  require "tailwindcss/ruby"
  require "tmpdir"

  styles = Poetry::Core::Style.descendants.select { |style| style.name&.start_with?("Poetry::Motion::") }
  sources = Dir[Poetry::Motion.root.join("app/components/**/preview.rb").to_s] +
            [Poetry::Motion.root.join("test/dummy/app/views/layouts/component_preview.html.erb").to_s,
             Poetry::Core.root.join("app/views/poetry/core/preview.html.erb").to_s]
  Dir.mktmpdir("poetry-motion-css") do |dir|
    File.write(File.join(dir, "safelist.txt"), Poetry::Core::CSS::Safelist.new(style_classes: styles).text)
    File.write(File.join(dir, "entry.css"), <<~CSS)
      @import "tailwindcss" source(none);
      @import "#{Poetry::Core.root.join("tokens/tokens.css")}";
      @import "#{Poetry::Core.root.join("tokens/tailwind-theme.css")}";
      @import "#{Poetry::Core.root.join("tokens/aliases.css")}";
      @import "#{Poetry::Motion.root.join("app/assets/stylesheets/poetry-motion.css")}";
      @source "#{File.join(dir, "safelist.txt")}";
      #{sources.map { |source| %(@source "#{source}";) }.join("\n")}
    CSS
    out = File.join(dir, "out.css")
    system(Tailwindcss::Ruby.executable, "-i", File.join(dir, "entry.css"), "-o", out,
           exception: true, out: File::NULL, err: File::NULL)
    File.read(out)
  end
end

def poetry_motion_browser_session
  require "capybara/cuprite"
  require_relative "../../../tools/visual/running"

  Capybara.register_driver(:poetry_motion_cuprite) do |app|
    Capybara::Cuprite::Driver.new(app, window_size: POETRY_MOTION_VIEWPORT, headless: true,
                                       timeout: 30, process_timeout: 30)
  end
  Capybara.server = :puma, { Silent: true }
  session = Capybara::Session.new(:poetry_motion_cuprite, Rails.application)
  session.driver.browser.page.command("Emulation.setEmulatedMedia",
                                      features: [{ "name" => "prefers-reduced-motion", "value" => "reduce" }])
  session.driver.browser.page.command("Page.addScriptToEvaluateOnNewDocument", source: Visual::Running::WATCH_JS)
  session
end

# Stills the page the session is on, as the layout's own rule did until
# December 2026: every animation and transition a stylesheet still runs is
# cancelled, so a picture does not depend on when it was taken. Answers
# what moved since the page was last asked and is not of a kind that stays
# under reduced motion, one line each: what a walk fails on.
def poetry_motion_still(session)
  Visual::Running.unexpected(session.evaluate_script(Visual::Running::STILL_JS))
end

def poetry_motion_visit(session, url)
  session.visit(url)
  raise "HTTP #{session.status_code} at #{url}" unless session.status_code == 200
  raise "preview never became ready at #{url}" unless session.has_css?("html[data-poetry-ready]", wait: 10)
end

namespace :browser do
  desc "Generate the static assets the preview layout serves into test/dummy/public/assets"
  task :assets do
    poetry_motion_boot!
    require "fileutils"
    require "json"

    dir = poetry_motion_assets_dir
    FileUtils.rm_rf(dir)
    FileUtils.mkdir_p(dir)
    File.write(dir.join("poetry.css"), poetry_motion_compile_tailwind)

    imports = { "@hotwired/stimulus" => "/assets/stimulus.js" }
    FileUtils.cp(Poetry::Motion.root.join("node_modules/@hotwired/stimulus/dist/stimulus.js"), dir.join("stimulus.js"))
    { "poetry/motion" => ["@poetry/motion", Poetry::Motion.root],
      "poetry/motion-kernel" => [nil, Poetry::Motion.root],
      "poetry/core" => ["@poetry/controllers", Poetry::Core.root] }.each do |subpath, (package, gem_root)|
      FileUtils.mkdir_p(dir.join(subpath).dirname)
      FileUtils.cp_r(gem_root.join("app/javascript", subpath), dir.join(subpath))
      next unless package

      Dir.glob("**/*.js", base: dir.join(subpath)).each do |rel|
        imports["#{package}/#{rel.delete_suffix(".js")}"] = "/assets/#{subpath}/#{rel}"
      end
      imports[package] = "/assets/#{subpath}/index.js"
    end
    %w[engine confetti].each do |kernel|
      imports["@poetry/motion/#{kernel}"] = "/assets/poetry/motion-kernel/#{kernel}.js"
    end
    File.write(dir.join("importmap.json"), JSON.pretty_generate({ "imports" => imports }))
    puts "browser assets generated in #{dir}"
  end
end

def poetry_motion_axe_violations(session)
  require "axe/configuration"
  loaded = session.evaluate_script("typeof window.axe !== 'undefined'")
  session.execute_script(Axe::Configuration.instance.jslib) unless loaded
  session.execute_script(<<~JS)
    window.__poetryAxe = null;
    axe.run(document, { runOnly: { type: "tag", values: #{POETRY_MOTION_AXE_RULESETS.to_json} } })
      .then(results => { window.__poetryAxe = { violations: JSON.parse(JSON.stringify(results.violations)) }; })
      .catch(error => { window.__poetryAxe = { error: String(error) }; });
  JS
  result = nil
  100.times do
    break if (result = session.evaluate_script("window.__poetryAxe"))

    sleep 0.1
  end
  raise "axe.run timed out" unless result
  raise "axe.run failed: #{result["error"]}" if result["error"]

  result["violations"]
end

def poetry_motion_visual_diff(baseline_path, candidate_path)
  return nil if baseline_path.binread == candidate_path.binread

  require "chunky_png"
  old_png = ChunkyPNG::Image.from_blob(baseline_path.binread)
  new_png = ChunkyPNG::Image.from_blob(candidate_path.binread)
  unless old_png.width == new_png.width && old_png.height == new_png.height
    return "dimensions changed #{old_png.width}x#{old_png.height} -> #{new_png.width}x#{new_png.height}"
  end

  total = old_png.width * old_png.height
  diff = (0...old_png.height).sum { |y| old_png.row(y).zip(new_png.row(y)).count { |a, b| a != b } }
  return nil if diff <= total * POETRY_MOTION_PIXEL_TOLERANCE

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

namespace :test do
  desc "Run axe against every effect preview in headless Chrome (needs Chrome; not in the default gate)"
  task accessibility: :"browser:assets" do
    session = poetry_motion_browser_session
    pages = poetry_motion_preview_pages
    # The census of motion rides the walk: on every page nothing has moved
    # by itself under the preference but the kinds that stay. Reading it
    # stills the page for the audit.
    moving = []
    failures = pages.flat_map do |component, example, url|
      poetry_motion_visit(session, url)
      moving.concat(poetry_motion_still(session).map { |line| "#{component}/#{example} #{line}" })
      poetry_motion_axe_violations(session).flat_map do |violation|
        violation["nodes"].map do |node|
          "#{component}/#{example} #{violation["id"]} #{Array(node["target"]).join(" ")}"
        end
      end
    end
    abort "axe violations:\n  #{failures.join("\n  ")}" unless failures.empty?
    unless moving.empty?
      abort "moving by itself under reduced motion (#{moving.size}): on a page nothing was done to, only a " \
            "spinner, a pulse, the caret's blink and a scroll fade may run\n  #{moving.join("\n  ")}"
    end

    puts "accessibility: #{pages.size} preview pages clean against #{POETRY_MOTION_AXE_RULESETS.join("+")}; " \
         "nothing moved by itself on any of them"
  end

  desc "Screenshot every effect preview against test/visual_baselines (VISUAL_REBASELINE=1 re-records; needs Chrome)"
  task visual: :"browser:assets" do
    require "fileutils"

    session = poetry_motion_browser_session
    baselines = Poetry::Motion.root.join("test/visual_baselines")
    diffs = Poetry::Motion.root.join("tmp/visual_diffs")
    rebaseline = ENV["VISUAL_REBASELINE"] == "1"
    created = []
    failures = []
    missing = []
    shot = []
    compared = 0
    poetry_motion_preview_pages.each do |component, example, url|
      name = "#{component}--#{example}.png"
      shot << name # a skipped example still owns its name
      if POETRY_MOTION_VISUAL_SKIPS.key?(name)
        next puts("visual: skipped #{name} (#{POETRY_MOTION_VISUAL_SKIPS[name]})")
      end

      baseline = baselines.join(name)
      poetry_motion_visit(session, url)
      candidate = Poetry::Motion.root.join("tmp/visual_candidate.png")
      FileUtils.mkdir_p(candidate.dirname)
      # The walk is a detector of motion: what moved since the page loaded
      # and is not of a kind that stays fails the shot. What still runs is
      # cancelled first, so the picture is the same whenever it is taken.
      moved = poetry_motion_still(session)
      failures << "#{name}: moved under reduced motion - #{moved.join("; ")}" unless moved.empty?
      session.driver.save_screenshot(candidate.to_s, full: true)
      if rebaseline
        FileUtils.mv(candidate, baseline)
        created << name
      elsif !baseline.exist?
        # An example with no picture fails: recorded unseen, a picture
        # would bless whatever the example drew. Its candidate waits in
        # tmp/visual_diffs to be looked at, then recorded on purpose.
        FileUtils.mkdir_p(diffs)
        FileUtils.mv(candidate, diffs.join(name))
        missing << name
      else
        compared += 1
        if (diff = poetry_motion_visual_diff(baseline, candidate))
          FileUtils.mkdir_p(diffs)
          FileUtils.mv(candidate, diffs.join(name))
          failures << "#{name}: #{diff}"
        else
          FileUtils.rm_f(candidate)
        end
      end
    end
    puts "visual: #{created.size} baselines re-recorded" unless created.empty?
    failures += missing.map do |name|
      "#{name}: no picture in test/visual_baselines (candidate in tmp/visual_diffs/#{name}; " \
        "look at it, then move it in or record with VISUAL_REBASELINE=1)"
    end
    # A picture no example shot belongs to an example renamed or removed.
    leftovers = baselines.glob("*.png").map { |path| path.basename.to_s } - shot
    failures += leftovers.sort.map { |name| "#{name}: in test/visual_baselines but no example shot it (delete it)" }
    unless failures.empty?
      failures, drifted = poetry_visual_changed_first(failures)
      note = drifted.positive? ? "\nMarked text drift (#{drifted}): #{POETRY_VISUAL_DRIFT_NOTE}" : ""
      abort "visual regressions:\n  #{failures.join("\n  ")}#{note}"
    end

    puts "visual: #{compared} screenshots match test/visual_baselines (tolerance #{POETRY_MOTION_PIXEL_TOLERANCE})"
  end
end
