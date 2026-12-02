# frozen_string_literal: true

# P2, the whole library: every component in the host's registry, every
# combination of its style axes, rendered from the component's own previews
# through the real theme, read back through Chrome and compiled into one
# Figma build plan. Nothing in it is written per component.
#
# Runs inside a Rails app's bundle; poetry-ui's test host stands in for one:
#
#   cd gems/poetry-ui && bundle exec ruby ../poetry-figma/script/library/capture.rb \
#     [--theme <name>] [--mode light|dark] [--overrides <css>] [--name <library>] [--out <dir>] [component ...]
#
# A theme and mode make a file of their own (Starter allows one variable
# mode): the theme's own Tailwind build stands in for the host's
# stylesheet, and dark mode puts .dark on the page. --overrides adds a
# host's design-overrides.css (what poetry:figma:import writes) after the
# theme, where the host's Tailwind entry loads it. --name names the library
# (a host's, say "robosite") so its file is told from the theme's own: the
# file's mark and page title carry it in place of the theme.
#
# Writes, under gems/poetry-figma/tmp/library/ (the default theme in light)
# or tmp/themes/<theme>-<mode>/:
#   plan.json      the build plan
#   report.json    per component: the example used, variants built and dropped, warnings
#   chrome/*.png   each variant at 2x, named like the plugin's exports
#   sources.json   per variant: the rule behind each value of each node, by the
#                  node's path, for bringing a designer's edit back to code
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
THEME = (index = ARGV.index("--theme")) ? ARGV.slice!(index, 2).last : "default"
MODE = (index = ARGV.index("--mode")) ? ARGV.slice!(index, 2).last : "light"
abort "--mode is light or dark" unless %w[light dark].include?(MODE)
abort "unknown theme #{THEME}: #{Poetry::Ui::Themes.names.join(", ")}" unless Poetry::Ui::Themes.names.include?(THEME)
OVERRIDES = (index = ARGV.index("--overrides")) ? File.read(ARGV.slice!(index, 2).last) : nil
LIBRARY_NAME = (index = ARGV.index("--name")) ? ARGV.slice!(index, 2).last : THEME
OUT = if (index = ARGV.index("--out"))
        File.expand_path(ARGV.slice!(index, 2).last)
      elsif THEME == "default" && MODE == "light"
        File.join(FIGMA, "tmp/library")
      else
        File.join(FIGMA, "tmp/themes/#{THEME}-#{MODE}")
      end
FileUtils.mkdir_p(%w[pages chrome].map { |dir| File.join(OUT, dir) })
FileUtils.rm_f(Dir[File.join(OUT, "chrome/*.png")])
FileUtils.rm_f(File.join(OUT, "background.json"))
FONTS = File.join(FIGMA, "tmp/fonts")
WHITE = [255, 255, 255].freeze
Poetry::Figma::Fonts.install(FONTS)

# The theme's own build, compiled as the test host compiles its stylesheet
# (rake browser:assets), served in its place.
require "rake"
load Poetry::Ui.root.join("rakelib/css.rake").to_s
# Every Style class loaded first, as the host's asset task boots: the safelist is built from them.
Rails.application.eager_load!
THEME_CSS = poetry_ui_compile_tailwind(theme: THEME, extra_sources: poetry_ui_preview_sources) +
            (OVERRIDES ? "\n#{OVERRIDES}" : "")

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

# A state the library asks for (checked:, open:, disabled:) reaches the
# component under capture wherever an example builds it: an example that
# embeds it in another component (a Checkbox in a Field) passes no props
# through render_component.
$poetry_figma_target = nil
STATE_OVERRIDES = %i[checked open disabled].freeze
module PoetryFigmaTargetState
  # Arguments pass on as given: most components take a hash, some keywords
  # (Pagination's path:, Calendar's month:).
  def initialize(*args, **kwargs, &)
    if $poetry_figma_overrides && instance_of?($poetry_figma_target)
      states = $poetry_figma_overrides.slice(*STATE_OVERRIDES)
      if states.empty? then nil
      elsif args.first.is_a?(Hash) then args = [args.first.merge(states), *args.drop(1)]
      else kwargs = kwargs.merge(states)
      end
    end
    super
  end

  # An icon slot the preview leaves empty (a text Button's leading icon) is
  # filled with a marked icon: Figma gets its layer, hidden until an
  # instance shows it. A square icon-only form has no room for one.
  def before_render
    if $poetry_figma_fill && instance_of?($poetry_figma_target) &&
       !(respond_to?(:icon_only?, true) && send(:icon_only?))
      $poetry_figma_fill.each do |slot|
        next if public_send(:"#{slot}?")

        public_send(:"with_#{slot}") do
          render(Poetry::Ui::Icon::Component.new(name: :settings, data: { figma_optional: slot }))
        end
      end
    end
    super
  end
end

FONT_CSS = <<~HTML.freeze
  <style>
    #{Poetry::Figma::Fonts.css("/pf/fonts")}
    :root { --font-sans: "Inter", sans-serif; }
    /* Every state is read at rest: no transition or animation mid-way. */
    *, *::before, *::after { transition: none !important; animation: none !important; }
    .pf-page.pf-open { padding: 160px; }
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
    # A slot that renders a component of its own (with_trigger renders a Button).
    rendered = klass.const_defined?(:SLOT_RENDERS) ? klass::SLOT_RENDERS[name.to_sym] : nil
    [name.to_s, { "many" => slot[:collection] ? true : false, "kind" => kind,
                  "required" => params.filter_map { |type, param| param.to_s if type == :keyreq },
                  "keywords" => params.filter_map { |type, param| param.to_s if %i[keyreq key].include?(type) },
                  "renders" => rendered && rendered.name.delete_suffix("::Component").underscore }.compact]
  end
  [path, info]
end
# The slots Poetry's own blocks fill with more than text (a card's footer
# holds a button in every block): each becomes a SLOT property, so a screen
# built from those blocks keeps its cards as instances.
structured = Hash.new { |hash, key| hash[key] = [] }
Dir[Poetry::Ui.root.join("lib/generators/poetry/block/templates/*.html.erb")].each do |template|
  html = ApplicationController.render(inline: File.read(template), layout: false)
  Nokogiri::HTML5.fragment(html).css("[data-slot]").each do |part|
    next if part.element_children.empty?

    owner = part.ancestors.find { |node| node.respond_to?(:[]) && node["data-component"] }
    next unless owner

    dashed = owner["data-component"].tr("_", "-")
    name = part["data-slot"].delete_prefix("#{dashed}-")
    path = "poetry/ui/#{owner["data-component"]}"
    next if name == part["data-slot"] || !slots.dig(path, name)

    structured[path] |= [name]
  end
rescue StandardError => e
  warn "block #{File.basename(template)}: #{e.class}"
end
library = Poetry::Figma::Library.new(registry: registry, slots: slots, skip: SKIP, structured: structured)
puts "slots blocks fill with elements: #{structured.map { |path, names| "#{path.split("/").last}.#{names.join("/")}" }.join(", ")}"
components = library.components
components.select! { |component| ONLY.include?(component["path"]) } unless ONLY.empty?

# --- rendering previews in-process ------------------------------------------

MOCK = Rack::MockRequest.new(Rails.application)
PSEUDO = Poetry::Figma::Library::PSEUDO_STATES

# A preview's body, rendered with the options given (style values as
# symbols, open: and disabled: as booleans, sentinels as strings).
def render_preview(path, example, options = {})
  $poetry_figma_overrides = options.empty? ? nil : options.transform_keys(&:to_sym)
  $poetry_figma_target = "#{path.split("/").map(&:camelize).join("::")}::Component".safe_constantize
  if $poetry_figma_target && !($poetry_figma_target < PoetryFigmaTargetState)
    $poetry_figma_target.prepend(PoetryFigmaTargetState)
  end
  response = MOCK.get("/previews/#{path}/#{example}")
  unless response.status == 200
    if ENV["PF_DEBUG"]
      warn "#{path} #{example}: HTTP #{response.status} #{response.body[/[A-Z][A-Za-z:]*Error[^<]{0,240}/]}"
    end
    return nil
  end

  response.body[%r{<body[^>]*>(.*)</body>}m, 1]
rescue StandardError => e
  warn "#{path} #{example}: #{e.class}: #{e.message}" if ENV["PF_DEBUG"]
  nil
ensure
  $poetry_figma_overrides = nil
end

# A body with its per-render ids taken out, to tell whether an option changed anything.
def normalized(body)
  body.to_s.gsub(/\h{16}/, "")
end

# Which string options draw visible text, and where: each option is rendered
# once with a sentinel value, and the sentinel is looked for in the page - as a
# placeholder, or as text inside a named part. Nothing is written per component.
def option_parts(path, example, base, entry)
  names = Array(entry["options"]).select { |option| option["type"] == "string" }.map { |option| option["name"] }
  names.filter_map do |name|
    sentinel = "Pfz#{name.delete("_")}q"
    body = render_preview(path, example, base.merge(name.to_sym => sentinel))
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

def item_parts(path, example, base, slots, dashed)
  slots.select { |_, slot| slot["many"] }.to_h do |name, slot|
    item = name.singularize
    $poetry_figma_item_sentinels = true
    body = render_preview(path, example, base)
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

# Whether the component's root in the rendered body carries every style value asked for.
def applied?(body, dir, props)
  tag = body.to_s[/<[a-z0-9-]+\s[^>]*data-component="#{dir}"[^>]*>/]
  return false unless tag

  props.all? do |axis, value|
    found = tag[/\sdata-#{axis}="([^"]*)"/, 1]
    found.nil? || found == value
  end
end

# Whether a pointer or keyboard has something of the component's own to
# act on: an interactive root, or its own trigger, control or input (a
# nested component's has states of its own). The capture's MARK_STATES
# finds the same element in the page.
def interactive?(body, dir)
  dashed = dir.tr("_", "-")
  root = body.to_s[/<[a-z0-9-]+\s[^>]*data-component="#{dir}"[^>]*>/].to_s
  return true if root.match?(/\A<(button|a|input|textarea|select)\s/) ||
                 root.match?(/\srole="(button|switch|checkbox|combobox)"/)

  # One such part only: a hover on the first of an accordion's triggers is not the accordion's hover.
  body.to_s.scan(/<(button|input|textarea|select|a)\s([^>]*)>/).one? do |_, attributes|
    attributes.match?(/data-slot="#{dashed}-(trigger|control|input)"/) && !attributes.include?("data-component=")
  end
end

def style_props(axes, props)
  props.slice(*axes.select { |axis| axis["kind"] == "style" }.map { |axis| axis["name"] })
end

# The same variant at rest: every open and state axis at its default.
def at_rest(axes, props)
  props.merge(axes.reject { |axis| axis["kind"] == "style" }.to_h { |axis| [axis["name"], axis["default"]] })
end

# One variant's cell: a pointer or keyboard state is marked for the capture
# to force; the component's overlays portal into the cell's own container.
def cell_html(dir, index, variant, body, width)
  portal = "pf-portal-#{dir}-#{index}"
  body = body.sub(/(<[a-z0-9-]+\s[^>]*?)(data-component="#{dir}")/) do
    "#{Regexp.last_match(1)}data-poetry-portal-container=\"#{portal}\" #{Regexp.last_match(2)}"
  end
  state = variant["props"]["state"]
  forced = PSEUDO.include?(state) ? %( data-pf-state="#{state}") : ""
  %(<div class="pf-cell" data-pf-component="#{dir}" data-pf-index="#{dir}-#{index}"#{forced} ) +
    %(data-pf-cell="#{variant["key"]}" style="width: #{width}px;">#{body}<div id="#{portal}" data-pf-portal></div></div>)
end

def write_page(name, cells, open: false)
  html = ApplicationController.render(
    html: "#{FONT_CSS}<div class=\"pf-page#{" pf-open" if open}\">#{cells.join("\n")}</div>".html_safe,
    layout: "component_preview"
  )
  # Dark mode is the .dark class on the root, as an app sets it.
  html = html.sub(/<html([^>]*)>/) { %(<html#{Regexp.last_match(1)} class="dark">) } if MODE == "dark"
  File.write(File.join(OUT, "pages/#{name}"), html)
  name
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

  axes = component["axes"]
  ordered = (examples.include?("default") ? ["default"] : []) + (examples - ["default"])
  rest = at_rest(axes, component["variants"].first["props"])
  if axes.none? { |axis| axis["kind"] == "style" }
    # A component with no style axes takes the example that draws the most of its parts.
    bodies = ordered.filter_map do |example|
      (body = render_preview(path, example, Poetry::Figma::Library.overrides(axes, rest))) && [example, body]
    end
    best = bodies.max_by do |example, body|
      [body.scan(/data-slot="([^"]+)"/).flatten.uniq.length, example == "default" ? 1 : 0]
    end
    ordered = [best[0]] + (ordered - [best[0]]) if best
  end
  first_body = ordered.lazy.filter_map { |example| render_preview(path, example, Poetry::Figma::Library.overrides(axes, rest)) }.first
  if first_body && interactive?(first_body, dir)
    axes = component["axes"] = Poetry::Figma::Library.with_pseudo_states(axes)
    component["variants"] = library.variants(axes)
  end

  # Icon slots a variant may leave empty are drawn in it, marked, and hidden in Figma.
  $poetry_figma_fill = slots.fetch(path, {}).select { |name, slot| %w[leading trailing].include?(name) && slot["kind"] == "block" }.keys
  $poetry_figma_fill = nil if $poetry_figma_fill.empty?
  rendered = component["variants"].filter_map do |variant|
    props = variant["props"]
    pseudo = PSEUDO.include?(props["state"])
    # Hover, pressed and focus render at rest; the capture forces the state in Chrome.
    drawn = pseudo ? props.merge("state" => "default") : props
    resting = at_rest(axes, props)
    hit = nil
    ordered.each do |example|
      body = render_preview(path, example, Poetry::Figma::Library.overrides(axes, drawn))
      next unless body && applied?(body, dir, style_props(axes, props))

      # An open or disabled variant counts only when the option changed what the example draws.
      if !pseudo && drawn != resting
        base = render_preview(path, example, Poetry::Figma::Library.overrides(axes, resting))
        next if base && normalized(base) == normalized(body)
      end
      hit = [variant, example, body]
      break
    end
    hit
  end
  $poetry_figma_fill = nil
  built = rendered.map(&:first)
  dropped = component["variants"] - built
  report[path] = { "examples" => rendered.map { |_, example, _| example }.uniq, "variants" => built.length,
                   "dropped" => dropped.map { |variant| variant["key"] } }
  next if rendered.empty?

  component["variants"] = built
  first_variant, first_example, = rendered.first
  base = Poetry::Figma::Library.overrides(axes, first_variant["props"])
  component["option_parts"] = option_parts(path, first_example, base, registry.fetch(path))
  component["item_parts"] = item_parts(path, first_example, base, slots.fetch(path, {}), dir.tr("_", "-"))
  $poetry_figma_props_log = []
  render_preview(path, first_example, base)
  logged = $poetry_figma_props_log.first || {}
  $poetry_figma_props_log = nil
  component["example_props"] = logged.to_h { |key, value| [key.to_s, value.inspect] }
  report[path]["options"] = component["option_parts"]
  report[path]["items"] = component["item_parts"]
  width = WIDE.include?(dir) ? 760 : 480
  # Open variants get a page each: a modal takes the top layer, an open panel needs room around it.
  shut = []
  component["pages"] = []
  rendered.each_with_index do |(variant, _, body), index|
    cell = cell_html(dir, index, variant, body, width)
    if variant["props"]["open"] == "true"
      component["pages"] << write_page("#{dir}--open-#{index}.html", [cell], open: true)
    else
      shut << cell
    end
  end
  component["pages"].unshift(write_page("#{dir}.html", shut)) unless shut.empty?
  component
end

# --- reading every page through Chrome --------------------------------------

app = Rack::Builder.new do
  map("/pf/fonts") { run Rack::Files.new(FONTS) }
  map("/pf") { run Rack::Files.new(OUT) }
  map("/assets/poetry.css") { run ->(_env) { [200, { "content-type" => "text/css" }, [THEME_CSS]] } }
  run Rails.application
end.to_app
Capybara.register_driver(:poetry_figma) do |rack|
  Capybara::Cuprite::Driver.new(rack, window_size: [1440, 900], headless: true, timeout: 60, process_timeout: 30)
end
Capybara.server = :puma, { Silent: true }
session = Capybara::Session.new(:poetry_figma, app)
browser = session.driver.browser
browser.page.command("Emulation.setEmulatedMedia",
                     features: [{ "name" => "prefers-reduced-motion", "value" => "reduce" }])
token_names = Poetry::Figma::Tokens.color_names(File.read(File.join(Poetry::Core.root, "tokens/tokens.css")))

# A cell's look, for telling whether a forced state changed anything:
# without the walker's numbering or each render's ids, and without the
# boxes Chrome gives no size (a text run's, a display: contents element's),
# which read as offset by their cell.
def signature(node)
  case node
  when Hash
    kept = node.except("id", "declared")
    rect = kept["rect"]
    kept = kept.except("rect") if node["kind"] == "text" || (rect && rect["w"].to_f.zero? && rect["h"].to_f.zero?)
    kept.transform_values { |value| signature(value) }
  when Array then node.map { |value| signature(value) }
  when String then node.gsub(/\s*data-pf-id="\d+"/, "").gsub(/\h{16}/, "")
  else node
  end
end

# Pointer and keyboard states a component shows no difference in are dropped.
def drop_unseen_states(component, cells)
  state = component["axes"].find { |axis| axis["name"] == "state" }
  return unless state

  by_key = cells.to_h { |cell| [cell["key"], cell] }
  key_of = component["variants"].to_h { |variant| [variant["props"], variant["key"]] }
  shown = component["variants"].filter_map do |variant|
    value = variant["props"]["state"]
    next unless PSEUDO.include?(value)

    # Pressing holds the hover too: pressed shows something only where it differs from hover.
    rest = key_of[variant["props"].merge("state" => value == "pressed" ? "hover" : "default")]
    value if rest && by_key[variant["key"]] && by_key[rest] &&
             signature(by_key[variant["key"]]["root"]) != signature(by_key[rest]["root"])
  end.uniq
  unseen = (state["values"] & PSEUDO) - shown
  gone = component["variants"].select { |variant| unseen.include?(variant["props"]["state"]) }
  gone.each { |variant| FileUtils.rm_f(File.join(OUT, "chrome", Poetry::Figma::Library.png_name(component["dir"], variant["key"]))) }
  cells.reject! { |cell| gone.any? { |variant| variant["key"] == cell["key"] } }
  component["variants"] -= gone
end

# An open or state axis keeps only the values some variant has; one left,
# and the axis goes, the variants taking their names without it.
def settle_axes(component, cells, library)
  by_key = cells.to_h { |cell| [cell["key"], cell] }
  component["axes"].reject { |axis| axis["kind"] == "style" }.each do |axis|
    axis["values"] &= component["variants"].map { |variant| variant["props"][axis["name"]] }
    next if axis["values"].length > 1

    component["axes"] = component["axes"] - [axis]
    renamed = library.variants(component["axes"]).to_h { |variant| [variant["props"], variant] }
    component["variants"] = component["variants"].map do |variant|
      fresh = renamed.fetch(variant["props"].except(axis["name"]))
      cell = by_key.delete(variant["key"])
      if cell
        cell["key"] = fresh["key"]
        by_key[fresh["key"]] = cell
      end
      chrome = File.join(OUT, "chrome", Poetry::Figma::Library.png_name(component["dir"], variant["key"]))
      if File.exist?(chrome)
        File.rename(chrome, File.join(OUT, "chrome", Poetry::Figma::Library.png_name(component["dir"], fresh["key"])))
      end
      fresh
    end
  end
end

facts = {}
pages.each do |component|
  dir = component["dir"]
  path = component["path"]
  index_of = component["variants"].each_with_index.to_h { |variant, index| [variant["key"], index] }
  component["pages"].each do |name|
    open = name.include?("--open-")
    page = browser.page
    page.set_viewport(width: 1440, height: 900, scale_factor: 1)
    session.visit("/pf/pages/#{name}")
    browser.execute("document.fonts.load('16px Inter'); document.fonts.load('500 16px Inter')")
    50.times do
      sleep 0.1
      break if browser.evaluate("document.fonts.check('16px Inter') && !!document.documentElement.dataset.poetryReady")
    end
    # Anchored panels are placed a frame or two after their controllers connect.
    sleep 0.4 if open
    read = Poetry::Figma::Capture.new(page).read(token_names.map { |entry| entry[:name] })
    # A filled-in icon is read, then taken away: Chrome's picture is the component as it renders.
    browser.execute("document.querySelectorAll('[data-figma-optional]').forEach((svg) => { svg.parentElement.style.display = 'none' })")
    # The page's color, which parity puts Figma's transparent pixels on (white in light mode).
    unless File.exist?(File.join(OUT, "background.json"))
      body = Poetry::Figma::Color.parse(browser.evaluate("getComputedStyle(document.body).backgroundColor"))
      rgb = body && body["a"].positive? ? body.values_at("r", "g", "b").map { |channel| (channel * 255).round } : WHITE
      File.write(File.join(OUT, "background.json"), JSON.generate(rgb))
    end
    if facts[path]
      facts[path]["cells"].concat(read["cells"])
    else
      facts[path] = read
    end
    # A page of closed variants is shot in one tall viewport; an open one at the size it was read.
    if open
      page.set_viewport(width: 1440, height: 900, scale_factor: 2)
    else
      height = browser.evaluate("Math.ceil(document.documentElement.scrollHeight)").to_i
      page.set_viewport(width: 1440, height: [height, 900].max, scale_factor: 2)
    end
    read["cells"].each do |cell|
      index = index_of.fetch(cell["key"])
      cell_selector = %([data-pf-index="#{dir}-#{index}"])
      overlay = browser.evaluate(%(!!document.querySelector('#{cell_selector} [data-pf-overlay]')))
      selector = overlay ? "#{cell_selector} [data-pf-overlay]" : %(#{cell_selector} [data-component="#{dir}"])
      browser.screenshot(path: File.join(OUT, "chrome", Poetry::Figma::Library.png_name(dir, cell["key"])),
                         selector: selector)
    rescue StandardError => e
      (report[path]["errors"] ||= []) << "screenshot #{cell["key"]}: #{e.class}"
    end
  rescue StandardError => e
    (report[path]["errors"] ||= []) << "capture #{name}: #{e.class}: #{e.message[0, 200]}"
  end
  next unless facts[path]

  drop_unseen_states(component, facts[path]["cells"])
  settle_axes(component, facts[path]["cells"], library)
end
report.each do |path, entry|
  component = pages.find { |candidate| candidate["path"] == path }
  next unless component

  entry["axes"] = component["axes"].reject { |axis| axis["kind"] == "style" }.to_h { |axis| [axis["name"], axis["values"]] }
end
File.write(File.join(OUT, "facts.json"), JSON.generate(facts))

# Prototype interactions between a component's variants: hovering shows
# the hover state, pressing the pressed one, a click (or, for a tooltip or
# hover card, hovering) opens an overlay; a click on its trigger, an item
# or the close button, or Escape, closes it. Open modals are left to the
# designer's own frames: changing a button into a dialog in place would
# put the dialog where the button was.
CLOSING_PARTS = %w[trigger close item].freeze

def interactions(component, cells)
  dashed = component["dir"].tr("_", "-")
  key_of = component["variants"].to_h { |variant| [variant["props"], variant["key"]] }
  out = []
  component["variants"].each do |variant|
    props = variant["props"]
    key = variant["key"]
    state = props.fetch("state", "default")
    next if state == "disabled"

    if state == "default" && props["open"] != "true" && (hover = key_of[props.merge("state" => "hover")])
      out << { "from" => key, "trigger" => "ON_HOVER", "to" => hover, "transition" => "SMART_ANIMATE" }
    end
    if state == "hover" && (pressed = key_of[props.merge("state" => "pressed")])
      out << { "from" => key, "trigger" => "ON_PRESS", "to" => pressed, "transition" => "SMART_ANIMATE" }
    end
    next unless props["open"] == "false"

    opened_props = props.merge("open" => "true")
    opened_props["state"] = "default" if props.key?("state")
    opened = key_of[opened_props]
    next unless opened && cells[opened] && !cells[opened]["modal"]

    by_hover = hover_opened?(cells[key])
    out << { "from" => key, "trigger" => by_hover ? "ON_HOVER" : "ON_CLICK", "to" => opened, "transition" => "DISSOLVE" }
    next if by_hover || state != "default"

    CLOSING_PARTS.each do |part|
      out << { "from" => opened, "layer" => "#{dashed}-#{part}", "trigger" => "ON_CLICK", "to" => key,
               "transition" => "DISSOLVE" }
    end
    next unless cells[opened]["root"]["children"].any? { |child| child["portaled"] }

    out << { "from" => opened, "trigger" => "ON_KEY_DOWN", "keys" => [27], "to" => key, "transition" => "DISSOLVE" }
  end
  out
end

# Whether the component opens on hover: its markup listens for the pointer
# coming over it, and no click or context-menu opens it.
def hover_opened?(cell)
  actions = []
  stack = [cell&.dig("root")].compact
  until stack.empty?
    el = stack.pop
    actions.concat(el.dig("attrs", "data-action").to_s.split)
    stack.concat(Array(el["children"]).select { |child| child["kind"] == "element" })
  end
  return false if actions.any? { |action| action.match?(/\A(click|contextmenu)->[^#]+#(open|toggle|show)\b/) }

  actions.any? { |action| action.match?(/\A(pointerenter|mouseenter|pointerover|pointermove)->[^#]+#(?!press)/i) }
end

# Where a designer's edit to each node of a variant comes back to: for
# each node, the theme's cn-* rule behind each value, and the node's own
# cn-* classes, which carry an edit to a value no theme rule set (an
# unlayered override beats any layered rule); and the variant root's
# classes, which scope an edit made to one variant.
# An icon-only form (an icon-size Button) holds no text, yet a page puts text
# in it (a pager's page numbers): each such variant gets the text form's label
# as a hidden layer a "Text" boolean shows, and its icon a "Icon" boolean, on
# by default, a page with text turns off. The label is the one of the text form
# most like the variant (a ghost page number is drawn as a ghost button's text,
# not a primary one's).
def give_icon_forms_text(variants, found)
  label = (found.dig("code", "texts") || {}).find { |_, hint| hint["to"] == "content" }&.first
  return unless label

  texts = ->(node) { [node] + Array(node["children"]).flat_map { |child| texts.call(child) } }
  label_of = ->(variant) { texts.call(variant["tree"]).find { |node| node["type"] == "TEXT" && node["property"] == label } }
  forms = variants.select { |variant| label_of.call(variant) }
  return if forms.empty?

  added = false
  variants.each do |variant|
    root = variant["tree"]
    next if texts.call(root).any? { |node| node["property"] == label }

    icon = Array(root["children"]).find { |child| texts.call(child).any? { |node| node["type"] == "ICON" } }
    next unless icon

    donor = label_of.call(forms.max_by.with_index do |form, index|
      [variant["props"].count { |axis, value| form["props"][axis] == value }, -index]
    end)
    icon["toggle"] = "Icon"
    text = JSON.parse(JSON.generate(donor)).merge("visible" => false, "toggle" => "Text",
                                                  "sizing" => { "h" => "HUG", "v" => "HUG", "wrap" => false })
    root["children"] = Array(root["children"]) + [text]
    added = true
  end
  return unless added

  found["properties"] |= [{ "type" => "BOOLEAN", "name" => "Text", "default" => false },
                          { "type" => "BOOLEAN", "name" => "Icon", "default" => true }]
end

def variant_sources(root, origins)
  classes = ->(el) { el.dig("attrs", "class").to_s.split.grep(/\Acn-/) }
  nodes = origins.filter_map do |node_path, el|
    kept = el["sources"].to_h.select { |_, selector| selector.include?(".cn-") }
    [node_path, kept] unless kept.empty?
  end.to_h
  own = origins.filter_map { |node_path, el| [node_path, classes.call(el)] unless classes.call(el).empty? }.to_h
  { "classes" => classes.call(root), "nodes" => nodes, "own" => own }
end

# --- compiling ----------------------------------------------------------------

built = pages.select { |component| facts[component["path"]] }
probe = facts.values.first.fetch("tokens")
color_collection = Poetry::Figma::Tokens.color_collection(token_names, probe.fetch("colors"), first: MODE)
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
  mode: MODE,
  colors: colors, spacing: Poetry::Figma::Tokens.pixels(probe["spacing"]),
  radius: Poetry::Figma::Tokens.pixels(probe["radius"]), radius_names: radius_names,
  # A nested instance reads its style axes off the element; its open and state axes stay at rest.
  components: built.to_h do |component|
    [component["path"], component["axes"].select { |axis| axis["kind"] == "style" }.map { |axis| axis["name"] }]
  end,
  text_properties: text_properties,
  codes: derived.transform_values { |found| found["code"] },
  component_sizes: built.to_h do |component|
    style = component["axes"].select { |axis| axis["kind"] == "style" }
    [component["path"], component["variants"].each_with_index.filter_map do |variant, index|
      root = roots[component["path"]][index]
      next unless root && variant["props"] == at_rest(component["axes"], variant["props"])

      key = style.empty? ? "default" : style.map { |axis| "#{axis["name"]}=#{variant["props"][axis["name"]]}" }.join(", ")
      [key, [root.dig("rect", "w").to_f, root.dig("rect", "h").to_f, Poetry::Figma::Compiler.look(root)]]
    end.to_h]
  end
)

plan = Poetry::Figma::Plan.new(theme: LIBRARY_NAME, poetry: Poetry::Figma::VERSION, mode: MODE)
sources = {}
order.each do |path|
  component = built.find { |entry| entry["path"] == path }
  before = compiler.warnings.length
  variants = component["variants"].each_with_index.filter_map do |variant, index|
    root = roots[path][index]
    next unless root

    tree = compiler.variant(root, roles: derived[path]["roles"], self_path: path)
    sources[[path, variant["props"]]] = variant_sources(root, compiler.origins)
    { "props" => variant["props"], "aliases" => variant["aliases"], "tree" => tree }.compact
  rescue StandardError => e
    (report[path]["errors"] ||= []) << "compile #{variant["key"]}: #{e.class}: #{e.message[0, 160]}"
    nil
  end
  report[path]["warnings"] = compiler.warnings[before..].uniq
  report[path]["properties"] = derived[path]["properties"].map { |property| "#{property["name"]}:#{property["type"]}" }
  next if variants.empty?

  give_icon_forms_text(variants, derived[path])

  plan.component(id: path, name: component["name"], axes: component["axes"], variants: variants,
                 description: "#{component["description"]}\n\nIn ERB: #{component["helper"]}",
                 docs: "https://poetryui.com/components/#{component["dir"].tr("_", "-")}",
                 properties: derived[path]["properties"], code: derived[path]["code"],
                 interactions: interactions(component, facts[path]["cells"].to_h { |cell| [cell["key"], cell] }))
end
plan.collection(color_collection)
plan.collection(Poetry::Figma::Tokens.size_collection(compiler.sizes))
plan.text_styles(compiler.text_styles)
plan.contrast(Poetry::Figma::Tokens.contrast_pairs(MODE))
plan.icons(compiler.icons)
plan.warnings(compiler.warnings.uniq)
File.write(File.join(OUT, "plan.json"), plan.to_json)
File.write(File.join(OUT, "sources.json"), JSON.generate(plan.to_h["components"].to_h do |entry|
  [entry["id"], entry["variants"].to_h { |variant| [variant["key"], sources[[entry["id"], variant["props"]]]] }]
end))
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
