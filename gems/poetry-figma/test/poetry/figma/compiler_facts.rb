# frozen_string_literal: true

# Walker facts written by hand for the compiler's tests: an element of a tag and a
# box whose style draws nothing (no padding, border, background or margin) unless a
# test gives it some, and a run of text.
module CompilerFacts
  STYLE = {
    "display" => "block", "position" => "static", "flexDirection" => "row", "flexWrap" => "nowrap",
    "justifyContent" => "normal", "alignItems" => "normal", "alignSelf" => "auto", "flexGrow" => "0",
    "rowGap" => "normal", "columnGap" => "normal", "gridTemplateColumns" => "none", "gridTemplateRows" => "none",
    "paddingTop" => "0px", "paddingRight" => "0px", "paddingBottom" => "0px", "paddingLeft" => "0px",
    "marginTop" => "0px", "marginRight" => "0px", "marginBottom" => "0px", "marginLeft" => "0px",
    "borderTopWidth" => "0px", "borderRightWidth" => "0px", "borderBottomWidth" => "0px", "borderLeftWidth" => "0px",
    "borderTopStyle" => "none", "borderRightStyle" => "none", "borderBottomStyle" => "none",
    "borderLeftStyle" => "none", "borderTopLeftRadius" => "0px", "borderTopRightRadius" => "0px",
    "borderBottomRightRadius" => "0px", "borderBottomLeftRadius" => "0px", "backgroundImage" => "none",
    "opacity" => "1", "boxShadow" => "none", "fontFamily" => "Inter, sans-serif", "fontSize" => "16px",
    "fontWeight" => "400", "fontStyle" => "normal", "lineHeight" => "24px", "letterSpacing" => "normal",
    "textAlign" => "start", "textTransform" => "none", "textDecorationLine" => "none", "whiteSpace" => "normal",
    "overflowX" => "visible", "overflowY" => "visible", "verticalAlign" => "baseline"
  }.freeze

  COLORS = {
    "backgroundColor" => "rgba(0, 0, 0, 0)", "color" => "rgb(0, 0, 0)",
    "borderTopColor" => "rgb(0, 0, 0)", "borderRightColor" => "rgb(0, 0, 0)",
    "borderBottomColor" => "rgb(0, 0, 0)", "borderLeftColor" => "rgb(0, 0, 0)"
  }.freeze

  # An element fact, as the walker reports one.
  def el(tag, rect = {}, style: {}, declared: {}, colors: {}, children: [], attrs: {}, **extra)
    { "kind" => "element", "tag" => tag, "attrs" => attrs,
      "rect" => { "x" => 0, "y" => 0, "w" => 100, "h" => 20 }.merge(rect),
      "style" => STYLE.merge(style), "colors" => COLORS.merge(colors), "declared" => declared,
      "children" => children }.merge(extra.transform_keys(&:to_s))
  end

  # A run of text, as the walker reports one.
  def words(text, rect = {}, **extra)
    { "kind" => "text", "text" => text, "lines" => 1,
      "rect" => { "x" => 0, "y" => 0, "w" => 40, "h" => 24 }.merge(rect) }.merge(extra.transform_keys(&:to_s))
  end

  # A solid border of this width on every side, as a style.
  def bordered(width = "1px")
    %w[Top Right Bottom Left].to_h { |side| ["border#{side}Width", width] }
                             .merge(%w[Top Right Bottom Left].to_h { |side| ["border#{side}Style", "solid"] })
  end

  # A block holding these, laid out as a flex column or row when asked.
  def flex(rect, children, direction: "row", style: {}, **extra)
    el("div", rect, style: { "display" => "flex", "flexDirection" => direction }.merge(style), children: children,
                    **extra)
  end

  # The children of a node that are not spacers, by name.
  def names(node)
    node["children"].map { |child| child["name"] }
  end

  # The heights (in a column) or widths (in a row) of a node's spacers, in order, and :layer for the rest.
  def stack(node, axis = "h")
    node["children"].map { |child| child["name"] == "spacer" ? child[axis] : :layer }
  end
end
