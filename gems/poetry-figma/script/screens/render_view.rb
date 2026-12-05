# frozen_string_literal: true

# A view read back from a Figma screen, rendered as the app would: the ERB
# in the screen capture's page (its fonts, the theme compiled with the view
# as a source, so its Tailwind classes exist), at the screen's width, shot
# at 2x for parity with Figma's export of the screen.
#
#   cd gems/poetry-ui && bundle exec ruby ../poetry-figma/script/screens/render_view.rb \
#     ../poetry-figma/tmp/views/pricing.html.erb ../poetry-figma/tmp/views/rendered/pricing.png [--width 1440]

ENV["RAILS_ENV"] ||= "test"
require_relative "../../../poetry-ui/test/dummy/config/environment"
require_relative "../../lib/poetry/figma"
require "capybara/cuprite"
require "fileutils"
require "rack"

WIDTH = Integer((index = ARGV.index("--width")) ? ARGV.slice!(index, 2).last : "1440")
source, out = ARGV
abort "render_view.rb <view.html.erb> <out.png> [--width 1440]" unless source && out

FIGMA = File.expand_path("../..", __dir__)
WORK = File.join(FIGMA, "tmp/views/page")
FONTS = File.join(FIGMA, "tmp/fonts")
FileUtils.mkdir_p(WORK)
Poetry::Figma::Fonts.install(FONTS)

require "rake"
load Poetry::Ui.root.join("rakelib/css.rake").to_s
Rails.application.eager_load!
CSS = poetry_ui_compile_tailwind(extra_sources: poetry_ui_preview_sources + [File.expand_path(source)])

page = <<~HTML
  <style>
    #{Poetry::Figma::Fonts.css("/pf/fonts")}
    :root { --font-sans: "Inter", sans-serif; }
    *, *::before, *::after { transition: none !important; animation: none !important; }
    html, body { font-family: var(--font-sans); margin: 0; }
    .pf-screen { background: var(--background); color: var(--foreground); }
  </style>
  <div class="pf-screen" style="width: #{WIDTH}px;">#{File.read(source)}</div>
HTML
html = ApplicationController.render(inline: page, layout: "component_preview")
File.write(File.join(WORK, "view.html"), html)

app = Rack::Builder.new do
  map("/pf/fonts") { run Rack::Files.new(FONTS) }
  map("/pf") { run Rack::Files.new(WORK) }
  map("/assets/poetry.css") { run ->(_env) { [200, { "content-type" => "text/css" }, [CSS]] } }
  run Rails.application
end.to_app
Capybara.register_driver(:poetry_figma_view) do |rack|
  Capybara::Cuprite::Driver.new(rack, window_size: [WIDTH, 900], headless: true, timeout: 60, process_timeout: 30)
end
Capybara.server = :puma, { Silent: true }
session = Capybara::Session.new(:poetry_figma_view, app)
browser = session.driver.browser
browser.page.command("Emulation.setEmulatedMedia",
                     features: [{ "name" => "prefers-reduced-motion", "value" => "reduce" }])
session.visit("/pf/view.html")
50.times do
  sleep 0.1
  break if browser.evaluate("document.fonts.check('16px Inter') && !!document.documentElement.dataset.poetryReady")
end
height = browser.evaluate("Math.ceil(document.documentElement.scrollHeight)").to_i
browser.page.set_viewport(width: WIDTH, height: [height, 900].max, scale_factor: 2)
FileUtils.mkdir_p(File.dirname(out))
browser.screenshot(path: out, selector: ".pf-screen")
puts "rendered #{source} at #{WIDTH} to #{out}"
Capybara.reset_sessions!
