# frozen_string_literal: true

# P2, the whole library: every component in the host's registry, every
# combination of its style axes, rendered from the component's own previews
# through the real theme, read back through Chrome and compiled into one
# Figma build plan. Nothing in it is written per component.
#
# Runs inside a Rails app's bundle; poetry-ui's test host stands in for one:
#
#   cd gems/poetry-ui && bundle exec ruby ../poetry-figma/script/library/capture.rb [component ...]
#
# Writes, under gems/poetry-figma/tmp/library/:
#   plan.json      the build plan
#   report.json    per component: the example used, variants built and dropped, warnings
#   chrome/*.png   each variant at 2x, named like the plugin's exports
#   facts.json, pages/*.html

ENV["RAILS_ENV"] ||= "test"
require_relative "../../../poetry-ui/test/dummy/config/environment"
require_relative "../../lib/poetry/figma"
require "capybara/cuprite"
require "fileutils"
require "rack"
require "rack/mock"
require "yaml"

FIGMA = File.expand_path("../..", __dir__)
OUT = File.join(FIGMA, "tmp/library")
FONT = File.join(OUT, "fonts/InterVariable.woff2")
FileUtils.mkdir_p(%w[pages chrome fonts].map { |dir| File.join(OUT, dir) })
FileUtils.rm_f(Dir[File.join(OUT, "chrome/*.png")])
spike_font = File.join(FIGMA, "tmp/spike/fonts/InterVariable.woff2")
FileUtils.cp(spike_font, FONT) if !File.exist?(FONT) && File.exist?(spike_font)
system("curl", "-fsSL", "-o", FONT, "https://rsms.me/inter/font-files/InterVariable.woff2", exception: true) unless
  File.exist?(FONT)

# Components the library does not build (yet): icons are their own
# components, and these render nothing a static frame can hold.
SKIP = %w[poetry/ui/icon poetry/ui/deferred poetry/ui/toaster poetry/ui/toast_trigger].freeze
# Components that need room to lay out.
WIDE = %w[calendar carousel composer data_table markdown menubar message_scroller navigation_menu pagination
          questionnaire resizable sidebar table timeline trace typeset tree].freeze
ONLY = ARGV.map { |name| name.start_with?("poetry/") ? name : "poetry/ui/#{name}" }

# --- the capture hooks: in this process only, never in an app's pages ------

# Icons say their name, so the library names them exactly.
module PoetryFigmaIconName
  def render_in(...)
    super.to_s.sub("<svg", %(<svg data-icon="#{name}")).html_safe
  end
end
Poetry::Ui::Icon::Component.prepend(PoetryFigmaIconName)

# A preview renders with the style axes the library asks for.
$poetry_figma_overrides = nil
$poetry_figma_props_log = nil
module PoetryFigmaOverrides
  def render_component(component_or_props = nil, &)
    if $poetry_figma_overrides && !component_or_props.is_a?(ViewComponent::Base)
      component_or_props = (component_or_props || {}).merge($poetry_figma_overrides)
    end
    $poetry_figma_props_log << component_or_props if $poetry_figma_props_log && component_or_props.is_a?(Hash)
    super
  end
end
Poetry::Core::Preview::Base.prepend(PoetryFigmaOverrides)

FONT_CSS = <<~HTML
  <style>
    @font-face { font-family: "Inter"; src: url("/pf/fonts/InterVariable.woff2") format("woff2");
                 font-weight: 100 900; font-style: normal; }
    :root { --font-sans: "Inter", sans-serif; }
    html, body { font-family: var(--font-sans); }
    .pf-page { display: flex; flex-direction: column; align-items: flex-start; gap: 24px; padding: 24px; }
  </style>
HTML

# --- the registry, and each slot's signature --------------------------------

registry = YAML.unsafe_load_file(Poetry::Ui.root.join("config/component_registry.yml")).fetch("components")
slots = registry.to_h do |path, entry|
  klass = entry["class_name"].to_s.safe_constantize
  info = (klass.respond_to?(:registered_slots) ? klass.registered_slots : {}).to_h do |name, slot|
    kind = if slot[:renderable] == Poetry::Ui::Icon::Component then "icon"
           elsif slot[:renderable_function] then "lambda"
           else "block"
           end
    params = slot[:renderable_function] ? slot[:renderable_function].parameters : []
    [name.to_s, { "many" => slot[:collection] ? true : false, "kind" => kind,
                  "required" => params.filter_map { |type, param| param.to_s if type == :keyreq },
                  "keywords" => params.filter_map { |type, param| param.to_s if %i[keyreq key].include?(type) } }]
  end
  [path, info]
end
library = Poetry::Figma::Library.new(registry: registry, slots: slots, skip: SKIP)
components = library.components
components.select! { |component| ONLY.include?(component["path"]) } unless ONLY.empty?

# --- rendering previews in-process ------------------------------------------

MOCK = Rack::MockRequest.new(Rails.application)

def render_preview(path, example, overrides, options = {})
  # Axis values are symbols; option values (a sentinel string, say) pass as they are.
  merged = overrides.to_h { |axis, value| [axis.to_sym, value.to_sym] }.merge(options.transform_keys(&:to_sym))
  $poetry_figma_overrides = merged.empty? ? nil : merged
  response = MOCK.get("/previews/#{path}/#{example}")
  return nil unless response.status == 200

  response.body[%r{<body[^>]*>(.*)</body>}m, 1]
rescue StandardError
  nil
ensure
  $poetry_figma_overrides = nil
end

# Which string options draw visible text, and where: each option is rendered
# once with a sentinel value, and the sentinel is looked for in the page - as a
# placeholder, or as text inside a named part. Nothing is written per component.
def option_parts(path, example, props, entry)
  names = Array(entry["options"]).select { |option| option["type"] == "string" }.map { |option| option["name"] }
  names.filter_map do |name|
    sentinel = "Pfz#{name.delete("_")}q"
    body = render_preview(path, example, props, name => sentinel)
    next unless body&.include?(sentinel)

    if body.include?(%(placeholder="#{sentinel}"))
      [name, "placeholder"]
    elsif (position = body =~ />[^<]*#{sentinel}/)
      part = body[0...position].scan(/data-slot="([^"]+)"/).flatten.last
      [name, part] if part
    end
  end.to_h
end

# Where a many-slot's items land: while discovery is on, the slot's with_<item>
# hands every string keyword a sentinel and its block a sentinel too, and the
# sentinels are looked for in the page. Off, the hook passes everything through.
$poetry_figma_item_sentinels = false
def hook_items(klass, slot)
  item = slot.to_s.singularize
  hook = Module.new do
    define_method("with_#{item}") do |*args, **keywords, &block|
      return super(*args, **keywords, &block) unless $poetry_figma_item_sentinels

      keywords = keywords.to_h { |key, value| [key, value.is_a?(String) ? "Pfk#{key.to_s.delete("_")}q" : value] }
      super(*args, **keywords) { "Pfkcontentq" }
    end
  end
  klass.prepend(hook)
end

def item_parts(path, example, props, slots, dashed)
  slots.select { |_, slot| slot["many"] }.to_h do |name, slot|
    item = name.singularize
    $poetry_figma_item_sentinels = true
    body = render_preview(path, example, props)
    $poetry_figma_item_sentinels = false
    found = { "item" => "#{dashed}-#{item.tr("_", "-")}", "method" => "with_#{item}",
              "required" => slot["required"], "keywords" => {} }
    if body
      (slot["keywords"] + ["content"]).each do |keyword|
        sentinel = "Pfk#{keyword.delete("_")}q"
        position = body =~ />[^<]*#{sentinel}/
        part = position && body[0...position].scan(/data-slot="([^"]+)"/).flatten.last
        found["keywords"][keyword] = part if part
      end
    end
    [name, found]
  end
end

# Whether the component's root in the rendered body carries every axis value asked for.
def applied?(body, dir, props)
  tag = body.to_s[/<[a-z0-9-]+\s[^>]*data-component="#{dir}"[^>]*>/]
  return false unless tag

  props.all? do |axis, value|
    found = tag[/\sdata-#{axis}="([^"]*)"/, 1]
    found.nil? || found == value
  end
end

slots.each do |path, info|
  klass = registry.dig(path, "class_name").to_s.safe_constantize
  info.each { |name, slot| hook_items(klass, name) if klass && slot["many"] && slot["kind"] == "lambda" }
end

report = {}
pages = components.filter_map do |component|
  path = component["path"]
  dir = component["dir"]
  preview = ViewComponent::Preview.all.find { |candidate| candidate.preview_name.chomp("/") == path }
  examples = preview ? preview.examples.map(&:to_s) : []
  if examples.empty?
    report[path] = { "skipped" => "no preview" }
    next
  end

  ordered = (examples.include?("default") ? ["default"] : []) + (examples - ["default"])
  if component["axes"].empty?
    # A lone component takes the example that draws the most of its parts.
    bodies = ordered.filter_map { |example| (body = render_preview(path, example, {})) && [example, body] }
    best = bodies.max_by do |example, body|
      [body.scan(/data-slot="([^"]+)"/).flatten.uniq.length, example == "default" ? 1 : 0]
    end
    rendered = best ? [[component["variants"].first, best[0], best[1]]] : []
  else
    rendered = component["variants"].filter_map do |variant|
      hit = nil
      ordered.each do |example|
        body = render_preview(path, example, variant["props"])
        next unless body && applied?(body, dir, variant["props"])

        hit = [variant, example, body]
        break
      end
      hit
    end
  end
  built = rendered.map(&:first)
  dropped = component["variants"] - built
  report[path] = { "examples" => rendered.map { |_, example, _| example }.uniq, "variants" => built.length,
                   "dropped" => dropped.map { |variant| variant["key"] } }
  next if rendered.empty?

  component["variants"] = built
  first_variant, first_example, = rendered.first
  component["option_parts"] = option_parts(path, first_example, first_variant["props"], registry.fetch(path))
  component["item_parts"] = item_parts(path, first_example, first_variant["props"], slots.fetch(path, {}),
                                       dir.tr("_", "-"))
  $poetry_figma_props_log = []
  render_preview(path, first_example, first_variant["props"])
  logged = $poetry_figma_props_log.first || {}
  $poetry_figma_props_log = nil
  component["example_props"] = logged.to_h { |key, value| [key.to_s, value.inspect] }
  report[path]["options"] = component["option_parts"]
  report[path]["items"] = component["item_parts"]
  width = WIDE.include?(dir) ? 760 : 480
  cells = rendered.each_with_index.map do |(variant, _, body), index|
    %(<div class="pf-cell" data-pf-component="#{dir}" data-pf-index="#{dir}-#{index}" ) +
      %(data-pf-cell="#{variant["key"]}" style="width: #{width}px;">#{body}</div>)
  end
  html = ApplicationController.render(html: "#{FONT_CSS}<div class=\"pf-page\">#{cells.join("\n")}</div>".html_safe,
                                      layout: "component_preview")
  File.write(File.join(OUT, "pages/#{dir}.html"), html)
  component
end

# --- reading every page through Chrome --------------------------------------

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
pages.each do |component|
  dir = component["dir"]
  begin
    session.visit("/pf/pages/#{dir}.html")
    browser.execute("document.fonts.load('16px Inter'); document.fonts.load('500 16px Inter')")
    50.times do
      sleep 0.1
      break if browser.evaluate("document.fonts.check('16px Inter') && !!document.documentElement.dataset.poetryReady")
    end
    page = browser.page
    facts[component["path"]] = Poetry::Figma::Capture.new(page).read(token_names.map { |entry| entry[:name] })
    height = browser.evaluate("Math.ceil(document.documentElement.scrollHeight)").to_i
    page.set_viewport(width: 1400, height: [height, 1000].max, scale_factor: 2)
    component["variants"].each_with_index do |variant, index|
      selector = %([data-pf-index="#{dir}-#{index}"] [data-component="#{dir}"])
      browser.screenshot(path: File.join(OUT, "chrome", Poetry::Figma::Library.png_name(dir, variant["key"])),
                         selector: selector)
    rescue StandardError => e
      (report[component["path"]]["errors"] ||= []) << "screenshot #{variant["key"]}: #{e.class}"
    end
    page.set_viewport(width: 1400, height: 1000, scale_factor: 1)
  rescue StandardError => e
    report[component["path"]]["errors"] = ["capture: #{e.class}: #{e.message[0, 200]}"]
  end
end
File.write(File.join(OUT, "facts.json"), JSON.generate(facts))

# --- compiling ----------------------------------------------------------------

built = pages.select { |component| facts[component["path"]] }
probe = facts.values.first.fetch("tokens")
color_collection = Poetry::Figma::Tokens.color_collection(token_names, probe.fetch("colors"))
colors = color_collection["variables"].to_h { |variable| [variable["name"], variable["values"]] }
radius_names = Poetry::Figma::Tokens.radius_names(File.read(File.join(Poetry::Core.root, "tokens/tailwind-theme.css")))

roots = built.to_h do |component|
  cells = facts[component["path"]]["cells"]
  [component["path"], component["variants"].map do |variant|
    cells.find do |cell|
      cell["key"] == variant["key"]
    end&.dig("root")
  end]
end
derived = built.to_h do |component|
  [component["path"], library.derive_all(component, roots[component["path"]].compact)]
end

# Leaves first: a component is compiled after every component it nests.
deps = built.to_h do |component|
  nested = []
  stack = roots[component["path"]].compact.dup
  until stack.empty?
    el = stack.pop
    title = el.dig("attrs", "data-component")
    nested << "poetry/ui/#{title}" if title && title != component["dir"] && title != "icon"
    stack.concat(Array(el["children"]).select { |child| child["kind"] == "element" })
  end
  [component["path"], nested.uniq & built.map { |entry| entry["path"] }]
end
order = []
pending = built.map { |component| component["path"] }
until pending.empty?
  ready = pending.select { |path| (deps[path] - order).empty? }
  ready = [pending.first] if ready.empty?
  order.concat(ready)
  pending -= ready
end

text_properties = derived.transform_values do |found|
  found.dig("code", "texts").find { |_, hint| hint["to"] == "content" }&.first
end
compiler = Poetry::Figma::Compiler.new(
  colors: colors, spacing: Poetry::Figma::Tokens.pixels(probe["spacing"]),
  radius: Poetry::Figma::Tokens.pixels(probe["radius"]), radius_names: radius_names,
  components: built.to_h { |component| [component["path"], component["axes"].map { |axis| axis["name"] }] },
  text_properties: text_properties
)

plan = Poetry::Figma::Plan.new(theme: "default", poetry: Poetry::Figma::VERSION)
order.each do |path|
  component = built.find { |entry| entry["path"] == path }
  before = compiler.warnings.length
  variants = component["variants"].each_with_index.filter_map do |variant, index|
    root = roots[path][index]
    root && { "props" => variant["props"],
              "tree" => compiler.variant(root, roles: derived[path]["roles"], self_path: path) }
  rescue StandardError => e
    (report[path]["errors"] ||= []) << "compile #{variant["key"]}: #{e.class}: #{e.message[0, 160]}"
    nil
  end
  report[path]["warnings"] = compiler.warnings[before..].uniq
  report[path]["properties"] = derived[path]["properties"].map { |property| "#{property["name"]}:#{property["type"]}" }
  next if variants.empty?

  plan.component(id: path, name: component["name"], axes: component["axes"], variants: variants,
                 description: "#{component["description"]}\n\nIn ERB: #{component["helper"]}",
                 docs: "https://poetryui.com/components/#{component["dir"].tr("_", "-")}",
                 properties: derived[path]["properties"], code: derived[path]["code"])
end
plan.collection(color_collection)
plan.collection(Poetry::Figma::Tokens.size_collection(compiler.sizes))
plan.text_styles(compiler.text_styles)
plan.icons(compiler.icons)
plan.warnings(compiler.warnings.uniq)
File.write(File.join(OUT, "plan.json"), plan.to_json)
File.write(File.join(OUT, "report.json"), JSON.pretty_generate(report))

summary = plan.to_h
puts "plan #{summary["hash"]}: #{summary["components"].length} components, " \
     "#{summary["components"].sum { |c| c["variants"].length }} variants, #{compiler.sizes.length} sizes, " \
     "#{compiler.text_styles.length} text styles, #{compiler.icons.length} icons, #{summary["warnings"].length} warnings"
puts "skipped or empty: #{report.select { |_, r| r["skipped"] || r["variants"].to_i.zero? }.keys.join(", ")}"
puts "with dropped variants: #{report.select do |_, r|
  Array(r["dropped"]).any?
end.map { |k, r| "#{k}(#{r["dropped"].length})" }.join(", ")}"
puts "with errors: #{report.select { |_, r| r["errors"] }.keys.join(", ")}"
Capybara.reset_sessions!
