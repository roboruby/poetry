# frozen_string_literal: true

# The round trip's last step: renders ERB read back from a Figma design in
# the real app (poetry-ui's test host stands in for it), with the same
# Inter the library uses, and saves Chrome's picture of it at 2x.
#
#   cd gems/poetry-ui && bundle exec ruby ../poetry-figma/script/spike/render_erb.rb <in.html.erb> <out.png>

ENV["RAILS_ENV"] ||= "test"
require_relative "../../../poetry-ui/test/dummy/config/environment"
require "capybara/cuprite"
require "fileutils"
require "rack"

source, out = ARGV
abort "render_erb.rb <in.html.erb> <out.png>" unless source && out

FIGMA = File.expand_path("../..", __dir__)
SPIKE = File.join(FIGMA, "tmp/spike")
require_relative "../../lib/poetry/figma/fonts"
Poetry::Figma::Fonts.install(File.join(SPIKE, "fonts"))
page_erb = <<~HTML
  <style>
    #{Poetry::Figma::Fonts.css("/pf/fonts")}
    :root { --font-sans: "Inter", sans-serif; }
    html, body { font-family: var(--font-sans); }
  </style>
  <link rel="stylesheet" href="/pf/pages/roundtrip.css">
  <style>
    /* The second build's preflight resets border colors; put back the base rule a host's single build keeps. */
    @layer base {
      *, ::after, ::before, ::backdrop, ::file-selector-button { border-color: var(--border); }
    }
  </style>
  <div id="pf-root" style="display: inline-block">#{File.read(source)}</div>
HTML
html = ApplicationController.render(inline: page_erb, layout: "component_preview")
FileUtils.mkdir_p(File.join(SPIKE, "pages"))
File.write(File.join(SPIKE, "pages/roundtrip.html"), html)

# The test host's stylesheet is precompiled from Poetry's own templates, so
# it lacks utilities only this ERB uses (w-[440px], say). A host's Tailwind
# build scans its views; this does the same with poetry-ui's own compile,
# the ERB added as a source.
require "rake"
load Poetry::Ui.root.join("rakelib/css.rake").to_s
css = poetry_ui_compile_tailwind(extra_sources: poetry_ui_preview_sources + [File.expand_path(source)])
File.write(File.join(SPIKE, "pages/roundtrip.css"), css)

app = Rack::Builder.new do
  map("/pf") { run Rack::Files.new(SPIKE) }
  run Rails.application
end.to_app
Capybara.register_driver(:poetry_figma) do |rack|
  Capybara::Cuprite::Driver.new(rack, window_size: [1000, 1400], headless: true, timeout: 60, process_timeout: 30)
end
Capybara.server = :puma, { Silent: true }
session = Capybara::Session.new(:poetry_figma, app)
browser = session.driver.browser
browser.page.command("Emulation.setEmulatedMedia",
                     features: [{ "name" => "prefers-reduced-motion", "value" => "reduce" }])
session.visit("/pf/pages/roundtrip.html")
browser.execute("document.fonts.load('16px Inter'); document.fonts.load('600 16px Inter')")
abort "Inter never loaded" unless 50.times.any? do
  sleep 0.1
  browser.evaluate("document.fonts.status === 'loaded' && document.fonts.check('16px Inter')")
end
# The view is drawn at rest. The preview layout stills nothing under reduced
# motion any more, so what a stylesheet still runs is cancelled here, as the
# picture walks cancel it: a spinner is drawn unturned.
browser.execute("for (const animation of document.getAnimations()) " \
                "if (animation instanceof CSSAnimation || animation instanceof CSSTransition) animation.cancel()")
browser.page.set_viewport(width: 1000, height: 1400, scale_factor: 2)
browser.screenshot(path: out, selector: "#pf-root > :first-child")
puts "rendered #{out}"
Capybara.reset_sessions!
