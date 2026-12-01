# frozen_string_literal: true

# P4, screens: a page of the app into Figma as a frame of the library's
# instances. The page is rendered in the test host (a Poetry block stands in
# for a view of the app), read through Chrome at a breakpoint, and compiled
# against the library's plan by Poetry::Figma::ScreenCompiler: every Poetry
# component becomes an instance of the library's component carrying the
# page's content in its properties and slots; the page's own markup becomes
# auto-layout frames.
#
#   cd gems/poetry-ui && bundle exec ruby ../poetry-figma/script/screens/capture.rb pricing \
#     [--width 1440] [--library ../poetry-figma/tmp/library/plan.json]
#
# Writes, under gems/poetry-figma/tmp/screens/<name>-<width>/:
#   plan.json      the screen, with the variables, text styles and icons it uses
#   report.json    the components placed as instances, and those kept as layers with why
#   chrome/<name>.png   the page at 2x, for parity with Figma's export

ENV["RAILS_ENV"] ||= "test"
require_relative "../../../poetry-ui/test/dummy/config/environment"
require_relative "../../lib/poetry/figma"
require "capybara/cuprite"
require "fileutils"
require "rack"

FIGMA = File.expand_path("../..", __dir__)
WIDTH = Integer((index = ARGV.index("--width")) ? ARGV.slice!(index, 2).last : "1440")
LIBRARY = (index = ARGV.index("--library")) ? ARGV.slice!(index, 2).last : File.join(FIGMA, "tmp/library/plan.json")
NAME = ARGV.shift || abort("capture.rb <block name> [--width 1440] [--library plan.json]")
TEMPLATE = Poetry::Ui.root.join("lib/generators/poetry/block/templates/#{NAME}.html.erb")
abort "no block #{NAME}" unless TEMPLATE.exist?

library = JSON.parse(File.read(LIBRARY))
THEME = library.fetch("theme")
MODE = library.fetch("mode", "light")
OUT = File.join(FIGMA, "tmp/screens/#{NAME}-#{WIDTH}")
FileUtils.mkdir_p(%w[pages chrome].map { |dir| File.join(OUT, dir) })
FONTS = File.join(FIGMA, "tmp/fonts")
Poetry::Figma::Fonts.install(FONTS)

require "rake"
load Poetry::Ui.root.join("rakelib/css.rake").to_s
Rails.application.eager_load!
THEME_CSS = poetry_ui_compile_tailwind(theme: THEME, extra_sources: poetry_ui_preview_sources)

# Icons say their name, so a screen's icons are the library's (in this process only).
module PoetryFigmaIconName
  def render_in(...)
    super.to_s.sub("<svg", %(<svg data-icon="#{name}")).html_safe
  end
end
Poetry::Ui::Icon::Component.prepend(PoetryFigmaIconName)

FONT_CSS = <<~HTML.freeze
  <style>
    #{Poetry::Figma::Fonts.css("/pf/fonts")}
    :root { --font-sans: "Inter", sans-serif; }
    *, *::before, *::after { transition: none !important; animation: none !important; }
    html, body { font-family: var(--font-sans); margin: 0; }
    .pf-screen { background: var(--background); color: var(--foreground); }
  </style>
HTML

# The block as a page of the app: one cell holding the page at the breakpoint's width.
block = ApplicationController.render(inline: TEMPLATE.read, layout: false)
html = ApplicationController.render(
  html: (%(#{FONT_CSS}<div data-pf-cell="#{NAME}"><div class="pf-screen" style="width: #{WIDTH}px;">) +
         %(#{block}</div></div>)).html_safe,
  layout: "component_preview"
)
html = html.sub(/<html([^>]*)>/) { %(<html#{Regexp.last_match(1)} class="dark">) } if MODE == "dark"
File.write(File.join(OUT, "pages/#{NAME}.html"), html)

app = Rack::Builder.new do
  map("/pf/fonts") { run Rack::Files.new(FONTS) }
  map("/pf") { run Rack::Files.new(OUT) }
  map("/assets/poetry.css") { run ->(_env) { [200, { "content-type" => "text/css" }, [THEME_CSS]] } }
  run Rails.application
end.to_app
Capybara.register_driver(:poetry_figma_screen) do |rack|
  Capybara::Cuprite::Driver.new(rack, window_size: [WIDTH, 900], headless: true, timeout: 60, process_timeout: 30)
end
Capybara.server = :puma, { Silent: true }
session = Capybara::Session.new(:poetry_figma_screen, app)
browser = session.driver.browser
browser.page.command("Emulation.setEmulatedMedia",
                     features: [{ "name" => "prefers-reduced-motion", "value" => "reduce" }])
token_names = Poetry::Figma::Tokens.color_names(File.read(File.join(Poetry::Core.root, "tokens/tokens.css")))

session.visit("/pf/pages/#{NAME}.html")
browser.execute("document.fonts.load('16px Inter'); document.fonts.load('500 16px Inter'); " \
                "document.fonts.load('600 16px Inter')")
50.times do
  sleep 0.1
  break if browser.evaluate("document.fonts.check('16px Inter') && !!document.documentElement.dataset.poetryReady")
end
read = Poetry::Figma::Capture.new(browser.page).read(token_names.map { |entry| entry[:name] }, hidden: true)
root = read.fetch("cells").first.fetch("root")
height = browser.evaluate("Math.ceil(document.documentElement.scrollHeight)").to_i
browser.page.set_viewport(width: WIDTH, height: [height, 900].max, scale_factor: 2)
browser.screenshot(path: File.join(OUT, "chrome", "#{NAME}.png"), selector: ".pf-screen")

probe = read.fetch("tokens")
color_collection = Poetry::Figma::Tokens.color_collection(token_names, probe.fetch("colors"), first: MODE)
compiler = Poetry::Figma::ScreenCompiler.new(
  library: library.fetch("components"), mode: MODE,
  colors: color_collection["variables"].to_h { |variable| [variable["name"], variable["values"]] },
  spacing: Poetry::Figma::Tokens.pixels(probe["spacing"]), radius: Poetry::Figma::Tokens.pixels(probe["radius"]),
  radius_names: Poetry::Figma::Tokens.radius_names(File.read(File.join(Poetry::Core.root, "tokens/tailwind-theme.css")))
)
tree = compiler.screen(root)
tree["name"] = NAME.tr("_", " ").capitalize

plan = Poetry::Figma::Plan.new(theme: THEME, poetry: Poetry::Figma::VERSION, mode: MODE)
plan.collection(color_collection)
plan.collection(Poetry::Figma::Tokens.size_collection(compiler.sizes))
plan.text_styles(compiler.text_styles)
plan.icons(compiler.icons)
plan.warnings(compiler.warnings.uniq)
plan.screen(id: "screen/#{NAME}@#{WIDTH}", name: "#{tree["name"]} · #{WIDTH}", width: WIDTH, tree: tree)
File.write(File.join(OUT, "plan.json"), plan.to_json)
report = { "placed" => compiler.placed.tally, "layers" => compiler.misses.tally, "warnings" => compiler.warnings.uniq }
File.write(File.join(OUT, "report.json"), JSON.pretty_generate(report))

puts "screen #{NAME} at #{WIDTH}: #{compiler.placed.length} instances of #{compiler.placed.uniq.length} components, " \
     "#{compiler.misses.length} kept as layers"
compiler.placed.tally.sort.each { |name, count| puts "  instance  #{name} x#{count}" }
compiler.misses.tally.each { |why, count| puts "  layers    #{why} (x#{count})" }
Capybara.reset_sessions!
