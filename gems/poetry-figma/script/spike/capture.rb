# frozen_string_literal: true

# S0, the compiler spike: renders five Poetry components in every variant
# through the real default theme, reads them back through Chrome, and
# writes a Figma build plan plus Chrome's picture of every variant.
#
# It runs inside a Rails app's bundle, the way the finished gem's rake
# task will; poetry-ui's test host stands in for that app:
#
#   cd gems/poetry-ui && bundle exec ruby ../poetry-figma/script/spike/capture.rb
#
# Writes, under gems/poetry-figma/tmp/spike/:
#   plan.json      the build plan the plugin applies
#   facts.json     what Chrome reported, for debugging the compiler
#   chrome/*.png   each variant at 2x, named like the plugin's exports
#   pages/*.html   the rendered pages

ENV["RAILS_ENV"] ||= "test"
require_relative "../../../poetry-ui/test/dummy/config/environment"
require_relative "../../lib/poetry/figma"
require_relative "matrix"
require "capybara/cuprite"
require "fileutils"
require "rack"
require "yaml"

FIGMA = File.expand_path("../..", __dir__)
OUT = File.join(FIGMA, "tmp/spike")
FileUtils.mkdir_p(%w[pages chrome].map { |dir| File.join(OUT, dir) })
FileUtils.rm_f(Dir[File.join(OUT, "chrome/*.png")])
Poetry::Figma::Fonts.install(File.join(OUT, "fonts"))

# Inter for every text, as the Figma library uses it (the default theme
# names no font, and Figma needs a concrete one).
FONT_CSS = <<~HTML.freeze
  <style>
    #{Poetry::Figma::Fonts.css("/pf/fonts")}
    :root { --font-sans: "Inter", sans-serif; }
    html, body { font-family: var(--font-sans); }
    .pf-page { display: flex; flex-direction: column; align-items: flex-start; gap: 24px; padding: 24px; }
  </style>
HTML

registry = YAML.unsafe_load_file(Poetry::Ui.root.join("config/component_registry.yml")).fetch("components")
pages = Spike::MATRIX.map do |component|
  cells = component[:variants].each_with_index.map do |variant, index|
    width = component[:width] ? "width: #{component[:width]}px;" : ""
    %(<div class="pf-cell" data-pf-index="#{component[:id]}-#{index}" data-pf-cell="#{variant[:key]}" ) +
      %(style="#{width}">#{variant[:erb]}</div>)
  end
  erb = "#{FONT_CSS}<div class=\"pf-page\">#{cells.join("\n")}</div>"
  html = ApplicationController.render(inline: erb, layout: "component_preview")
  File.write(File.join(OUT, "pages/#{component[:id]}.html"), html)
  component[:id]
end

app = Rack::Builder.new do
  map("/pf") { run Rack::Files.new(OUT) }
  run Rails.application
end.to_app

Capybara.register_driver(:poetry_figma) do |rack|
  Capybara::Cuprite::Driver.new(rack, window_size: [1400, 1000], headless: true, timeout: 60, process_timeout: 30)
end
Capybara.server = :puma, { Silent: true }
session = Capybara::Session.new(:poetry_figma, app)
browser = session.driver.browser
browser.page.command("Emulation.setEmulatedMedia",
                     features: [{ "name" => "prefers-reduced-motion", "value" => "reduce" }])

token_names = Poetry::Figma::Tokens.color_names(File.read(File.join(Poetry::Core.root, "tokens/tokens.css")))
facts = {}
pages.each do |id|
  session.visit("/pf/pages/#{id}.html")
  browser.execute("document.fonts.load('16px Inter'); document.fonts.load('500 16px Inter')")
  ready = 50.times.any? do
    sleep 0.1
    browser.evaluate("document.fonts.status === 'loaded' && document.fonts.check('16px Inter')")
  end
  abort "Inter never loaded on #{id}" unless ready

  # Every variant is read at rest. The preview layout stills nothing under
  # reduced motion any more, so what a stylesheet still runs is cancelled
  # here, as the picture walks cancel it: a spinner is read unturned.
  browser.execute("for (const animation of document.getAnimations()) " \
                  "if (animation instanceof CSSAnimation || animation instanceof CSSTransition) animation.cancel()")
  page = browser.page
  facts[id] = Poetry::Figma::Capture.new(page).read(token_names.map { |entry| entry[:name] })
  height = browser.evaluate("Math.ceil(document.documentElement.scrollHeight)").to_i
  page.set_viewport(width: 1400, height: [height, 1000].max, scale_factor: 2)
  component = Spike::MATRIX.find { |entry| entry[:id] == id }
  component[:variants].each_with_index do |variant, index|
    selector = %([data-pf-index="#{id}-#{index}"] > :first-child)
    browser.screenshot(path: File.join(OUT, "chrome", Spike.png_name(id, variant[:key])), selector: selector)
  end
  page.set_viewport(width: 1400, height: 1000, scale_factor: 1)
end
File.write(File.join(OUT, "facts.json"), JSON.pretty_generate(facts))

# --- compile ---------------------------------------------------------------

probe = facts.values.first.fetch("tokens")
colors_probed = probe.fetch("colors")
color_collection = Poetry::Figma::Tokens.color_collection(token_names, colors_probed)
colors = color_collection["variables"].to_h { |variable| [variable["name"], variable["values"]] }
radius_names = Poetry::Figma::Tokens.radius_names(File.read(File.join(Poetry::Core.root, "tokens/tailwind-theme.css")))
built = Spike::MATRIX.reject { |entry| entry[:icons_only] }.map { |entry| entry[:path] }
icon_shapes = facts.fetch("icons").fetch("cells").to_h do |cell|
  [Poetry::Figma::Compiler.shape(cell.dig("root", "svg")), cell["key"].delete_prefix("icon=")]
end
compiler = Poetry::Figma::Compiler.new(
  colors: colors, spacing: Poetry::Figma::Tokens.pixels(probe["spacing"]), radius: Poetry::Figma::Tokens.pixels(probe["radius"]),
  radius_names: radius_names, components: built, icon_shapes: icon_shapes
)

plan = Poetry::Figma::Plan.new(theme: "default", poetry: Poetry::Figma::VERSION)
Spike::MATRIX.each do |component|
  next if component[:icons_only]

  cells = facts.fetch(component[:id]).fetch("cells")
  variants = component[:variants].map do |variant|
    cell = cells.find { |entry| entry["key"] == variant[:key] } || abort("no cell #{variant[:key]}")
    { "props" => variant[:props],
      "tree" => compiler.variant(cell["root"], roles: component[:roles], self_path: component[:path]) }
  end
  entry = registry.fetch(component[:path])
  plan.component(id: component[:path], name: component[:name], axes: component[:axes], variants: variants,
                 description: "#{entry["description"]}\n\nIn ERB: #{component[:usage]}",
                 docs: "https://poetryui.com/components/#{component[:id]}", properties: component[:properties],
                 code: component[:code])
end
icon_cells = facts.fetch("icons").fetch("cells")
icon_cells.each { |cell| compiler.variant(cell["root"]) }

plan.collection(color_collection)
plan.collection(Poetry::Figma::Tokens.size_collection(compiler.sizes))
plan.text_styles(compiler.text_styles)
plan.icons(compiler.icons)
plan.warnings(compiler.warnings.uniq)
File.write(File.join(OUT, "plan.json"), plan.to_json)

summary = plan.to_h
puts "plan #{summary["hash"]}: #{summary["components"].sum { |c| c["variants"].length }} variants in " \
     "#{summary["components"].length} components, #{color_collection["variables"].length} colors, " \
     "#{compiler.sizes.length} sizes, #{compiler.text_styles.length} text styles, #{compiler.icons.length} icons"
puts "chrome renders: #{Dir[File.join(OUT, "chrome/*.png")].length}"
unless summary["warnings"].empty?
  puts("warnings (#{summary["warnings"].length}):", summary["warnings"].map do |line|
    "  #{line}"
  end)
end
Capybara.reset_sessions!
