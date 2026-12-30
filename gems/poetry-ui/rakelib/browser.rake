# frozen_string_literal: true

# The real-browser layer: rake test:accessibility runs axe
# (wcag2a + wcag2aa) against every registry component's preview examples in
# headless Chrome; rake test:visual screenshots the same corpus against
# committed baselines. Both boot the dummy host under Capybara/Cuprite and
# drive the /previews/<preview_name>/<example> pages (PreviewsController +
# the component_preview layout: compiled Tailwind + live Stimulus). Neither
# joins the default gate - they need a local Chrome. CI's browser job runs
# the axe walk (and rake test:testers) on the runner's Chrome; the
# screenshots stay local.
#
# Every task here emulates the reduced-motion preference, and nothing in
# the preview layout stills a page for it: Poetry's own rule does, as in
# an app (poetry-core's tokens/aliases.css). So both walks look for what
# still moves (tools/visual/running.rb): each keeps what a page starts
# from its first script, cancels what a stylesheet still runs before it
# reads the page, and fails on anything but the kinds that stay (a
# spinner, a pulse, the caret's blink, a scroll fade).

require_relative "../../../tools/visual/axe"
require_relative "../../../tools/visual/running"

POETRY_BROWSER_VIEWPORT = [1024, 768].freeze
POETRY_AXE_RULESETS = %w[wcag2a wcag2aa].freeze
POETRY_AXE_SCHEMES = [nil, "dark"].freeze # each page audits light, then .dark in place

# Preview examples with known, reviewed axe violations - the ONLY skip
# mechanism (no silent skips). Key: "<component>/<example>"; value: the
# reason the violation is acceptable or the follow-up it awaits. A key that
# stops producing violations fails the run so this list can't go stale.
#
# Empty since 2026-11-15. The destructive-palette entries it carried were
# closed in the components, the token left as the source has it:
# alert/destructive (its description takes the token whole in light mode),
# attachment/error in both schemes (the error line takes the token whole)
# and bubble/destructive (its words ride the oklch darkening in light
# mode). Each is a documented deviation in the fidelity ledgers.
POETRY_AXE_SKIPS = {}.freeze

# ---------------------------------------------------------------------------
# Shared harness
# ---------------------------------------------------------------------------

def poetry_ui_dummy_assets_dir
  Poetry::Ui.root.join("test/dummy/public/assets")
end

# [component, example, url] for every preview example of every registry
# component - the registry is the roster (17 components), the preview
# classes are the corpus.
def poetry_ui_preview_pages
  require "yaml"
  registry = YAML.safe_load_file(Poetry::Ui.root.join("config/component_registry.yml"))
  pages = registry.fetch("components").keys.sort.flat_map do |key|
    preview = ViewComponent::Preview.find(key)
    abort "no preview class for registry component #{key}" unless preview

    # Every segment after the poetry/ui namespace, dash-joined: last-segment
    # naming let poetry/ui/command/dialog shadow poetry/ui/dialog at
    # dialog--*.png (272 baseline files for 273 shots, and the two pages
    # took turns diffing ~0.24% against the one baseline - the tolerance
    # entry that looked like animation jitter).
    component = key.delete_prefix("poetry/ui/").tr("/", "-")
    preview.examples.sort.map { |example| [component, example, "/previews/#{key}/#{example}"] }
  end
  # The blocks join the same walks: every shipped block is held
  # to the axe + golden gates through its /blocks/<name> preview page - the
  # registry's blocks section is the roster, exactly like components above.
  pages + (registry["blocks"] || {}).keys.sort.map do |name|
    ["block-#{name}", "default", "/blocks/#{name.tr("-", "_")}"]
  end
end

def poetry_ui_browser_session
  require "capybara/cuprite"

  Capybara.register_driver(:poetry_cuprite) do |app|
    Capybara::Cuprite::Driver.new(app, window_size: POETRY_BROWSER_VIEWPORT,
                                       headless: true, timeout: 30, process_timeout: 30)
  end
  Capybara.server = :puma, { Silent: true }
  session = Capybara::Session.new(:poetry_cuprite, Rails.application)

  # The rig emulates the reduced-motion preference via CDP - it persists
  # across navigations - and Poetry's own rule stills every named part
  # under it, as for a person who asked. The layout stills nothing: what
  # still runs is cancelled by the walk that reads the page
  # (poetry_ui_still), so a picture does not depend on when it was taken.
  session.driver.browser.page.command(
    "Emulation.setEmulatedMedia",
    features: [{ "name" => "prefers-reduced-motion", "value" => "reduce" }]
  )
  session
end

# Visit a preview page and wait until Stimulus has booted (the layout flips
# data-poetry-ready after registering poetry's controllers) - so axe and the
# screenshots see the wired DOM, not the pre-JS one.
def poetry_ui_visit_preview(session, url)
  session.visit(url)
  raise "HTTP #{session.status_code} at #{url}" unless session.status_code == 200

  # The opening-position hold (a message scroller renders data-pending-scroll
  # until its controller applies the end position): let it release, so the
  # shot shows the settled thread, not the top of it caught mid-walk.
  # A scroller that never settles is a failure to report, not a shot from the top.
  raise "a scroller never settled at #{url}" unless session.has_no_css?("[data-pending-scroll]", wait: 10)
  raise "Stimulus never booted at #{url}" unless session.has_css?("html[data-poetry-ready]", wait: 10)

  poetry_ui_wait_for_paint(session, url)
end

# Keeps, from each page's first script on, every animation and transition
# the page starts: what poetry_ui_still answers from. For the walks that
# ask it.
def poetry_ui_watch_motion(session)
  session.driver.browser.page.command("Page.addScriptToEvaluateOnNewDocument", source: Visual::Running::WATCH_JS)
end

# Stills the page the session is on, as the layout's own rule did until
# December 2026: every animation and transition a stylesheet still runs
# is cancelled, so a spinner is read at rest and a fade at its end.
# Answers what moved since the page was last asked and is not of a kind
# that stays under reduced motion, one line each: what a walk fails on.
def poetry_ui_still(session)
  Visual::Running.unexpected(session.evaluate_script(Visual::Running::STILL_JS))
end

# Whether every transcript row in view has been rendered. A scroller's rows
# are content-visibility: auto, so a row is skipped until the browser finds
# it on screen, and a scroller that has just jumped to its newest row can
# be caught with the rows it brought into view still unpainted.
POETRY_UI_ROWS_PAINTED_JS = <<~JS
  (() => [...document.querySelectorAll("[data-slot=message-scroller-viewport]")].every((viewport) => {
    const box = viewport.getBoundingClientRect();
    return [...viewport.querySelectorAll("[data-slot=message-scroller-item]")].every((item) => {
      const row = item.getBoundingClientRect();
      const child = item.firstElementChild;
      if (row.bottom <= box.top || row.top >= box.bottom || !child) return true;
      return child.checkVisibility({ contentVisibilityAuto: true });
    });
  }))()
JS

# Lets the page paint what it has laid out before anything reads it: the
# rows a scroller brought into view, then two frames for the paint itself.
# The chat block's shot came out with its upper rows blank in two full
# walks of five, hundreds of pages into the session and never alone.
def poetry_ui_wait_for_paint(session, url)
  painted = 40.times.any? do
    session.evaluate_script(POETRY_UI_ROWS_PAINTED_JS) || (sleep(0.05) && false)
  end
  raise "transcript rows never painted at #{url}" unless painted

  session.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(() => arguments[0](true)))")
end

# Holds the transcript rows in view as rendered while a picture is taken. A
# full-page picture lays the page out again at the page's own size, and on a
# slow page it was taken before the browser had found the rows on screen once
# more: painted rows came out blank, though a picture of the window alone had
# them. The containment they have from content-visibility: auto stays, and so
# do their heights. A row out of view is left to its estimate, as it was.
POETRY_UI_HOLD_ROWS_JS = <<~JS
  for (const viewport of document.querySelectorAll("[data-slot=message-scroller-viewport]")) {
    const box = viewport.getBoundingClientRect();
    const inView = [...viewport.querySelectorAll("[data-slot=message-scroller-item]")].filter((item) => {
      const row = item.getBoundingClientRect();
      return row.bottom > box.top && row.top < box.bottom;
    });
    for (const item of inView) {
      item.style.contain = "layout style paint";
      item.style.contentVisibility = "visible";
    }
  }
JS

# ---------------------------------------------------------------------------
# Static assets for the preview layout
# ---------------------------------------------------------------------------

# What a page runs before any script of its own: a list of everything the
# Content Security Policy refuses, each with its directive, the element it
# was about and the part that element belongs to.
# The visual walk's pages say they are hidden, before any script of their
# own runs. A toast counts down from the moment it connects (5 seconds by
# default) and pauses while the page is hidden, so on a loaded machine the
# shot could come after the toast had gone - vega's toaster--top_center,
# 13764 pixels, the same count as a shot taken six seconds late. Hidden,
# every timed toast in the previews and blocks holds where it was drawn.
# Nothing else in the gems reads document.hidden but the announcer (which
# goes quiet, and draws nothing) and poetry-motion's frames, which reduced
# motion has already stopped.
POETRY_HIDDEN_PAGE_JS = <<~JS
  Object.defineProperty(Document.prototype, "hidden", { configurable: true, get: () => true });
JS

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
def poetry_ui_refusals(session, url)
  policy = session.response_headers.find { |name, _value| name.casecmp?("content-security-policy") }&.last.to_s
  unless policy.include?("style-src-attr")
    abort "no Content Security Policy with style-src-attr at #{url} - the walk would pass on anything"
  end

  refusals = session.evaluate_script("window.__poetryRefusals")
  abort "the refusal listener never ran at #{url}" unless refusals.is_a?(Array)

  refusals
end

namespace :browser do
  desc "Generate the static assets the component_preview layout serves " \
       "(compiled Tailwind + poetry's Stimulus controllers + importmap) into test/dummy/public/assets"
  task :assets do
    poetry_ui_boot!
    require "fileutils"
    require "json"

    dir = poetry_ui_dummy_assets_dir
    FileUtils.mkdir_p(dir)

    # (a) The real stylesheet: the exact css:verify_compiled build (tokens +
    # theme + vendored animate/shadcn + full safelist).
    File.write(dir.join("poetry.css"), poetry_ui_compile_tailwind(extra_sources: poetry_ui_preview_sources))

    # (b) The controllers, verbatim (ESM with bare @poetry/controllers/*
    # specifiers), plus the Stimulus dist poetry-core develops against.
    js_src = Poetry::Core.root.join("app/javascript/poetry/core")
    js_dest = dir.join("poetry/controllers")
    FileUtils.rm_rf(js_dest)
    FileUtils.mkdir_p(js_dest.dirname)
    FileUtils.cp_r(js_src, js_dest)

    stimulus = Poetry::Core.root.join("node_modules/@hotwired/stimulus/dist/stimulus.js")
    abort "missing #{stimulus} - run npm install in poetry-core" unless stimulus.exist?
    FileUtils.cp(stimulus, dir.join("stimulus.js"))

    # The agent runtime from the gem next door, for the morph state gate's
    # page of an agent's calls.
    agent_src = File.expand_path("../../poetry-agent/app/javascript/poetry/agent", __dir__)
    agent_dest = dir.join("poetry/agent")
    FileUtils.rm_rf(agent_dest)
    FileUtils.cp_r(agent_src, agent_dest)

    # (c) The importmap resolving the bare specifiers to the copied files -
    # the same shape poetry-core's config/importmap.rb pins in a real host.
    imports = {
      "@hotwired/stimulus" => "/assets/stimulus.js",
      "@poetry/controllers" => "/assets/poetry/controllers/index.js",
      "@poetry/agent" => "/assets/poetry/agent/index.js"
    }
    Dir.glob("**/*.js", base: js_dest).sort.each do |rel|
      next if rel == "index.js"

      imports["@poetry/controllers/#{rel.delete_suffix(".js")}"] = "/assets/poetry/controllers/#{rel}"
    end
    Dir.glob("**/*.js", base: agent_dest).sort.each do |rel|
      imports["@poetry/agent/#{rel.delete_suffix(".js")}"] = "/assets/poetry/agent/#{rel}" unless rel == "index.js"
    end
    File.write(dir.join("importmap.json"), JSON.pretty_generate({ "imports" => imports }))

    puts "browser assets generated in #{dir}"
  end
end

# ---------------------------------------------------------------------------
# rake test:accessibility
# ---------------------------------------------------------------------------

def poetry_ui_axe_violations(session)
  Visual::Axe.give(session)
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

# Hands every dropzone on the page that names what it accepts two files of
# a type no list names, as a drop, and answers how many zones were handed
# them. A zone that accepts anything would take the files (and, where it
# uploads as they land, send them), so it is left at rest, as is one whose
# input is disabled.
POETRY_UI_REFUSED_DROP_JS = <<~JS
  (() => {
    const zones = [...document.querySelectorAll('[data-controller~="poetry--core--file-drop"]')].filter((zone) => {
      const accept = (zone.getAttribute("data-poetry--core--file-drop-accept-value") || "").split(",")
        .map((token) => token.trim()).filter(Boolean);
      const open = accept.length === 0 || accept.includes("*") || accept.includes("*/*");
      return !open && !zone.querySelector("input[type=file]")?.disabled;
    });
    for (const zone of zones) {
      const transfer = new DataTransfer();
      for (const name of ["first.refused", "second.refused"]) {
        transfer.items.add(new File(["refused"], name, { type: "application/x-poetry-refused" }));
      }
      zone.dispatchEvent(new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer: transfer }));
    }
    return zones.length;
  })()
JS

# Shows what a dropzone draws for a file it refuses: the lines of its alert
# list, or the chips it keeps. A zone at rest has an empty list, so a walk
# of pages at rest audits none of it (a line that was a list item of no
# list passed every walk). True when the page now shows a refusal; false
# when it holds no zone that can refuse a file. A zone that was handed the
# files and shows nothing stops the walk: it would otherwise pass on anything.
def poetry_ui_refusal_shown?(session, url)
  zones = session.evaluate_script(POETRY_UI_REFUSED_DROP_JS)
  return false if zones.zero?

  shown = session.has_css?("[role=alert] [data-slot=file-input-error]", minimum: zones, wait: 5)
  raise "a dropzone handed two files it refuses showed no refusal at #{url}" unless shown

  true
end

# Every visible svg whose box exceeds its nearest boxed ancestor's by more
# than 2px (a 16px check centered in a 14px slot is the source's own shape;
# a 24px fallback in a 14px box is the bug), skipping ancestors that clip.
# Returns "<slot or tag> WxH in WxH" strings.
POETRY_UI_ICON_OVERFLOW_JS = <<~JS
  (() => {
    const out = [];
    for (const svg of document.querySelectorAll("svg")) {
      const r = svg.getBoundingClientRect();
      if (!r.width || !r.height) continue;
      let parent = svg.parentElement;
      while (parent && (!parent.getBoundingClientRect().width || getComputedStyle(parent).display === "contents")) {
        parent = parent.parentElement;
      }
      if (!parent) continue;
      const clip = getComputedStyle(parent);
      if (clip.overflow !== "visible" || clip.clipPath !== "none") continue;
      const p = parent.getBoundingClientRect();
      if (r.width <= p.width + 2 && r.height <= p.height + 2) continue;
      const label = svg.closest("[data-slot]")?.getAttribute("data-slot") || parent.tagName.toLowerCase();
      out.push(`${label} ${Math.round(r.width)}x${Math.round(r.height)} in ${Math.round(p.width)}x${Math.round(p.height)}`);
    }
    return out;
  })()
JS

namespace :test do
  desc "Run axe (#{POETRY_AXE_RULESETS.join(", ")}) against every registry component's preview " \
       "examples in headless Chrome (not in the default gate - needs Chrome)"
  task accessibility: :"browser:assets" do
    session = poetry_ui_browser_session
    poetry_ui_watch_motion(session)

    failures = []
    moving = []
    skipped = []
    stale_skips = []
    refused = 0
    pages = poetry_ui_preview_pages

    # Every page audits in BOTH schemes: light as rendered, then dark by
    # flipping the .dark class in place (one navigation, two audits). The
    # flip is the walk's own doing, so a color an element with no part
    # name fades on it is cancelled to its end and not counted: axe reads
    # the settled palette. Until the dark pass existed, the walk only ever
    # proved the palette the rig happened to render. Dark skip keys carry
    # an @dark suffix.
    # A page is audited as it stands: state is what was done to it since
    # it loaded, and is part of the key.
    audit = lambda do |page, state|
      POETRY_AXE_SCHEMES.each do |scheme|
        session.execute_script(<<~JS)
          document.documentElement.classList.toggle("dark", #{(scheme == "dark").to_json});
        JS
        poetry_ui_still(session)
        key = "#{page}#{state}#{"@#{scheme}" if scheme}"
        violations = poetry_ui_axe_violations(session)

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
            failures << [key.ljust(38), violation["impact"].to_s.ljust(12),
                         violation["id"].ljust(28), Array(node["target"]).join(" ")].join(" ")
          end
        end
      end
    end

    # The census of motion rides the walk: on every page, before anything
    # is done to it, nothing has moved by itself under the preference but
    # the kinds that stay. Reading it stills the page for the audits.
    # A page with a dropzone that can refuse a file audits twice: at rest,
    # then with a refusal showing (its keys carry +refused), which is the
    # only time the alert list holds a line.
    pages.each do |component, example, url|
      poetry_ui_visit_preview(session, url)
      moving.concat(poetry_ui_still(session).map { |line| "#{"#{component}/#{example}".ljust(38)} #{line}" })
      audit.call("#{component}/#{example}", nil)
      next unless poetry_ui_refusal_shown?(session, url)

      refused += 1
      audit.call("#{component}/#{example}", "+refused")
    end

    skipped.each { |line| puts "SKIPPED (known violation) #{line}" }

    unless stale_skips.empty?
      abort "stale POETRY_AXE_SKIPS entries (no violations any more - remove them):\n  #{stale_skips.join("\n  ")}"
    end

    unless failures.empty?
      header = ["component/example[@dark]".ljust(38), "impact".ljust(12), "rule".ljust(28), "selector"].join(" ")
      abort "axe violations (#{POETRY_AXE_RULESETS.join("/")}):\n#{header}\n#{failures.join("\n")}"
    end

    unless moving.empty?
      abort "moving by itself under reduced motion (#{moving.size}): on a page nothing was done to, only a " \
            "spinner, a pulse, the caret's blink and a scroll fade may run\n#{moving.join("\n")}"
    end

    abort "tripwire: the axe walk audited zero pages (preview discovery broken?)" if pages.empty?
    abort "tripwire: the axe walk showed no dropzone's refusal (the previews or the drop changed?)" if refused.zero?
    puts "accessibility: #{pages.size} preview pages x light+dark clean against #{POETRY_AXE_RULESETS.join("+")}, " \
         "#{refused} of them again with a refused file showing (#{skipped.size} documented skips); " \
         "nothing moved by itself on any of them but the kinds that stay under reduced motion"
  end

  # -------------------------------------------------------------------------
  # rake test:visual
  # -------------------------------------------------------------------------

  desc "Load every registry component's preview examples and every block under the Content Security " \
       "Policy the docs tell an app to set and fail on anything the browser refuses " \
       "(not in the default gate - needs Chrome)"
  task :content_security_policy do
    # The dummy reads the switch as it boots, so nothing may have booted it.
    if defined?(Rails) && Rails.application&.initialized?
      abort "test:content_security_policy: the test app is already booted without the policy - run this task on its own"
    end

    ENV["POETRY_CONTENT_SECURITY_POLICY"] = "1"
    Rake::Task["browser:assets"].invoke
    session = poetry_ui_browser_session
    session.driver.browser.page.command("Page.addScriptToEvaluateOnNewDocument", source: POETRY_REFUSALS_JS)

    failures = []
    pages = poetry_ui_preview_pages
    pages.each do |component, example, url|
      poetry_ui_visit_preview(session, url)
      key = "#{component}/#{example}".ljust(48)
      failures.concat(poetry_ui_refusals(session, url).map { |refusal| "#{key}#{refusal}" })
    end

    unless failures.empty?
      header = "#{"component/example".ljust(48)}directive, element, part"
      abort "refused by the Content Security Policy (#{failures.size}):\n#{header}\n#{failures.join("\n")}"
    end

    puts "content security policy: #{pages.size} preview pages, nothing refused"
  end

  desc "Screenshot every registry component's preview examples and compare against " \
       "test/visual_baselines (VISUAL_REBASELINE=1 re-records; POETRY_VISUAL_ONLY=name,... " \
       "filters to specific <component>--<example> shots; not in the default gate - needs Chrome)"
  task visual: :"browser:assets" do
    require "fileutils"

    # Surgical re-records: when one preview changes deliberately, re-shooting
    # its baseline shouldn't cost a full-corpus walk per theme. A filtered
    # run is NOT the gate - it compares/records only what it names.
    only = ENV["POETRY_VISUAL_ONLY"]&.split(",")&.map(&:strip)

    session = poetry_ui_browser_session
    session.driver.browser.page.command("Page.addScriptToEvaluateOnNewDocument", source: POETRY_HIDDEN_PAGE_JS)
    poetry_ui_watch_motion(session)
    # Per-theme goldens: the default set stays flat (no churn); each
    # non-default theme keeps its own subdirectory, recorded once with
    # POETRY_THEME=<name> VISUAL_REBASELINE=1 (browser:assets compiles the
    # same theme via poetry_ui_compile_tailwind's POETRY_THEME default).
    theme = poetry_ui_theme_name
    baseline_dir = Poetry::Ui.root.join("test/visual_baselines")
    baseline_dir = baseline_dir.join(theme) unless theme == "default"
    diffs_dir = Poetry::Ui.root.join("tmp/visual_diffs")
    rebaseline = ENV["VISUAL_REBASELINE"] == "1"
    FileUtils.mkdir_p(baseline_dir)
    # Candidates mean something only for the run that produced them - a
    # stale one from another theme would pair with the wrong baseline.
    FileUtils.rm_rf(diffs_dir)

    created = []
    failures = []
    missing = []
    shot = []
    compared = 0

    # One shot: record (on purpose, VISUAL_REBASELINE=1) or compare against
    # the baseline. A shot with no baseline fails like one that differs.
    shoot = lambda do |name|
      shot << name
      baseline = baseline_dir.join(name)
      candidate = Poetry::Ui.root.join("tmp", "visual_candidate.png")
      candidate.dirname.mkpath # a fresh checkout has no tmp/ yet
      # The walk is a detector of motion: what moved since the page loaded,
      # or since its last shot, and is not of a kind that stays fails the
      # shot. What still runs is cancelled first, so the picture is the
      # same whenever it is taken.
      moved = poetry_ui_still(session)
      failures << "#{name}: moved under reduced motion - #{moved.join("; ")}" unless moved.empty?
      session.execute_script(POETRY_UI_HOLD_ROWS_JS)
      session.driver.save_screenshot(candidate.to_s, full: true)

      # Geometry a golden cannot prove on its own: an icon that renders
      # larger than the box holding it (an unsized svg falls back to its
      # 24px intrinsic size and hangs off a 14px indicator). Visible svgs
      # only; clipped parents (sr-only, overflow-hidden) hide the excess.
      overflowing = session.evaluate_script(POETRY_UI_ICON_OVERFLOW_JS)
      failures << "#{name}: icon larger than its box - #{overflowing.join("; ")}" unless overflowing.empty?

      if rebaseline
        FileUtils.mv(candidate, baseline)
        created << name
      elsif !baseline.exist?
        # Recorded unseen, a picture would bless whatever the example drew.
        # Its candidate waits in tmp/visual_diffs to be looked at, then
        # recorded on purpose.
        FileUtils.mkdir_p(diffs_dir)
        FileUtils.mv(candidate, diffs_dir.join(name))
        missing << name
      else
        compared += 1
        if (diff = poetry_ui_visual_diff(baseline, candidate))
          FileUtils.mkdir_p(diffs_dir)
          FileUtils.mv(candidate, diffs_dir.join(name))
          failures << "#{name}: #{diff} (candidate in tmp/visual_diffs/#{name})"
        else
          FileUtils.rm_f(candidate)
        end
      end
    end

    poetry_ui_preview_pages.each do |component, example, url|
      next if only && !only.include?("#{component}--#{example}")

      poetry_ui_visit_preview(session, url)
      shoot.call("#{component}--#{example}.png")

      # The dialog family renders closed (a native <dialog> opens through
      # showModal, not a server attribute), so its geometry - panel padding,
      # the seated close button, the palette's rows - never reached a golden.
      # Open it through its own trigger and shoot a second, "--opened" golden.
      shoot.call("#{component}--#{example}--opened.png") if poetry_ui_dialog_opened?(session)
    end

    puts "visual: #{created.size} baselines re-recorded" unless created.empty?

    set = baseline_dir.relative_path_from(Poetry::Ui.root)
    differing = failures.size
    # On a full walk, a picture no shot took belongs to an example renamed
    # or removed (or a dialog that did not open). A filtered walk skips this.
    leftovers = only ? [] : baseline_dir.glob("*.png").map { |path| path.basename.to_s } - shot
    failures += missing.map do |name|
      "#{name}: no picture in #{set} " \
        "(candidate in tmp/visual_diffs/#{name}; look at it, then record it with " \
        "POETRY_VISUAL_ONLY=<component>--<example> VISUAL_REBASELINE=1)"
    end
    failures += leftovers.sort.map { |name| "#{name}: in #{set} but no shot took it (delete it)" }
    unless failures.empty?
      failures, drifted = poetry_visual_changed_first(failures)
      note = drifted.positive? ? "\nMarked text drift (#{drifted}): #{POETRY_VISUAL_DRIFT_NOTE}" : ""
      abort "visual regressions (#{differing} of #{compared} compared fail, #{missing.size} with no picture, " \
            "#{leftovers.size} left over):\n  #{failures.join("\n  ")}#{note}"
    end

    puts "visual: #{compared} screenshots match test/visual_baselines (tolerance #{POETRY_VISUAL_PIXEL_TOLERANCE})"

    # Only a FULL green walk re-stamps the cross-repo input manifest -
    # a POETRY_VISUAL_ONLY run hasn't verified the rest of the corpus.
    if only.nil?
      poetry_ui_golden_manifest_path.write(poetry_ui_golden_input_manifest)
      puts "goldens: input manifest stamped (#{poetry_ui_golden_manifest_path.relative_path_from(Poetry::Ui.root)})"
    end
  end

  desc "Run the visual walk under every theme (default + the eight ports) - Chrome, ~1 hour; " \
       "the pre-release step. Each theme runs in its own process (the theme is chosen at load); " \
       "review a theme's diffs with script/visual_review.rb <theme>"
  task "visual:all" do
    themes = %w[default vega nova mira rhea maia luma lyra sera]
    results = themes.to_h do |theme|
      puts "== visual walk: #{theme}"
      ok = system({ "POETRY_THEME" => theme }, "bundle", "exec", "rake", "test:visual")
      [theme, ok]
    end
    summary = results.map { |theme, ok| "#{theme}=#{ok ? "ok" : "DIFFS"}" }.join(" ")
    puts "visual walk summary: #{summary}"
    failed = results.reject { |_, ok| ok }.keys
    next if failed.empty?

    abort "visual walk: diffs in #{failed.join(", ")} - review with script/visual_review.rb <theme>"
  end
end

# Open the first closed native dialog on a preview page through its own
# trigger (the element wired to the shared dialog controller's open action)
# and wait for it to settle. Returns true when a dialog opened. The walk
# emulates prefers-reduced-motion, so the open is at once: Poetry's rule
# stills the entry, and one that ran all the same is in the next shot's
# list of what moved.
def poetry_ui_dialog_opened?(session)
  # A closed <dialog> is not "visible" to Capybara - ask for all nodes.
  return false unless session.has_css?("dialog:not([open])", visible: :all, wait: 0)

  # Dialog, Sheet and Drawer each open through their own controller.
  trigger = %w[dialog sheet drawer].lazy.filter_map do |kind|
    session.first("[data-action*=\"poetry--core--#{kind}#open\"]", minimum: 0, wait: 0)
  end.first
  return false unless trigger

  trigger.click
  return false unless session.has_css?("dialog[open][data-open]", wait: 5)

  # Let the open settle: nothing that ends still running, the input focused
  # if any. A spinner on the page never ends and is not waited for.
  10.times do
    break if session.evaluate_script(Visual::Running::FINITE_JS).zero?

    sleep 0.05
  end
  true
end

# ---------------------------------------------------------------------------
# rake goldens:verify_inputs
# ---------------------------------------------------------------------------

# The cross-repo render surface: everything browser:assets compiles or copies
# out of poetry-core into the preview pages. A core-side change here moves
# golden pixels with NO poetry-ui commit to flag it - a poetry-core
# code_block spacing fix in tokens/aliases.css once shipped exactly
# that way and left three goldens stale for four days. The manifest below is
# stamped by a full green rake test:visual; the cheap default-gate check
# fails as soon as core has moved since.
def poetry_ui_golden_input_manifest
  require "digest"

  core = Poetry::Core.root
  files = %w[
    tokens/tokens.css
    tokens/tailwind-theme.css
    tokens/aliases.css
    vendor/tw-animate-css/tw-animate.css
    vendor/shadcn-tailwind/tailwind.css
    node_modules/@hotwired/stimulus/dist/stimulus.js
  ] + Dir.glob("app/javascript/poetry/core/**/*.js", base: core).sort

  lines = files.map do |rel|
    path = core.join(rel)
    "poetry-core/#{rel} #{path.exist? ? Digest::SHA256.file(path).hexdigest : "absent"}"
  end
  require "tailwindcss/ruby"
  lines << "tailwindcss-ruby #{Gem.loaded_specs["tailwindcss-ruby"]&.version || "absent"}"
  lines.join("\n") << "\n"
end

def poetry_ui_golden_manifest_path
  Poetry::Ui.root.join("test/visual_baselines/.inputs_manifest")
end

# The goldens are blessed against the sibling poetry-core checkout (the
# Gemfile path source). Against the released gem the render inputs differ
# by construction between core releases, so the drift check only carries
# meaning side by side; CI and lone clones get a skip, not a red gate.
def poetry_ui_core_sibling?
  spec = Bundler.definition.specs.find { |s| s.name == "poetry-core" }
  spec&.source.is_a?(Bundler::Source::Path)
end

namespace :goldens do
  desc "Verify poetry-core's render inputs (tokens/vendor CSS, controllers JS, stimulus dist, " \
       "tailwind version) still match what the visual goldens were blessed under - cheap, " \
       "no Chrome; a full green rake test:visual re-stamps the manifest"
  task :verify_inputs do
    poetry_ui_boot!

    unless poetry_ui_core_sibling?
      puts "goldens: poetry-core resolves to the released gem #{Poetry::Core::VERSION} here, not the sibling " \
           "checkout the goldens are blessed against - inputs check skipped (it runs side by side; " \
           "a full rake test:visual re-stamps)"
      next
    end

    stamp = poetry_ui_golden_manifest_path
    unless stamp.exist?
      abort "goldens: no input manifest at #{stamp} - run a full bundle exec rake test:visual (Chrome) to stamp it"
    end

    expected = stamp.read.lines.to_h { |line| line.chomp.split(" ", 2) }
    actual = poetry_ui_golden_input_manifest.lines.to_h { |line| line.chomp.split(" ", 2) }

    drifted = (expected.keys | actual.keys).filter_map do |key|
      next if expected[key] == actual[key]

      status = if expected[key].nil? then "new input"
               elsif actual[key].nil? then "removed"
               else "changed"
               end
      "#{key}: #{status}"
    end

    unless drifted.empty?
      abort <<~MSG
        goldens: poetry-core render inputs changed since the goldens were last blessed:
          #{drifted.join("\n  ")}
        The preview stylesheet/controllers compile from poetry-core at run time, so
        these changes can move golden pixels with no poetry-ui commit. Run a FULL
        bundle exec rake test:visual (needs Chrome): a green walk re-stamps this
        manifest automatically; regressions mean the core change moved pixels -
        review and re-bless deliberately (VISUAL_REBASELINE=1, or delete the stale
        goldens and re-run).
      MSG
    end

    puts "goldens: render inputs match the blessed manifest (#{actual.size} inputs)"
  end
end

# Pixel tolerance when the byte-compare misses: identical dimensions and at
# most this fraction of differing pixels still passes (sub-pixel AA jitter).
POETRY_VISUAL_PIXEL_TOLERANCE = 0.001

# Per-file overrides for KNOWN nondeterministic renders - each entry
# carries its reason; anything else rides the global tolerance. (The one
# historical entry - dialog--default.png at 0.005, blamed on animation
# timing - was really the command/dialog name shadow above: two pages
# alternating against one baseline. Removed with the naming fix.)
POETRY_VISUAL_TOLERANCES = {}.freeze

def poetry_ui_visual_diff(baseline_path, candidate_path)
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
