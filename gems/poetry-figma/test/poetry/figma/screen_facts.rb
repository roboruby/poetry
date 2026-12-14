# frozen_string_literal: true

# Walker facts for a page, built small (ScreenCompiler's tests): plain block
# elements on the fixture's type, transparent, unbordered and unpadded unless
# a test sets otherwise, and text runs at the places Chrome would report.
module ScreenFacts
  include FigmaFixtures

  def plain_style
    title = facts.dig("cells", "card|default", "children", 0, "children", 0, "style")
    title.merge("display" => "block", "position" => "static", "boxShadow" => "none", "flexGrow" => "0",
                "paddingTop" => "0px", "paddingRight" => "0px", "paddingBottom" => "0px", "paddingLeft" => "0px",
                "borderTopWidth" => "0px", "borderRightWidth" => "0px", "borderBottomWidth" => "0px",
                "borderLeftWidth" => "0px", "borderTopLeftRadius" => "0px", "borderTopRightRadius" => "0px",
                "borderBottomRightRadius" => "0px", "borderBottomLeftRadius" => "0px", "rowGap" => "normal",
                "columnGap" => "normal", "textTransform" => "none", "textDecorationLine" => "none")
  end

  def plain_colors
    { "backgroundColor" => "rgba(0, 0, 0, 0)", "color" => "oklch(0.145 0 0)",
      "borderTopColor" => "oklch(0.922 0 0)", "borderRightColor" => "oklch(0.922 0 0)",
      "borderBottomColor" => "oklch(0.922 0 0)", "borderLeftColor" => "oklch(0.922 0 0)" }
  end

  # An element: its rect (x, y, w, h), attributes, children, and style the test changes.
  def el(tag, rect = [0, 0, 100, 20], children = [], attrs: {}, style: {}, **extra)
    x, y, w, h = rect
    { "kind" => "element", "id" => (@ids = (@ids || 0) + 1), "tag" => tag, "attrs" => attrs,
      "rect" => { "x" => x, "y" => y, "w" => w, "h" => h }, "style" => plain_style.merge(style),
      "colors" => plain_colors, "declared" => {}, "children" => children }.merge(extra.transform_keys(&:to_s))
  end

  # A Poetry component's root element: data-component, and its data-slot unless nil.
  def part(component, rect, children = [], slot: component.tr("_", "-"), attrs: {}, **rest)
    attrs = attrs.merge("data-component" => component)
    attrs["data-slot"] = slot if slot
    el("div", rect, children, attrs: attrs, **rest)
  end

  def words(text, rect = [0, 0, 40, 20])
    x, y, w, h = rect
    { "kind" => "text", "text" => text, "lines" => 1, "rect" => { "x" => x, "y" => y, "w" => w, "h" => h } }
  end

  def svg(name, rect = [0, 0, 16, 16])
    el("svg", rect, attrs: { "data-icon" => name }, svg: facts.dig("cells", "icons|icon=#{name}", "svg"))
  end

  # The page: a block holding the elements.
  def page(*children)
    el("div", [0, 0, 400, 300], children)
  end

  def library_entry(id, tree, code: {}, axes: [], variants: nil)
    variants ||= [{ "props" => {}, "key" => "default", "tree" => tree }]
    { "id" => "poetry/ui/#{id}", "name" => id.split("_").map(&:capitalize).join(" "), "axes" => axes,
      "variants" => variants, "code" => code }
  end

  def screen_compiler_of(*library)
    Poetry::Figma::ScreenCompiler.new(library: library, colors: {}, spacing: 4.0, radius: 10.0, radius_names: {},
                                      icon_shapes: %w[plus circle-alert].to_h do |name|
                                        [Poetry::Figma::Compiler.shape(facts.dig("cells", "icons|icon=#{name}", "svg")),
                                         name]
                                      end)
  end

  def layer(type, name, **extra)
    { "type" => type, "name" => name, "children" => [] }.merge(extra.transform_keys(&:to_s))
  end

  def text_layer(name, property, **extra)
    { "type" => "TEXT", "name" => name, "property" => property,
      "characters" => "x" }.merge(extra.transform_keys(&:to_s))
  end

  # The instances a page compiles to, depth first.
  def instances(tree)
    nodes(tree).select { |node| node["type"] == "INSTANCE" }
  end
end
