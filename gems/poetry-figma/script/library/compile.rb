# frozen_string_literal: true

# The library's compiling half: from what Chrome read of every variant to
# the Figma build plan, its sources and its report. capture.rb calls it
# after reading every page; with --recompile it runs on that reading as
# saved (facts.json and capture.json), without Chrome, so a change to the
# compiler is measured on the pictures already taken.

# The same variant at rest: every open and state axis at its default.
def at_rest(axes, props)
  props.merge(axes.reject { |axis| axis["kind"] == "style" }.to_h { |axis| [axis["name"], axis["default"]] })
end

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

# A text bound to a TEXT property shows the property's one default in every variant: a text Chrome
# drew with other characters (an open drawer's Submit, bound by its part's name to the trigger's
# Label "Open drawer"; a left drawer's own title) would show someone else's words, and whichever
# variant was built last would set the default. It keeps its own characters, unbound. A hidden text
# keeps its binding (an icon form's label, which a pager's page numbers set).
def unbind_other_texts(variants, found)
  defaults = Array(found["properties"]).select { |property| property["type"] == "TEXT" }
                                       .to_h { |property| [property["name"], property["default"].to_s.strip] }
  walk = lambda do |node|
    property = node["property"]
    if node["type"] == "TEXT" && property && defaults.key?(property) && node["visible"] != false &&
       node["characters"].to_s.strip != defaults[property]
      node.delete("property")
    end
    Array(node["children"]).each(&walk) unless node["type"] == "INSTANCE"
  end
  variants.each { |variant| walk.call(variant["tree"]) }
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

# Writes plan.json, sources.json and report.json under OUT.
#
# @param pages [Array<Hash>] each component as captured: its axes and variants as Chrome settled them
# @param facts [Hash] what Chrome read of each component's variants, by path
# @param report [Hash] per component, what the capture found
# @param library [Poetry::Figma::Library]
# @param token_names [Array<Hash>] the color tokens, in order
def compile_library(pages:, facts:, report:, library:, token_names:)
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
    roles: derived.transform_values { |found| found["roles"] },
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
    unbind_other_texts(variants, derived[path])
    compiler.underline_layers(variants)
    # Leaves first: an instance of this one in a later component shows what it draws of its own.
    compiler.main(path, component["axes"], variants)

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
end
