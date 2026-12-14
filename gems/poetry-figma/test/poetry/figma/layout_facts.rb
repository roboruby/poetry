# frozen_string_literal: true

# The walker's facts for the layout tests (layout_*_test.rb): an element on the fixture card's style, a line of
# text in it, and a fill that makes a box one Chrome draws.
module LayoutFacts
  include FigmaFixtures

  ROW = { "display" => "flex", "flexDirection" => "row" }.freeze
  COLUMN = { "display" => "flex", "flexDirection" => "column" }.freeze

  # An element fact on the fixture card's style, as the walker reports one.
  def el(tag, rect, style: {}, declared: {}, children: [], **extra)
    base = facts.dig("cells", "card|default")
    { "kind" => "element", "id" => rand(1_000_000), "tag" => tag, "attrs" => {},
      "rect" => { "x" => 0, "y" => 0, "w" => 100, "h" => 20 }.merge(rect),
      "style" => base["style"].merge("display" => "block", "position" => "static", "paddingTop" => "0px",
                                     "paddingRight" => "0px", "paddingBottom" => "0px", "paddingLeft" => "0px",
                                     "borderTopWidth" => "0px", "borderRightWidth" => "0px",
                                     "borderBottomWidth" => "0px", "borderLeftWidth" => "0px", "boxShadow" => "none",
                                     "flexGrow" => "0", "alignSelf" => "auto").merge(style),
      "colors" => base["colors"].transform_values { "rgba(0, 0, 0, 0)" }, "declared" => declared,
      "children" => children }.merge(extra.transform_keys(&:to_s))
  end

  # A run of text the walker measured, its glyphs' box.
  def words(text, rect, lines: 1)
    { "kind" => "text", "text" => text, "lines" => lines,
      "rect" => { "x" => 0, "y" => 0, "w" => 60, "h" => 15 }.merge(rect) }
  end

  # A span of one line of text on a line of the given height, its glyphs 15 px tall unless said.
  def label(text, rect, line, glyphs: 15, style: {}, **extra)
    box = { "x" => 0, "y" => 0, "w" => 60 }.merge(rect)
    el("span", box.merge("h" => line), style: { "lineHeight" => "#{line}px" }.merge(style),
                                       children: [words(text, box.merge("h" => glyphs))], **extra)
  end

  # A background, so the box is one Chrome draws (an empty box with none is a spacer).
  def filled
    facts.dig("cells", "card|default", "colors").transform_values { "rgba(0, 0, 0, 0)" }
         .merge("backgroundColor" => "rgb(240, 240, 240)")
  end

  # A compiler as FigmaFixtures#compiler builds one, with other options: the components a nested one may
  # instance, their sizes and looks, their text properties, hints and roles.
  def compiler_with(**)
    collection = Poetry::Figma::Tokens.color_collection(color_names, facts.dig("tokens", "colors"))
    colors = collection["variables"].to_h { |variable| [variable["name"], variable["values"]] }
    icons = %w[plus circle-alert].to_h do |name|
      [Poetry::Figma::Compiler.shape(facts.dig("cells", "icons|icon=#{name}", "svg")), name]
    end
    defaults = { components: %w[poetry/ui/button poetry/ui/badge poetry/ui/input poetry/ui/alert poetry/ui/card],
                 icon_shapes: icons }
    Poetry::Figma::Compiler.new(colors: colors, spacing: 4.0, radius: 10.0, **defaults, **)
  end

  def compile(root)
    compiler.variant(root)
  end
end
