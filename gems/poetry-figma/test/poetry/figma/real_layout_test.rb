# frozen_string_literal: true

require "test_helper"

# Layouts a real app's pages have and a component's preview does not: a
# capped page column, a fixed toast region in the header, a menu in a
# wrapper that hugs it, two links in a table cell, a cell centered on its
# row, an icon in a box of other proportions, an avatar image.
class RealLayoutTest < Minitest::Test
  include FigmaFixtures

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

  def compile(root)
    compiler.variant(root)
  end

  def test_a_capped_column_keeps_its_width_though_it_is_declared_full_width
    capped = { "width" => "100%", "max-width" => "var(--container-6xl)" }
    column = el("div", { "x" => 144, "w" => 1152 }, declared: capped, children: [el("p", { "x" => 144, "w" => 1152 })])
    page = el("main", { "w" => 1440 }, children: [column])

    assert_equal({ "h" => "FIXED", "v" => "HUG" }, compile(page)["children"].first["sizing"])
  end

  def test_a_fixed_region_in_a_block_makes_no_spacer
    toast = el("div", { "y" => 48, "w" => 384, "h" => 0 }, style: { "position" => "fixed" })
    bar = el("div", { "y" => 0, "w" => 1440, "h" => 56 }, children: [el("span", { "w" => 40 })])
    header = el("header", { "w" => 1440, "h" => 56 }, children: [el("div", { "w" => 1440, "h" => 0 }), toast, bar])

    refute_includes(compile(header)["children"].map { |child| child["name"] }, "spacer")
  end

  def test_two_inline_links_in_a_cell_sit_in_a_row
    links = [el("a", { "x" => 8, "y" => 9, "w" => 68 }, style: { "display" => "inline-flex" }),
             el("a", { "x" => 80, "y" => 9, "w" => 78 }, style: { "display" => "inline-flex" })]
    cell = el("td", { "w" => 187, "h" => 38 }, style: { "display" => "table-cell", "verticalAlign" => "middle" },
                                               children: links)
    layout = compile(cell)["layout"]

    assert_equal %w[HORIZONTAL CENTER], layout.values_at("mode", "counter")
    assert_in_delta 4, layout.dig("gap", "value"), 0.01
  end

  # Mira's Collapsible: a 24 px trigger of 12 px text on the heading's 24 px line of 16 px
  # text, whose strut reaches above it. Chrome draws it 1.75 px down a heading 25.75 tall.
  def test_an_inline_box_drawn_down_its_line_keeps_the_space_above_it
    trigger = el("button", { "y" => 1.75, "w" => 110, "h" => 24 }, style: { "display" => "inline-flex" })
    heading = el("h3", { "w" => 320, "h" => 25.75 }, style: { "lineHeight" => "24px" }, children: [trigger])
    stack = compile(heading)["children"].map { |kid| kid["name"] == "spacer" ? kid["h"] : kid["type"] }

    assert_equal [1.75, "FRAME"], stack
  end

  # A Data Table's sort button, centred in its header cell: the cell places it, not its line.
  def test_a_cell_centring_an_inline_box_makes_no_spacer
    sort = el("button", { "y" => 3.75, "w" => 94, "h" => 32 }, style: { "display" => "inline-flex" })
    cell = el("th", { "w" => 120, "h" => 40 }, style: { "display" => "table-cell", "verticalAlign" => "middle" },
                                               children: [sort])

    refute_includes(compile(cell)["children"].map { |child| child["name"] }, "spacer")
  end

  # A table wider than its scroller, its last column pinned to the right edge.
  def test_a_sticky_column_drawn_over_another_sits_where_it_is_drawn
    cells = [el("td", { "x" => 0, "w" => 493 }), el("td", { "x" => 493, "w" => 686 }),
             el("td", { "x" => 1000, "w" => 102 }, style: { "position" => "sticky" })]
    cells.each { |cell| cell["style"] = cell["style"].merge("display" => "table-cell") }
    row = compile(el("tr", { "w" => 1281, "h" => 40 }, style: { "display" => "table-row" }, children: cells))

    assert_equal([nil, nil, true], row["children"].map { |child| child["absolute"] })
    refute_includes(row["children"].map { |child| child["name"] }, "spacer")
    # Drawn against its scroller, not its row: never pinned to the row's edges.
    assert_nil row["children"].last["constraints"]
  end

  def test_a_switch_thumb_moved_by_a_translation_sits_where_it_is_drawn
    thumb = el("span", { "x" => 16, "w" => 16, "h" => 16 }, style: { "translate" => "14px" })
    track = compile(el("button", { "w" => 32, "h" => 18 }, style: { "display" => "flex", "flexDirection" => "row" },
                                                           children: [thumb]))

    assert track["children"].first["absolute"]
  end

  def test_a_table_cell_centers_its_stack_as_vertical_align_says
    cell = el("th", { "w" => 180, "h" => 40 }, style: { "display" => "table-cell", "verticalAlign" => "middle" },
                                               children: [el("div", { "y" => 10, "w" => 180 })])

    assert_equal "CENTER", compile(cell).dig("layout", "primary")
  end

  def test_a_row_aligned_to_its_end_in_every_spelling
    row = el("div", { "w" => 600, "h" => 56 }, style: { "display" => "flex", "flexDirection" => "row",
                                                        "alignItems" => "flow-end" },
                                               children: [el("div", { "h" => 56 }),
                                                          el("div", { "x" => 400, "h" => 36 })])

    assert_equal "MAX", compile(row).dig("layout", "counter")
  end

  def test_an_svg_that_asks_to_stretch_keeps_its_box
    svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 32" preserveAspectRatio="none" ' \
          'width="192" height="40"><path d="M0 30L100 2"/></svg>'
    line = el("svg", { "w" => 192, "h" => 40 }, svg: svg)
    node = compile(el("div", { "w" => 192, "h" => 40 }, children: [line]))["children"].first

    assert_equal ["ICON", 192, 40], node.values_at("type", "w", "h")
  end

  def test_a_wrapper_that_hugs_its_only_filling_child_lets_the_child_keep_its_width
    menu = el("div", { "x" => 0, "w" => 393, "h" => 36 }, declared: { "width" => "100%" })
    wrapper = el("div", { "w" => 393, "h" => 36 }, children: [menu])
    across = { "display" => "flex", "flexDirection" => "row", "alignItems" => "center" }
    row = el("div", { "w" => 600, "h" => 36 }, style: across,
                                               children: [el("a", { "w" => 143, "h" => 24 }), wrapper])
    kept = compile(row)["children"].last["children"].first

    assert_equal "FIXED", kept.dig("sizing", "h")
  end

  def test_an_image_fills_its_frame_with_its_pixels
    avatar = el("img", { "w" => 24, "h" => 24 }, image: { "data" => "data:image/png;base64,AAAA", "fit" => "cover" })
    node = compile(el("div", { "w" => 24, "h" => 24 }, children: [avatar]))["children"].first

    assert_equal({ "data" => "AAAA", "scaleMode" => "FILL" }, node["image"])
  end

  def test_an_icon_in_a_box_of_other_proportions_is_drawn_fitted_and_centered
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="16" viewBox="0 0 24 24">' \
          '<path d="M6 9l6 6 6-6"/></svg>'
    chevron = el("svg", { "w" => 32, "h" => 16 }, svg: svg)
    node = compile(el("div", { "w" => 32, "h" => 16 }, children: [chevron]))["children"].first

    assert_equal ["FRAME", 32, 16], node.values_at("type", "w", "h")
    assert_equal [16.0, 16.0], node["children"].first.values_at("w", "h")
  end

  # A form row (grid-cols-3 items-center): the label centered on its input's row.
  def test_a_grid_item_keeps_its_place_in_its_cell
    tracks = { "display" => "grid", "gridTemplateColumns" => "84.67px 84.67px 84.67px", "gridTemplateRows" => "32px",
               "columnGap" => "16px", "rowGap" => "16px" }
    label = el("label", { "y" => 9, "w" => 84.67, "h" => 14 })
    input = el("div", { "x" => 100.67, "w" => 185.33, "h" => 32 })
    row = el("div", { "w" => 286, "h" => 32 }, style: tracks, children: [label, input])
    cells = compile(row)["children"].map { |child| child["grid"] }

    assert_equal(["CENTER", nil], cells.map { |cell| cell["vAlign"] })
    assert_equal [0, 1, 2], cells.last.values_at("row", "column", "columnSpan")
  end

  # A Select's trigger is w-fit: as wide as its value and chevron, not its column.
  def test_a_box_that_fits_its_content_hugs_in_a_block_and_in_a_grid_cell
    fitted = { "width" => "fit-content" }
    flex = { "display" => "flex" }
    value = el("span", { "w" => 38 })
    trigger = el("button", { "w" => 80, "h" => 36 }, style: flex, declared: fitted, children: [value])
    lower = el("span", { "y" => 40, "w" => 38 })
    wide = el("button", { "y" => 40, "w" => 448, "h" => 36 }, style: flex, children: [lower])
    column = el("div", { "w" => 448, "h" => 76 }, children: [trigger, wide])

    assert_equal(%w[HUG FILL], compile(column)["children"].map { |child| child.dig("sizing", "h") })

    tracks = { "display" => "grid", "gridTemplateColumns" => "200px", "gridTemplateRows" => "36px" }
    cell = el("button", { "w" => 80, "h" => 36 }, style: flex, declared: fitted, children: [el("span", { "w" => 38 })])
    grid = el("div", { "w" => 200, "h" => 36 }, style: tracks, children: [cell])

    assert_equal "HUG", compile(grid)["children"].first.dig("sizing", "h")
  end

  # Figma spreads a box's children with no gap at all: one that hugs them has no room to spread them,
  # and Chrome packs it with its gap, so it is packed (Select's trigger, its chevron 6 px from its value).
  def test_a_box_that_hugs_what_it_spreads_apart_packs_it_with_its_gap
    spread = { "display" => "flex", "flexDirection" => "row", "justifyContent" => "space-between",
               "columnGap" => "6px" }
    fitted = [el("span", { "w" => 32 }), el("span", { "x" => 38, "w" => 14 })]
    fit = { "width" => "fit-content" }
    trigger = el("button", { "w" => 60, "h" => 36 }, style: spread, declared: fit, children: fitted)
    apart = [el("span", { "y" => 40, "w" => 32 }), el("span", { "x" => 434, "y" => 40, "w" => 14 })]
    wide = el("button", { "y" => 40, "w" => 448, "h" => 36 }, style: spread, children: apart)
    column = el("div", { "w" => 448, "h" => 76 }, children: [trigger, wide])
    built = compile(column)["children"].map do |box|
      [box.dig("sizing", "h"), box.dig("layout", "primary"), box.dig("layout", "gap", "value")]
    end

    assert_equal [["HUG", "MIN", 6.0], ["FILL", "SPACE_BETWEEN", 402.0]], built
  end

  # Command's list, max-h-72, holds more than it shows: a window onto its items, it keeps Chrome's height.
  # A panel whose footer bleeds into its padding (-mb-4) holds nothing past its bottom, and still hugs.
  def test_a_box_that_clips_what_runs_past_its_bottom_keeps_its_height
    column = { "display" => "flex", "flexDirection" => "column" }
    items = [0, 36, 72].map { |y| el("div", { "y" => y, "w" => 200, "h" => 36 }) }
    list = el("div", { "w" => 200, "h" => 90 }, style: column.merge("overflowY" => "auto"), children: items)
    footer = el("div", { "y" => 40, "w" => 200, "h" => 36 }, style: { "marginBottom" => "-16px" })
    panel = el("div", { "w" => 200, "h" => 76 }, style: column.merge("overflowY" => "auto", "paddingBottom" => "16px"),
                                                 children: [el("div", { "w" => 200, "h" => 24 }), footer])

    assert_equal(%w[FIXED HUG], [list, panel].map { |box| compile(box).dig("sizing", "v") })
  end

  # Two texts of one size and weight, one spaced (a menu's shortcut, tracking-widest) and one not (a tag):
  # each its own style, so neither is drawn with the other's spacing.
  def test_a_texts_tracking_names_its_style
    plain = { "fontSize" => "12px", "fontWeight" => "500", "lineHeight" => "16px", "letterSpacing" => "normal" }
    tag = el("span", { "w" => 27, "h" => 16 }, style: plain, children: [word("Rails", 0, 27)])
    key = el("span", { "x" => 40, "w" => 30, "h" => 16 }, style: plain.merge("letterSpacing" => "1.2px"),
                                                          children: [word("Esc", 40, 30)])
    row = el("div", { "w" => 70, "h" => 16 }, style: { "display" => "flex", "flexDirection" => "row" },
                                              children: [tag, key])
    built = compiler
    names = each_text(built.variant(row)).map { |text| text["style"] }

    assert_equal %w[text-xs/medium text-xs/medium/tracking-widest], names
    assert_equal([0.0, 1.2], names.map { |name| built.text_styles.dig(name, "letterSpacing") })
  end

  # Capitals carry their case in their style (Sera's badges and titles): Figma unlinks a text from its style
  # when its case is set, so a style without it left 353 of Sera's 881 texts with none.
  def test_capitals_carry_their_case_in_their_style
    plain = { "fontSize" => "12px", "fontWeight" => "500", "lineHeight" => "16px", "letterSpacing" => "normal" }
    tag = el("span", { "w" => 27, "h" => 16 }, style: plain, children: [word("Rails", 0, 27)])
    badge = el("span", { "x" => 40, "w" => 30, "h" => 16 }, style: plain.merge("textTransform" => "uppercase"),
                                                            children: [word("New", 40, 30)])
    row = el("div", { "w" => 70, "h" => 16 }, style: { "display" => "flex", "flexDirection" => "row" },
                                              children: [tag, badge])
    built = compiler
    texts = each_text(built.variant(row))

    assert_equal(%w[text-xs/medium text-xs/medium/uppercase], texts.map { |each| each["style"] })
    assert_equal([nil, "UPPER"], texts.map { |each| built.text_styles.dig(each["style"], "textCase") })
    assert_equal([nil, "UPPER"], texts.map { |each| each["case"] })
  end

  # A code line under white-space: pre, its tokens colored spans and its indent and spaces kept as text: one
  # text with a range for each token, every space where it was, in Menlo (Figma cannot load Chrome's SF Mono).
  def test_a_code_line_is_one_monospace_text_with_its_spaces
    runs = [word("  ", 12, 16.86), token("belongs_to", 28.86, "rgb(10, 10, 10)"), word(" ", 113.16, 8.43),
            token(":customer", 121.59, "rgb(10, 48, 105)")]
    content = el("span", { "x" => 12, "w" => 185.45, "h" => 16 }, style: MONO.merge("display" => "inline"),
                                                                  colors: ink("rgb(10, 10, 10)"), children: runs)
    padded = MONO.merge("paddingLeft" => "12px", "paddingRight" => "12px")
    line = el("div", { "w" => 446, "h" => 22.75 }, style: padded, colors: ink("rgb(10, 10, 10)"), children: [content])
    built = compiler
    text = each_text(built.variant(line)).first
    drawn = [text["characters"], text["style"], built.text_styles.dig(text["style"], "family"),
             Array(text["ranges"]).map { it.values_at("start", "end") }]

    assert_equal ["  belongs_to :customer", "text-sm/regular/leading-relaxed/font-mono", "Menlo", [[13, 22]]], drawn
  end

  # Code Block's lines bleed past the code grid (-mx-3), which has no padding to hold them, into the padding
  # of the pre around it: that padding gives way, so the lines span the pre as in Chrome.
  def test_lines_bleeding_through_a_box_without_padding_take_the_padding_around_it
    lines = [13, 36].map do |y|
      el("span", { "x" => 1, "y" => y, "w" => 446, "h" => 23 },
         style: { "marginLeft" => "-12px", "marginRight" => "-12px" })
    end
    code = el("code", { "x" => 13, "y" => 13, "w" => 422, "h" => 46 }, children: lines)
    padded = %w[paddingTop paddingRight paddingBottom paddingLeft].to_h { |side| [side, "12px"] }
    pre = el("pre", { "x" => 1, "y" => 1, "w" => 446, "h" => 70 }, style: padded, children: [code])

    assert_equal [12.0, 0.0, 12.0, 0.0], compile(pre).dig("layout", "padding").values_at("t", "r", "b", "l")
  end

  MONO = { "fontFamily" => "ui-monospace, SFMono-Regular, Menlo, monospace", "fontSize" => "14px",
           "fontWeight" => "400", "lineHeight" => "22.75px", "letterSpacing" => "normal", "whiteSpace" => "pre" }.freeze

  def ink(color)
    facts.dig("cells", "card|default", "colors").transform_values { "rgba(0, 0, 0, 0)" }.merge("color" => color)
  end

  def token(text, x, color)
    width = text.length * 8.43
    el("span", { "x" => x, "w" => width, "h" => 16 }, style: MONO.merge("display" => "inline"), colors: ink(color),
                                                      children: [word(text, x, width)])
  end

  def each_text(node, out = [])
    out << node if node["type"] == "TEXT"
    Array(node["children"]).each { |child| each_text(child, out) }
    out
  end

  # A tag's remove button pulls the tag's right edge in by its negative margin (-mr-0.5): Figma has no
  # negative margin, so the padding on that side gives way, and the tag is Chrome's width.
  def test_a_rows_last_child_with_a_negative_margin_takes_the_padding_on_its_side
    row = { "display" => "flex", "flexDirection" => "row", "alignItems" => "center", "columnGap" => "4px",
            "paddingLeft" => "8px", "paddingRight" => "8px" }
    remove = el("button", { "x" => 42, "w" => 14, "h" => 14 }, style: { "display" => "flex", "marginRight" => "-2px" })
    tag = el("div", { "w" => 62, "h" => 22 }, style: row, children: [word("Rails", 8, 30), remove])
    padding = compile(tag).dig("layout", "padding")

    assert_equal [8.0, 6.0], padding.values_at("l", "r")
  end

  # A dialog's footer bleeds into the dialog's bottom padding (-mb-4), its tint reaching the edge: the
  # padding below gives way, and the dialog is Chrome's height. A footer that only runs past a box too
  # short for it, its margin not negative, takes nothing.
  def test_a_stacks_last_child_with_a_negative_margin_takes_the_padding_below_it
    stack = { "display" => "grid", "gridTemplateColumns" => "384px", "rowGap" => "16px",
              "paddingTop" => "16px", "paddingBottom" => "16px" }
    header = el("div", { "y" => 16, "w" => 384, "h" => 44 })
    bleeding = el("div", { "y" => 76, "w" => 384, "h" => 65 }, style: { "marginBottom" => "-16px" })
    dialog = el("div", { "w" => 384, "h" => 141 }, style: stack, children: [header, bleeding])
    plain = el("div", { "y" => 76, "w" => 384, "h" => 65 })
    short = el("div", { "w" => 384, "h" => 141 }, style: stack, children: [header, plain])
    padding = [dialog, short].map { compile(it).dig("layout", "padding").values_at("t", "b") }

    assert_equal [[16.0, 0.0], [16.0, 16.0]], padding
  end

  # The footer bleeds into the sides too (-mx-4): the side padding gives way, and the header is held in by
  # a frame whose padding is what was given, so the footer spans the dialog as in Chrome and the header
  # stays put. A separator bleeding mid-list (a menu's -mx-1) holds nothing in.
  def test_a_stacks_end_child_bleeding_sideways_takes_the_side_padding_and_the_rest_is_held_in
    stack = { "display" => "grid", "gridTemplateColumns" => "352px", "rowGap" => "16px", "paddingTop" => "16px",
              "paddingRight" => "16px", "paddingBottom" => "16px", "paddingLeft" => "16px" }
    bleed = { "marginLeft" => "-16px", "marginRight" => "-16px", "marginBottom" => "-16px" }
    header = el("div", { "x" => 16, "y" => 16, "w" => 352, "h" => 44 })
    footer = el("div", { "y" => 76, "w" => 384, "h" => 65 }, style: bleed)
    built = compile(el("div", { "w" => 384, "h" => 141 }, style: stack, children: [header, footer]))
    inset = built["children"].first

    assert_equal [16.0, 0.0, 0.0, 0.0], built.dig("layout", "padding").values_at("t", "r", "b", "l")
    held = [inset["name"], inset["children"].length, inset.dig("layout", "padding").values_at("l", "r")]

    assert_equal ["inset", 1, [16.0, 16.0]], held

    separator = el("div", { "x" => 12, "y" => 36, "w" => 136, "h" => 1 },
                   style: { "marginLeft" => "-4px", "marginRight" => "-4px" })
    items = [16, 41].map { |y| el("div", { "x" => 16, "y" => y, "w" => 128 }) }.insert(1, separator)
    list = stack.merge("gridTemplateColumns" => "128px")
    menu = compile(el("div", { "w" => 160, "h" => 77 }, style: list, children: items))

    assert_equal [16.0, 16.0, false], [*menu.dig("layout", "padding").values_at("l", "r"),
                                       menu["children"].any? { it["name"] == "inset" }]
  end

  # Tags as wide as their fit-content group, on one line: Figma draws each hugging text a whole pixel
  # wide, so the row and the group it fills widen by that much, and the last tag stays on the line.
  def test_a_wrapping_row_chrome_fills_to_the_pixel_widens_by_its_texts_rounding
    tag = { "display" => "flex", "flexDirection" => "row", "paddingLeft" => "8px", "paddingRight" => "8px" }
    tags = [el("div", { "w" => 36.5, "h" => 22 }, style: tag, children: [word("Rails", 8, 20.5)]),
            el("div", { "x" => 42.5, "w" => 36.5, "h" => 22 }, style: tag, children: [word("Ruby", 50.5, 20.5)])]
    wrap = { "display" => "flex", "flexDirection" => "row", "flexWrap" => "wrap", "columnGap" => "6px",
             "rowGap" => "6px" }
    grid = el("div", { "w" => 79, "h" => 22 }, style: wrap, declared: { "width" => "100%" }, children: tags)
    group = el("div", { "w" => 79, "h" => 22 }, style: { "display" => "flex", "flexDirection" => "column" },
                                                declared: { "width" => "fit-content" }, children: [grid])
    built = compile(group)

    assert_equal [80.0, 80.0], [built["w"], built.dig("children", 0, "w")]
  end

  # A table row's border is inside its cells' height in Chrome; Figma would add it below them.
  def test_a_table_row_keeps_its_height_with_its_border
    cells = [el("td", { "w" => 100, "h" => 36.5 }, style: { "display" => "table-cell" }),
             el("td", { "x" => 100, "w" => 100, "h" => 36.5 }, style: { "display" => "table-cell" })]
    row = el("tr", { "w" => 200, "h" => 36.5 }, style: { "display" => "table-row", "borderBottomWidth" => "1px" },
                                                children: cells)
    body = el("tbody", { "w" => 200, "h" => 36.5 }, style: { "display" => "table-row-group" }, children: [row])

    assert_equal([36.5, "FIXED"], compile(body)["children"].first.then { |node| [node["h"], node.dig("sizing", "v")] })
  end

  # The capture filled a text button's leading slot: its part is a hidden layer the boolean shows.
  def test_a_filled_in_icon_is_a_hidden_layer_its_boolean_shows
    svg = el("svg", { "x" => 16, "y" => 10, "w" => 16, "h" => 16 },
             attrs: { "data-icon" => "plus", "data-figma-optional" => "leading" },
             svg: facts.dig("cells", "icons|icon=plus", "svg"))
    icon = el("span", { "x" => 16, "y" => 10, "w" => 16, "h" => 16 }, attrs: { "data-slot" => "icon" }, children: [svg])
    button = el("button", { "w" => 120, "h" => 36 }, style: { "display" => "flex" }, children: [icon])
    part = compile(button)["children"].first

    assert_equal [false, "Leading icon"], part.values_at("visible", "toggle")
  end

  # A select's chevron sits against the right edge, centered: it stays there when the select is widened.
  def test_an_absolute_child_is_pinned_where_chrome_drew_it
    chevron = el("span", { "x" => 93, "y" => 10, "w" => 32, "h" => 16 }, style: { "position" => "absolute" })
    select = el("div", { "w" => 125, "h" => 36 }, declared: { "width" => "100%" })
    wrapper = el("div", { "w" => 125, "h" => 36 }, style: { "position" => "relative" }, children: [select, chevron])

    assert_equal({ "h" => "MAX", "v" => "CENTER" }, compile(wrapper)["children"].last["constraints"])
  end

  # A table's link: underlined in a muted color, set 4px below the text.
  def test_an_underline_keeps_its_color_and_offset
    run = { "kind" => "text", "text" => "Red Canary", "lines" => 1,
            "rect" => { "x" => 0, "y" => 0, "w" => 80, "h" => 20 } }
    line = { "display" => "inline", "textDecorationLine" => "underline",
             "textDecorationColor" => "rgba(10, 10, 10, 0.4)", "textUnderlineOffset" => "4px",
             "textDecorationThickness" => "auto" }
    link = el("a", { "w" => 80, "h" => 20 }, style: line, children: [run])
    text = compile(el("div", { "w" => 200, "h" => 20 }, children: [link]))["children"].first

    assert_equal "UNDERLINE", text["decoration"]
    assert_in_delta 0.4, text.dig("underline", "color", "opacity"), 0.01
    assert_equal [4.0, nil], text["underline"].values_at("offset", "thickness")
  end

  # Figma rounds an auto-sized text's height up (19.25 to 20): one line on a fractional line height is capped
  # at its line, and several lines at theirs (Sera's Sheet description, two of 22.75, was 46); a whole-pixel
  # line, or lines that make a whole pixel (two of 19.5), are left to hug.
  def test_lines_of_a_fractional_height_are_held_to_it
    title = lambda do |line, lines|
      run = { "kind" => "text", "text" => "Basic Item", "lines" => lines,
              "rect" => { "x" => 0, "y" => 1, "w" => 70, "h" => 17 } }
      label = el("div", { "w" => 70, "h" => line * lines }, style: { "display" => "flex", "flexDirection" => "row",
                                                                     "lineHeight" => "#{line}px" }, children: [run])
      description = el("p", { "y" => line * lines, "w" => 200, "h" => 20 })
      column = el("div", { "w" => 200, "h" => 60 }, style: { "display" => "flex", "flexDirection" => "column" },
                                                    children: [label, description])
      compile(column).dig("children", 0, "children", 0)
    end

    assert_in_delta 19.25, title.call(19.25, 1)["maxHeight"], 0.001
    refute title.call(20, 1).key?("maxHeight")
    assert_in_delta 38.5, title.call(19.25, 2)["maxHeight"], 0.001
    refute title.call(19.5, 2).key?("maxHeight")
  end

  # An item's title and description: the title's box puts the description where Chrome draws
  # it (a line at 22.5 is drawn at 23, one at 25.25 at 25), and the description's gives the
  # column back its height.
  def test_a_column_puts_each_text_where_chrome_draws_it
    item = lambda do |title_line, title_y, description_line, description_y|
      run = lambda do |text, y|
        { "kind" => "text", "text" => text, "lines" => 1, "rect" => { "x" => 0, "y" => y, "w" => 70, "h" => 15 } }
      end
      title = el("div", { "y" => title_y, "w" => 70, "h" => title_line },
                 style: { "display" => "flex", "flexDirection" => "row", "lineHeight" => "#{title_line}px" },
                 children: [run.call("Basic Item", title_y)])
      description = el("p", { "y" => description_y - 2, "w" => 200, "h" => description_line },
                       style: { "lineHeight" => "#{description_line}px" },
                       children: [run.call("A simple item", description_y)])
      column = el("div", { "w" => 200, "h" => title_line + 4 + description_line },
                  style: { "display" => "flex", "flexDirection" => "column", "rowGap" => "4px" },
                  children: [title, description])
      kids = compile(column)["children"]
      [kids.dig(0, "children", 0), kids[1]].map { |text| text.slice("maxHeight", "minHeight") }
    end

    assert_equal [{}, { "maxHeight" => 19.0 }], item.call(16.5, 0, 19.5, 22.5)
    assert_equal [{ "maxHeight" => 19.0 }, { "minHeight" => 20.25 }], item.call(19.25, 1, 20, 25.25)
  end

  # A Fieldset's Field 71.5 px tall puts the next row of Fields on a half pixel, where Chrome draws
  # them a half pixel lower: an instance that hugs, followed by a layer, is held to land it there.
  def test_an_instance_in_a_column_holds_the_height_that_places_what_follows
    codes = { "poetry/ui/input" => { "texts" => { "Placeholder" => { "to" => "option", "name" => "placeholder" } } } }
    stack = { "display" => "flex", "flexDirection" => "column", "rowGap" => "8px" }
    column = ->(*kids) { el("div", { "w" => 200, "h" => 80 }, style: stack, children: kids) }
    input = el("input", { "w" => 200, "h" => 35.5 }, attrs: { "data-component" => "input" },
                                                     input: { "value" => "", "placeholder" => "City" })
    note = el("p", { "y" => 43.5, "w" => 200, "h" => 20 }, style: { "lineHeight" => "20px" },
                                                           children: [line("Where you live", 45.5, 17)])
    held = compiler(codes: codes).variant(column.call(input, note))["children"]
    alone = compiler(codes: codes).variant(column.call(input))["children"]

    assert_equal ["INSTANCE", 36.0], [held.first["type"], held.first["minHeight"]]
    assert_nil held.first["maxHeight"]
    assert_equal [nil, nil], alone.first.values_at("minHeight", "maxHeight")
  end

  # A Questionnaire's actions: min-h-11 stretches the grid's one row to 44, its 28 px button
  # centred at 8; a row that hugged would shrink to the button and put it at the top.
  def test_a_lone_grid_row_stretched_by_its_box_fills_it
    grid = lambda do |height, min|
      button = el("button", { "x" => 156, "y" => (height - 28) / 2.0, "w" => 44, "h" => 28 })
      style = { "display" => "grid", "gridTemplateColumns" => "150px 44px", "gridTemplateRows" => "#{height}px",
                "alignItems" => "center", "columnGap" => "6px" }
      declared = min ? { "min-height" => "calc(var(--spacing) * 11)" } : {}
      compile(el("div", { "w" => 200, "h" => height }, style: style, children: [button], declared: declared))
    end

    assert_equal [{ "type" => "FLEX", "value" => 1 }], grid.call(44, true).dig("layout", "grid", "rows")
    assert_equal [{ "type" => "HUG" }], grid.call(28, true).dig("layout", "grid", "rows")
    assert_equal [{ "type" => "HUG" }], grid.call(44, false).dig("layout", "grid", "rows")
  end

  # A Questionnaire's description, a 19.5 px line, then its choices at 82.5 and a box after them:
  # Chrome draws a box from its position rounded half up, the choices from 83, so the
  # description's box is 20 (Figma's own), not held to 19.5.
  def test_a_text_places_the_boxes_after_it_on_the_whole_pixel
    column = { "display" => "flex", "flexDirection" => "column" }
    description = el("p", { "y" => 51, "w" => 200, "h" => 19.5 }, style: { "lineHeight" => "19.5px" },
                                                                  children: [line("Choose a direction", 53, 15)])
    choice = ->(y) { el("label", { "y" => y, "w" => 200, "h" => 57 }, colors: filled) }
    choices = el("div", { "y" => 82.5, "w" => 200, "h" => 120 }, style: column.merge("rowGap" => "6px"),
                                                                 children: [choice.call(82.5), choice.call(145.5)])
    actions = el("div", { "y" => 214.5, "w" => 200, "h" => 44 }, colors: filled)
    item = el("div", { "y" => 51, "w" => 200, "h" => 207.5 }, style: column.merge("rowGap" => "12px"),
                                                              children: [description, choices, actions])

    assert_equal({}, compile(item).dig("children", 0).slice("maxHeight", "minHeight"))
  end

  # An Empty's description, then its content: a button at 31.5, drawn from 32, its label in it at
  # 35.75, drawn at 36. The button's edge is what lands: the description's box is 20, not 19.75.
  def test_a_layer_whose_top_is_a_box_goes_where_that_edge_is_drawn
    column = { "display" => "flex", "flexDirection" => "column", "rowGap" => "12px" }
    description = el("p", { "w" => 200, "h" => 19.5 }, style: { "lineHeight" => "19.5px" },
                                                       children: [line("Get started", 2, 15)])
    label = el("span", { "x" => 8, "y" => 33.75, "w" => 80, "h" => 20 }, style: { "lineHeight" => "20px" },
                                                                         children: [line("Create project", 35.75, 15)])
    button = el("div", { "y" => 31.5, "w" => 96, "h" => 24 }, style: { "paddingLeft" => "8px" },
                                                              children: [label], colors: filled)
    content = el("div", { "y" => 31.5, "w" => 200, "h" => 24 }, style: column, children: [button])
    empty = el("div", { "w" => 200, "h" => 55.5 }, style: column, children: [description, content])

    assert_equal({}, compile(empty).dig("children", 0).slice("maxHeight", "minHeight"))
  end

  # A Markdown's code block, its lines fixed (no text box to hold), then a margin and its table at
  # 88.75, drawn from 89, and a quote after it: the margin's spacer takes the quarter pixel.
  def test_a_margins_spacer_lands_the_box_after_it_where_chrome_draws_it
    list = el("div", { "w" => 200, "h" => 20 })
    code = el("pre", { "y" => 20, "w" => 200, "h" => 48.75 }, colors: filled)
    table = el("div", { "y" => 88.75, "w" => 200, "h" => 40 }, colors: filled)
    quote = el("blockquote", { "y" => 128.75, "w" => 200, "h" => 20 }, colors: filled)
    prose = el("div", { "w" => 200, "h" => 148.75 }, children: [list, code, table, quote])
    stack = compile(prose)["children"].map { |kid| kid["name"] == "spacer" ? kid["h"] : kid["name"] }

    assert_equal ["div", "pre", 20.25, "div", "blockquote"], stack
  end

  # A Table's caption, centred across it and last: moved by its margin it would end the table
  # half a pixel lower than Chrome's, with no box to hold it back, so the margin stays.
  def test_a_margins_spacer_leaves_a_last_layer_whose_end_cannot_be_held
    run = { "kind" => "text", "text" => "A list of your recent invoices.", "lines" => 1,
            "rect" => { "x" => 21, "y" => 92.5, "w" => 158, "h" => 17 } }
    centred = { "textAlign" => "center", "lineHeight" => "17px" }
    caption = el("p", { "y" => 92.5, "w" => 200, "h" => 17 }, style: centred, children: [run])
    head = el("div", { "w" => 200, "h" => 40 }, colors: filled)
    foot = el("div", { "y" => 40, "w" => 200, "h" => 36.5 }, colors: filled)
    table = compile(el("div", { "w" => 200, "h" => 109.5 }, children: [head, foot, caption]))
    caption_node = table["children"].last

    assert_equal [16.0, "FILL"], [table["children"][2]["h"], caption_node.dig("sizing", "h")]
  end

  # A Meter's label and value, 19.5 px lines, wrap above its track at 31.5: Chrome draws the track
  # from 32, so the line they make is held at 20 (Figma's own box) and the track lands there.
  def test_a_wrapping_rows_line_lands_the_next_line_where_chrome_draws_it
    span = lambda do |text, x|
      el("span", { "x" => x, "w" => 76, "h" => 19.5 }, style: { "lineHeight" => "19.5px" },
                                                       children: [line(text, 2, 15)])
    end
    track = el("div", { "y" => 31.5, "w" => 448, "h" => 4 }, declared: { "width" => "100%" }, colors: filled)
    meter = el("div", { "w" => 448, "h" => 35.5 },
               style: { "display" => "flex", "flexDirection" => "row", "flexWrap" => "wrap", "rowGap" => "12px",
                        "columnGap" => "12px" },
               children: [span.call("Storage used", 0), span.call("62%", 372), track])
    kids = compile(meter)["children"]

    assert_equal([{}, {}], kids.first(2).map { |text| text.slice("maxHeight", "minHeight") })
    assert_equal "FRAME", kids[2]["type"]
  end

  # A Trace's title and time, 19.5 px lines, tie for their row's height above a panel whose first
  # line Chrome draws half a pixel lower: both are held, at Figma's own 20.
  def test_texts_tied_for_a_rows_height_are_held_alike
    column = { "display" => "flex", "flexDirection" => "column", "rowGap" => "6px" }
    span = lambda do |text, x|
      el("span", { "x" => x, "w" => 60, "h" => 19.5 }, style: { "lineHeight" => "19.5px" },
                                                       children: [line(text, 2, 15)])
    end
    across = { "display" => "flex", "flexDirection" => "row", "columnGap" => "8px" }
    figures = { "lineHeight" => "19.5px", "fontVariantNumeric" => "tabular-nums" }
    time = el("span", { "x" => 68, "w" => 24, "h" => 19.5 }, style: figures, children: [line("0.4s", 2, 15)])
    row = el("div", { "w" => 200, "h" => 19.5 }, style: across, children: [span.call("Ran git status", 0), time])
    code = el("p", { "y" => 25.5, "w" => 200, "h" => 20 }, style: { "lineHeight" => "20px" },
                                                           children: [line("M app/models/invoice.rb", 27.5, 15)])
    panel = el("div", { "y" => 25.5, "w" => 200, "h" => 20 }, style: column, children: [code])
    box = el("div", { "y" => 51.5, "w" => 200, "h" => 20 }, colors: filled)
    texts = compile(el("div", { "w" => 200, "h" => 71.5 }, style: column, children: [row, panel, box]))
            .dig("children", 0, "children")

    assert_equal([{}, {}], texts.map { |text| text.slice("maxHeight", "minHeight") })
  end

  def line(text, y, height)
    { "kind" => "text", "text" => text, "lines" => 1, "rect" => { "x" => 13, "y" => y, "w" => 120, "h" => height } }
  end

  def filled
    facts.dig("cells", "card|default")["colors"].transform_values { "rgba(0, 0, 0, 0)" }
                                                .merge("backgroundColor" => "rgb(240, 240, 240)")
  end

  # A Bubble 40.75 px tall: Chrome draws its edge on the whole pixel, at 41, so its line keeps
  # Figma's rounded box (23 px, not 22.75) and the bubble ends there too.
  def test_a_column_ending_a_drawn_box_ends_on_the_whole_pixel
    column = { "display" => "flex", "flexDirection" => "column" }
    content = el("div", { "w" => 200, "h" => 40.75 },
                 style: column.merge("paddingTop" => "9px", "paddingBottom" => "9px", "lineHeight" => "22.75px"),
                 children: [line("Sounds good", 11, 17)], colors: filled)
    bubble = compile(el("div", { "w" => 200, "h" => 40.75 }, style: column, children: [content]))

    refute bubble.dig("children", 0, "children", 0).key?("maxHeight")
  end

  # An Attachment's name and size, a 35.5 px column centred beside a 40 px box at 11.25:
  # Chrome draws the name at 11, so the column takes Figma's rounded boxes (18 + 2 + 16) and
  # centres at 11, the size landing at 31 as Chrome draws it.
  def test_a_centred_column_places_its_first_text_through_its_height
    media = el("div", { "x" => 9, "y" => 9, "w" => 40, "h" => 40 }, declared: { "height" => "40px" }, colors: filled)
    name = el("p", { "y" => 11.25, "w" => 120, "h" => 17.5 }, style: { "lineHeight" => "17.5px" },
                                                              children: [line("quarterly-report", 11.25, 17)])
    size = el("p", { "y" => 30.75, "w" => 120, "h" => 16 }, style: { "lineHeight" => "16px" },
                                                            children: [line("1.2 MB", 30.75, 15)])
    column = el("div", { "y" => 11.25, "w" => 120, "h" => 35.5 },
                style: { "display" => "flex", "flexDirection" => "column", "rowGap" => "2px" }, children: [name, size])
    row = el("div", { "w" => 200, "h" => 58 },
             style: { "display" => "flex", "flexDirection" => "row", "flexWrap" => "wrap", "alignItems" => "center",
                      "columnGap" => "8px",
                      "paddingTop" => "9px", "paddingBottom" => "9px", "paddingLeft" => "9px" },
             children: [media, column], colors: filled)
    texts = compile(row).dig("children", 1, "children")

    assert_equal([{}, {}], texts.map { |text| text.slice("maxHeight", "minHeight") })
  end

  # A Fieldset's legend and hint, then its fields: the first field's label is measured at 55.5
  # and drawn at 56, so the hint keeps Figma's rounded box (20 px, not 19.5) and puts the
  # fields where their labels are drawn.
  def test_a_text_places_the_section_after_it_by_its_first_text
    legend = el("p", { "y" => 0, "w" => 200, "h" => 20 }, style: { "lineHeight" => "20px" },
                                                          children: [line("Address information", 1, 17)])
    hint = el("p", { "y" => 22, "w" => 200, "h" => 19.5 }, style: { "lineHeight" => "19.5px" },
                                                           children: [line("We need your address", 24, 15)])
    label = el("label", { "y" => 57.5, "w" => 200, "h" => 12 }, style: { "lineHeight" => "12px" },
                                                                children: [line("Street address", 55.5, 15)])
    input = el("div", { "y" => 75.5, "w" => 200, "h" => 32 }, declared: { "height" => "32px" }, colors: filled)
    fields = el("div", { "y" => 57.5, "w" => 200, "h" => 50 },
                style: { "display" => "flex", "flexDirection" => "column", "rowGap" => "6px" },
                children: [label, input])
    set = el("fieldset", { "w" => 200, "h" => 107.5 },
             style: { "display" => "flex", "flexDirection" => "column", "rowGap" => "2px" },
             children: [legend, hint, fields])
    kids = compile(set)["children"]

    assert_equal([{}, {}], kids.first(2).map { |text| text.slice("maxHeight", "minHeight") })
  end

  # A Field set horizontally: its label's row is 19.5 px, so the description's row starts at
  # 31.5 and Chrome draws it at 32. The label's row is fixed half a pixel taller and the last
  # row half a pixel shorter: the description lands where Chrome draws it, the Field keeps its
  # 52.5 px. With a label row of whole pixels the rows still hug.
  def test_a_grid_row_starts_where_chrome_draws_its_first_text
    rows = lambda do |label_row|
      tracks = { "display" => "grid", "gridTemplateColumns" => "18px 418px",
                 "gridTemplateRows" => "#{label_row}px 21px", "columnGap" => "12px", "rowGap" => "12px" }
      start = label_row + 12
      label = el("label", { "x" => 30, "w" => 120, "h" => label_row }, style: { "lineHeight" => "#{label_row}px" },
                                                                       children: [line("Email newsletter", 1, 17)])
      box = el("div", { "y" => (label_row - 18) / 2.0, "w" => 18, "h" => 18 }, declared: { "height" => "18px" },
                                                                               colors: filled)
      sent = line("Sent weekly", start + 2, 17)
      description = el("p", { "x" => 30, "y" => start, "w" => 418, "h" => 21 }, style: { "lineHeight" => "21px" },
                                                                                children: [sent])
      field = el("div", { "w" => 448, "h" => start + 21 }, style: tracks, children: [label, box, description])
      compile(field).dig("layout", "grid", "rows")
    end

    assert_equal [{ "type" => "FIXED", "value" => 20.0 }, { "type" => "FIXED", "value" => 20.5 }], rows.call(19.5)
    assert_equal [{ "type" => "HUG" }, { "type" => "HUG" }], rows.call(20)
  end

  # A responsive Field: its input, declared 100% wide, alone in an auto column. Figma's column
  # would hug a child that fills it and shrink it to the input's smallest width; the input keeps
  # the 192 px Chrome gave it. In a 1fr column the input still fills.
  def test_a_child_filling_an_auto_column_alone_keeps_its_width
    input = lambda do |authored|
      tracks = { "display" => "grid", "gridTemplateColumns" => "248px 192px", "gridTemplateRows" => "36px",
                 "columnGap" => "8px", "rowGap" => "0px" }
      label = el("label", { "w" => 90, "h" => 14 }, children: [line("Display name", 0, 14)])
      box = el("div", { "x" => 256, "w" => 192, "h" => 36 }, declared: { "width" => "100%", "height" => "36px" },
                                                             colors: filled)
      field = el("div", { "w" => 448, "h" => 36 }, style: tracks,
                                                   declared: { "grid-template-columns" => authored },
                                                   children: [label, box])
      compile(field)["children"].last
    end

    assert_equal({ "h" => "FIXED", "v" => "FIXED" }, input.call("1fr auto")["sizing"])
    assert_in_delta 192, input.call("1fr auto")["w"]
    assert_equal "FILL", input.call("1fr 1fr").dig("sizing", "h")
  end

  # A robosite Item: a wrapping row with a border, 55.25 px tall, which Chrome draws 55 where it
  # draws a Bubble 40.75 px tall 41. Its description puts the end back where Chrome measured it
  # (18 + 0.25, after a title held to 19), not on the device pixel.
  def test_a_wrapping_row_keeps_its_measured_height
    title = el("div", { "y" => 9, "w" => 70, "h" => 19.25 },
               style: { "display" => "flex", "flexDirection" => "row", "lineHeight" => "19.25px" },
               children: [line("Basic Item", 10, 17)])
    description = el("p", { "y" => 28.25, "w" => 200, "h" => 18 }, style: { "lineHeight" => "18px" },
                                                                   children: [line("A simple item", 29.25, 15)])
    content = el("div", { "y" => 9, "w" => 200, "h" => 37.25 },
                 style: { "display" => "flex", "flexDirection" => "column" }, children: [title, description])
    item = el("div", { "w" => 220, "h" => 55.25 },
              style: { "display" => "flex", "flexDirection" => "row", "flexWrap" => "wrap", "alignItems" => "center",
                       "paddingTop" => "9px", "paddingBottom" => "9px" },
              children: [content], colors: filled)
    texts = compile(item).dig("children", 0, "children")

    assert_equal([{ "maxHeight" => 19.0 }, { "minHeight" => 18.25 }],
                 [texts.dig(0, "children", 0), texts[1]].map { |text| text.slice("maxHeight", "minHeight") })
  end

  # A button's label, centred in a row of fixed height: its height moves nothing, so no cap.
  def test_a_label_centred_in_a_fixed_row_is_not_held
    run = { "kind" => "text", "text" => "Save changes", "lines" => 1,
            "rect" => { "x" => 25, "y" => 4.25, "w" => 80, "h" => 15 } }
    button = el("button", { "w" => 130, "h" => 24 }, style: { "display" => "flex", "flexDirection" => "row",
                                                              "alignItems" => "center", "lineHeight" => "19.5px" },
                                                     declared: { "height" => "24px" }, children: [run])
    label = compile(button)["children"].find { |kid| kid["type"] == "TEXT" }

    refute label.key?("maxHeight")
  end

  # A menu trigger: its label, then its chevron 4px further (a margin, not a gap).
  def test_a_margin_after_a_text_run_in_a_row_is_kept
    run = { "kind" => "text", "text" => "Products", "lines" => 1,
            "rect" => { "x" => 16, "y" => 10, "w" => 60, "h" => 17 } }
    chevron = el("span", { "x" => 80, "y" => 12, "w" => 12, "h" => 12 })
    trigger = el("button", { "w" => 108, "h" => 36 }, style: { "display" => "flex", "flexDirection" => "row" },
                                                      children: [run, chevron])
    row = compile(trigger)

    assert_in_delta 4, row.dig("layout", "gap", "value"), 0.01
  end

  def word(text, x, w)
    { "kind" => "text", "text" => text, "lines" => 1, "rect" => { "x" => x, "y" => 4, "w" => w, "h" => 20 } }
  end

  # A citation's number in tabular figures, which Figma cannot draw: it keeps Chrome's width.
  def test_a_tabular_number_keeps_chromes_width
    figures = { "display" => "inline-flex", "fontVariantNumeric" => "tabular-nums" }
    chip = el("span", { "w" => 22, "h" => 22 }, style: figures, children: [word("1", 6, 7.92)])
    text = compile(chip)["children"].first

    assert_equal ["FIXED", 7.92], [text.dig("sizing", "h"), text["w"]]
  end

  # A paragraph's runs keep their own lines and slant: a link's underline in its muted color, a deleted
  # word's line through it, an emphasis in italics.
  def test_a_paragraphs_runs_keep_their_lines_and_slant
    text = each_text(compile(paragraph(inline("a", "guide", UNDERLINED), inline("del", "today", STRUCK),
                                       inline("em", "very", "fontStyle" => "italic")))).first
    looks = text["ranges"].to_h do |range|
      [text["characters"][range["start"]...range["end"]], range.values_at("decoration", "style")]
    end

    assert_equal({ "guide" => ["UNDERLINE", nil], "today" => ["STRIKETHROUGH", nil],
                   "very" => [nil, "#{text["style"]}/italic"] }, looks)
    assert_in_delta 0.3, text["ranges"].first.dig("underline", "color", "opacity"), 0.001
  end

  # Inline code's padding stands between it and the words beside it. Figma's text has no boxes, so it is
  # the spacing after the character before the code and after the code's last character.
  def test_inline_codes_padding_is_the_spacing_around_it
    padded = { "paddingLeft" => "4.3px", "paddingRight" => "4.3px" }
    text = each_text(compile(paragraph(inline("code", "late?", padded)))).first
    spacing = text["ranges"].select { it["letterSpacing"] }.map { it.values_at("start", "letterSpacing") }

    assert_equal "See the late?", text["characters"]
    assert_equal [[7, 4.3], [12, 4.3]], spacing
  end

  # A list item's bullet, drawn by CSS outside the item: a text out of auto layout in the list, where
  # Chrome drew it, named so the reverse writer leaves it to the list's CSS.
  def test_a_list_items_bullet_is_a_text_where_chrome_drew_it
    face = { "fontFamily" => "Inter", "fontSize" => "16px", "fontWeight" => "400", "fontStyle" => "normal",
             "lineHeight" => "28px", "letterSpacing" => "normal", "textTransform" => "none" }
    bullet = { "text" => "•", "color" => "rgb(115, 115, 115)", "style" => face,
               "rect" => { "x" => 6, "y" => 2, "w" => 5.6, "h" => 28 } }
    shown = { "display" => "list-item", "paddingLeft" => "6.4px" }
    item = el("li", { "x" => 24, "w" => 376, "h" => 28 }, style: shown, colors: ink("rgb(10, 10, 10)"),
                                                          marker: bullet, children: [word("It fits", 30.4, 50)])
    list = el("ul", { "w" => 400, "h" => 28 }, style: { "paddingLeft" => "24px" }, children: [item])
    drawn = compile(list)["children"].find { it["name"] == "::marker" }

    assert_equal ["•", true, "HUG", 6.0, 2.0], [drawn["characters"], drawn["absolute"], drawn.dig("sizing", "h"),
                                                drawn["x"], drawn["y"]]
  end

  # A link Button's underline is set on the button and drawn through its label, a span of its own. CSS
  # carries no line into an inline block's content.
  def test_a_line_set_around_a_text_is_drawn_through_it_but_not_into_an_inline_block
    label = el("span", { "w" => 40 }, style: { "display" => "contents" }, children: [word("Save", 0, 40)])
    hovered = { "display" => "inline-flex", "textUnderlineOffset" => "4px" }.merge(UNDERLINED)
    button = el("button", { "w" => 40, "h" => 32 }, style: hovered, colors: ink("rgb(10, 10, 10)"), children: [label])
    chip = el("span", { "w" => 40 }, style: { "display" => "inline-block" }, children: [word("Soon", 0, 40)])
    note = el("p", { "w" => 40, "h" => 24 }, style: UNDERLINED, children: [chip])

    label_text = each_text(compile(button)).first

    assert_equal ["UNDERLINE", 4.0], [label_text["decoration"], label_text.dig("underline", "offset")]
    assert_nil each_text(compile(note)).first["decoration"]
  end

  # Figma gives a text bound to a property one decoration across its set, the default variant's: where
  # Link's variants differ, none keeps it, and the underlined one has its line as a layer of its own where
  # Chrome draws it, the baseline (16 px into a 16 px Inter box) plus the offset.
  def test_an_underline_some_variants_have_is_a_layer_of_its_own
    figma = compiler
    box = { "x" => 0, "y" => 2, "w" => 40.5, "h" => 20 }
    face = { "display" => "inline-flex", "fontSize" => "16px", "lineHeight" => "24px" }
    variants = [{}, UNDERLINED.merge("textUnderlineOffset" => "4px")].map do |look|
      run = word("Docs", 0, 40.5).merge("rect" => box)
      shown = face.merge(look)
      link = el("a", { "w" => 40.5, "h" => 24 }, style: shown, colors: ink("rgb(10, 10, 10)"), children: [run])
      { "props" => {}, "tree" => figma.variant(link, roles: { "text" => { text: "Label" } }) }
    end
    figma.underline_layers(variants)
    plain, underlined = variants.map { it["tree"] }
    line = underlined["children"].find { it["name"] == "::underline" }

    assert_equal [nil, nil, "UNDERLINE"], [plain, underlined].map { each_text(it).first["decoration"] } +
                                          [each_text(underlined).first["lined"]]
    assert_equal [0, 22.0, 40.5, 1, true, { "h" => "STRETCH", "v" => "MIN" }, true],
                 line.values_at("x", "y", "w", "h", "absolute", "constraints", "afterSizing")
    assert_in_delta 0.3, line.dig("fills", 0, "opacity"), 0.001
    refute(plain["children"].any? { it["name"] == "::underline" })
  end

  # A layer out of auto layout does not follow its text: a Button's icon, filled in for the capture and hidden
  # in Figma, takes no room in its row there, so the line starts where Figma sets the label.
  def test_an_underline_layer_starts_where_figma_sets_its_text_past_a_hidden_icon
    variants = [nil, "UNDERLINE"].map do |drawn|
      label = { "type" => "TEXT", "name" => "label", "x" => 45, "y" => 12, "w" => 108, "h" => 15,
                "property" => "Label", "decoration" => drawn }.compact
      icon = { "type" => "FRAME", "name" => "icon", "x" => 25, "w" => 14, "visible" => false }
      row = { "type" => "FRAME", "sizing" => { "h" => "HUG", "v" => "FIXED" },
              "layout" => { "mode" => "HORIZONTAL", "gap" => { "value" => 6 } }, "children" => [icon, label] }
      { "props" => {}, "tree" => row }
    end
    compiler.underline_layers(variants)

    assert_in_delta 25, variants.last.dig("tree", "children").last["x"], 0.001
  end

  # An icon-only Button hides its label behind a boolean; its line hides with it and is bound to the same boolean.
  def test_an_underline_layer_shows_only_with_its_text
    variants = [[nil, nil], ["UNDERLINE", false]].map do |drawn, shown|
      label = { "type" => "TEXT", "name" => "label", "x" => 33, "y" => 9, "w" => 93, "h" => 17, "property" => "Label",
                "decoration" => drawn, "visible" => shown, "toggle" => ("Text" if drawn) }.compact
      row = { "type" => "FRAME", "sizing" => { "h" => "FIXED", "v" => "FIXED" },
              "layout" => { "mode" => "HORIZONTAL", "gap" => { "value" => 8 } }, "children" => [label] }
      { "props" => {}, "tree" => row }
    end
    compiler.underline_layers(variants)

    assert_equal [false, "Text"], variants.last.dig("tree", "children").last.values_at("visible", "toggle")
  end

  UNDERLINED = { "textDecorationLine" => "underline", "textDecorationColor" => "rgba(10, 10, 10, 0.3)" }.freeze
  STRUCK = { "textDecorationLine" => "line-through" }.freeze

  # "See the", then each inline element, as a paragraph of one line.
  def paragraph(*inlines)
    lead = word("See the", 0, 50).merge("spaceAfter" => true)
    el("p", { "w" => 400, "h" => 24 }, style: { "lineHeight" => "24px" }, colors: ink("rgb(10, 10, 10)"),
                                       children: [lead, *inlines])
  end

  def inline(tag, characters, style)
    el(tag, { "x" => 60 }, style: { "display" => "inline", "lineHeight" => "24px" }.merge(style),
                           colors: ink("rgb(10, 10, 10)"),
                           children: [word(characters, 60, 40).merge("spaceBefore" => true)])
  end

  # A button's label is centred in CSS, but its box hugs it. Figma widens a hugging box to the next
  # whole pixel, so the label is set from its left, where Chrome draws it.
  def test_a_centred_label_that_hugs_its_text_is_set_from_its_left
    centred = { "display" => "inline-flex", "flexDirection" => "row", "alignItems" => "center",
                "justifyContent" => "center", "textAlign" => "center", "paddingLeft" => "8px", "paddingRight" => "8px" }
    button = el("button", { "w" => 96.03, "h" => 24 }, style: centred, children: [word("Save changes", 8, 80.03)])
    label = compile(button)["children"].first

    assert_equal %w[LEFT HUG], [label["align"], label.dig("sizing", "h")]
  end

  # A centred heading across its column: its box is the column's width, so it stays centred.
  def test_a_centred_line_across_its_column_stays_centred
    column = { "display" => "flex", "flexDirection" => "column", "alignItems" => "stretch" }
    heading = el("h2", { "w" => 400, "h" => 28 }, style: { "textAlign" => "center" },
                                                  children: [word("Pricing", 170, 60)])
    title = compile(el("div", { "w" => 400, "h" => 28 }, style: column, children: [heading]))["children"].first

    assert_equal %w[CENTER FILL], [title["align"], title.dig("sizing", "h")]
  end

  # A button stretched across a vertical group centres its label's box, so the label stays centred.
  def test_a_label_its_button_centres_stays_centred
    centred = { "display" => "flex", "flexDirection" => "row", "alignItems" => "center",
                "justifyContent" => "center", "textAlign" => "center" }
    button = el("button", { "w" => 200, "h" => 32 }, style: centred, children: [word("Archive", 72, 56.4)])
    group = el("div", { "w" => 200, "h" => 32 },
               style: { "display" => "flex", "flexDirection" => "column", "alignItems" => "stretch" },
               children: [button])
    label = compile(group)["children"].first["children"].first

    assert_equal %w[CENTER HUG], [label["align"], label.dig("sizing", "h")]
  end

  # A toolbar's Buttons, stretched down its column: their main hugs its label and sets it left, so each
  # instance centres its own. A Button that hugs its label keeps its main's.
  def test_a_stretched_button_instance_centres_its_label
    centred = { "display" => "inline-flex", "flexDirection" => "row", "alignItems" => "center",
                "justifyContent" => "center", "textAlign" => "center" }
    component = { "data-component" => "button" }
    stretched = el("button", { "w" => 200, "h" => 32 },
                   style: centred.merge("alignSelf" => "stretch"), attrs: component,
                   children: [word("Bold", 80, 30.2)])
    hugging = el("button", { "y" => 40, "w" => 46.2, "h" => 32 },
                 style: centred.merge("alignSelf" => "flex-start"), attrs: component,
                 children: [word("Link", 8, 30.2)])
    column = { "display" => "flex", "flexDirection" => "column", "alignItems" => "stretch", "rowGap" => "8px" }
    held = compile(el("div", { "w" => 200, "h" => 72 }, style: column, children: [stretched, hugging]))["children"]
    placed = held.map { |node| [node["type"], node.dig("sizing", "h"), node["align"]] }

    assert_equal [%w[INSTANCE FILL CENTER], ["INSTANCE", "HUG", nil]], placed
  end

  # A data table holds an Input with a value and a pager's Previous Button with a leading chevron:
  # each instance carries its own content, not just its variant.
  def test_a_nested_component_carries_its_value_and_leading_icon
    codes = { "poetry/ui/input" => { "texts" => { "Placeholder" => { "to" => "option", "name" => "placeholder" } } },
              "poetry/ui/button" => { "texts" => { "Label" => { "to" => "content" } },
                                      "swaps" => { "Leading" => { "name" => "leading",
                                                                  "toggle" => "Leading icon" } } } }
    input = el("input", { "w" => 200, "h" => 32 }, attrs: { "data-component" => "input" },
                                                   input: { "value" => "inv", "placeholder" => "Filter" })
    drawing = facts.dig("cells", "icons|icon=plus", "svg")
    chevron = el("svg", { "x" => 8, "y" => 10, "w" => 16, "h" => 16 }, attrs: { "data-icon" => "plus" }, svg: drawing)
    button = el("button", { "y" => 40, "w" => 100, "h" => 36 },
                attrs: { "data-component" => "button", "data-size" => "default" },
                children: [chevron, word("Previous", 28, 60)])
    table = compiler(codes: codes).variant(el("div", { "w" => 300, "h" => 80 }, children: [input, button]))
    held = table["children"]

    assert_equal({ "Placeholder" => "inv" }, held.first["texts"])
    assert_equal [{ "Leading" => "icon/plus" }, { "Leading icon" => true }], held.last.values_at("swaps", "toggles")
  end

  # A pager's Next link: its chevron trails the text, so it is the Trailing icon, not the Leading one.
  def test_a_nested_components_trailing_icon_goes_to_its_trailing_slot
    swaps = { "Leading" => { "name" => "leading", "toggle" => "Leading icon" },
              "Trailing" => { "name" => "trailing", "toggle" => "Trailing icon" } }
    drawing = facts.dig("cells", "icons|icon=plus", "svg")
    chevron = el("svg", { "x" => 60, "y" => 10, "w" => 16, "h" => 16 }, attrs: { "data-icon" => "plus" }, svg: drawing)
    button = el("button", { "w" => 90, "h" => 36 }, attrs: { "data-component" => "button", "data-size" => "default" },
                                                    children: [word("Next", 10, 44), chevron])
    pager = compiler(codes: { "poetry/ui/button" => { "swaps" => swaps } })
    held = pager.variant(el("div", { "w" => 120, "h" => 40 }, children: [button]))["children"].first

    assert_equal [{ "Trailing" => "icon/plus" }, { "Trailing icon" => true }], held.values_at("swaps", "toggles")
    # Drawn into the plan's icons, though only the nested Button draws it: the swap needs it in the file.
    assert_includes pager.icons.keys, "plus"
  end

  # A component inside another shows its own content (a table's pager, its own pages): compiled as
  # its component's own variant and laid over that main, the instance hides what it does not draw.
  def test_a_nested_component_with_fewer_items_than_its_main_hides_the_rest
    button = lambda do |label, x|
      el("button", { "x" => x, "w" => 36, "h" => 36 },
         attrs: { "data-component" => "button" }, children: [word(label, x + 14, 8)])
    end
    card = lambda do |*labels|
      buttons = labels.each_with_index.map { |label, index| button.call(label, index * 40) }
      el("div", { "w" => 200, "h" => 40 },
         attrs: { "data-component" => "card" }, style: { "display" => "flex" }, children: buttons)
    end
    built = compiler
    main = built.variant(card.call("1", "2", "3"), self_path: "poetry/ui/card")
    built.main("poetry/ui/card", [], [{ "props" => {}, "tree" => main }])
    held = built.variant(el("div", { "w" => 300, "h" => 40 }, children: [card.call("1", "2")]))["children"].first

    assert_equal [{ "path" => [2], "name" => "button", "visible" => false }], held["at"]
  end

  # The content block's elements in the root are gathered into its Content slot, laid out as the root
  # laid them out; the root's own markup stays outside it.
  def test_content_in_the_root_is_gathered_into_its_content_slot
    row_attrs = { "data-slot" => "row", "data-figma-content" => "" }
    own = el("div", { "w" => 200, "h" => 20 }, attrs: { "data-slot" => "legend" })
    rows = [0, 1].map do |index|
      el("div", { "y" => 20 + (index * 20), "w" => 200, "h" => 20 }, attrs: row_attrs)
    end
    root = el("div", { "w" => 200, "h" => 60 }, attrs: { "data-slot" => "list" }, children: [own, *rows])
    tree = compiler.variant(root, roles: { "content:root" => { content: "Content" } })
    slot = tree["children"].last
    names = tree["children"].map { |child| child["name"] }

    assert_equal %w[legend Content], names
    assert_equal ["Content", %w[row row]], [slot["slot"], slot["children"].map { |child| child["name"] }]
  end

  # A right-aligned header cell puts its one link against its right edge; a block that reaches its
  # right edge without text-align asking (a long code line) stays left.
  def test_a_right_aligned_cells_link_sits_right_and_a_long_line_does_not
    cell = lambda do |align, display|
      link = el("a", { "x" => 19, "w" => 66, "h" => 20 }, style: { "display" => display })
      padded = { "textAlign" => align, "paddingLeft" => "8px", "paddingRight" => "8px" }
      el("th", { "w" => 93, "h" => 40 }, style: padded, children: [link])
    end

    assert_equal "MAX", compile(cell.call("right", "inline-flex")).dig("layout", "counter")
    assert_equal "MIN", compile(cell.call("left", "block")).dig("layout", "counter")
  end

  # A child that bleeds past its padding (-ml-3): the padding gives way; what it cannot give (8 px under
  # a 12 px bleed) puts the one child of a fixed cell where Chrome drew it.
  def test_a_bleeding_child_takes_the_padding_and_the_rest_by_place
    padded = { "paddingLeft" => "8px", "paddingRight" => "8px" }
    button = el("button", { "x" => -4, "w" => 80, "h" => 32 }, style: { "display" => "inline-flex" })
    head = el("div", { "w" => 200, "h" => 40 }, children: [el("th", { "w" => 200, "h" => 40 },
                                                              style: padded.merge("display" => "table-cell"),
                                                              children: [button])])
    cell = compile(head)["children"].first
    rows = [4, 30].map { |y| el("div", { "x" => 4, "y" => y, "w" => 192, "h" => 20 }) }
    lines = compile(el("div", { "w" => 200, "h" => 60 }, style: { "paddingLeft" => "16px", "paddingRight" => "16px" },
                                                         children: rows))

    assert_equal [0.0, true, -4.0], [cell.dig("layout", "padding", "l"), cell["children"].first["absolute"],
                                     cell["children"].first["x"]]
    assert_equal [4.0, 4.0, nil], [lines.dig("layout", "padding", "l"), lines.dig("layout", "padding", "r"),
                                   lines["children"].first["absolute"]]
  end

  # A background clipped to the padding box under a transparent border (mira's filled buttons): Chrome
  # stops it at the border, so it is a layer inset by the border with the border's inner corners.
  def test_a_background_clipped_to_the_padding_box_is_an_inset_layer
    look = { "backgroundClip" => "padding-box", "borderTopWidth" => "1px", "borderRightWidth" => "1px",
             "borderBottomWidth" => "1px", "borderLeftWidth" => "1px", "borderTopStyle" => "solid",
             "borderRightStyle" => "solid", "borderBottomStyle" => "solid", "borderLeftStyle" => "solid",
             "borderTopLeftRadius" => "6px", "borderTopRightRadius" => "6px", "borderBottomRightRadius" => "6px",
             "borderBottomLeftRadius" => "6px" }
    button = el("button", { "w" => 20, "h" => 20 }, style: look)
    button["colors"] = button["colors"].merge("backgroundColor" => "rgb(20, 20, 20)")
    frame = compile(button)
    back = frame["children"].first

    assert_empty frame["fills"]
    assert_equal ["background", true, 1.0, 1.0, 18.0, 18.0, 5.0],
                 [back["name"], back["absolute"], back["x"], back["y"], back["w"], back["h"], back.dig("radius", "tl")]
    assert_equal({ "h" => "STRETCH", "v" => "STRETCH" }, back["constraints"])
  end

  # A ghost button's focus ring under a transparent border: its only fill is the 1% a spread ring needs,
  # no background to inset.
  def test_a_focus_rings_placeholder_fill_is_not_inset
    look = { "backgroundClip" => "padding-box", "boxShadow" => "oklab(0.708 0 0 / 0.5) 0px 0px 0px 3px" }
    %w[Top Right Bottom Left].each do |side|
      look["border#{side}Width"] = "1px"
      look["border#{side}Style"] = "solid"
    end
    frame = compile(el("button", { "w" => 20, "h" => 20 }, style: look))

    assert_in_delta 0.01, frame.dig("fills", 0, "opacity"), 0.001
    refute(frame["children"].any? { |child| child["name"] == "background" })
  end

  # A table's caption is written first and drawn below its rows, centered, with its margins
  # inside the table: it stacks last, between a spacer above and one below.
  def test_a_caption_written_first_stacks_below_the_rows_centered_with_its_margins
    run = { "kind" => "text", "text" => "A list of recent invoices.", "lines" => 1,
            "rect" => { "x" => 284, "y" => 130.5, "w" => 158, "h" => 17 } }
    look = { "display" => "table-caption", "textAlign" => "-webkit-center", "marginTop" => "16px",
             "marginBottom" => "16px" }
    caption = el("caption", { "y" => 129.5, "w" => 726, "h" => 20 }, style: look, children: [run])
    head = el("thead", { "w" => 726, "h" => 40 }, style: { "display" => "table-header-group" })
    body = el("tbody", { "y" => 40, "w" => 726, "h" => 73.5 }, style: { "display" => "table-row-group" })
    table = el("table", { "w" => 726, "h" => 165.5 }, style: { "display" => "table" }, children: [caption, head, body])
    kids = compile(table)["children"]
    stack = kids.map { |kid| kid["name"] == "spacer" ? kid["h"] : kid["type"] }

    assert_equal ["FRAME", "FRAME", 16.0, "TEXT", 16.0], stack
    assert_equal %w[CENTER FILL], [kids[3]["align"], kids[3].dig("sizing", "h")]
  end

  # A focused input's ring is a spread shadow, which Figma draws only on a frame that clips and has a fill.
  def test_a_focus_ring_frame_clips_and_has_a_fill
    ring = { "boxShadow" => "oklab(0.708 0 0 / 0.5) 0px 0px 0px 3px" }
    input = compile(el("div", { "w" => 180, "h" => 32 }, style: ring))

    assert_equal [3.0, true], [input.dig("effects", 0, "spread"), input["clips"]]
    assert_in_delta 0.01, input.dig("fills", 0, "opacity"), 0.001
  end

  # An unchecked box keeps its check in place, invisible (visibility: hidden).
  def test_an_element_kept_in_place_but_not_drawn_is_a_hidden_layer
    glyph = el("i", { "x" => 1, "y" => 1, "w" => 14, "h" => 14 })
    check = el("span", { "x" => 1, "y" => 1, "w" => 14, "h" => 14 }, invisible: true, children: [glyph])
    box = el("button", { "w" => 16, "h" => 16 }, children: [check])

    assert_equal([false], compile(box)["children"].map { |child| child["visible"] })
  end

  # Command's search field in most themes: 4 px in from the top and both sides of its box's
  # padding. The top margin is a spacer, as in a block; the side margins, which Figma cannot
  # give a layer, are the padding of a frame that holds the field, which still fills it.
  def test_a_columns_child_keeps_its_top_and_side_margins
    column = { "display" => "flex", "flexDirection" => "column", "alignItems" => "normal", "paddingTop" => "4px",
               "paddingRight" => "4px", "paddingBottom" => "4px", "paddingLeft" => "4px" }
    inset = { "marginTop" => "4px", "marginRight" => "4px", "marginLeft" => "4px" }
    field = el("div", { "x" => 8, "y" => 8, "w" => 184, "h" => 32 }, style: inset, colors: filled)
    list = el("div", { "x" => 4, "y" => 40, "w" => 192, "h" => 36 }, colors: filled)
    kids = compile(el("div", { "w" => 200, "h" => 80 }, style: column, children: [field, list]))["children"]
    held = kids[1]

    assert_equal(%w[spacer margin div], kids.map { |kid| kid["name"] })
    assert_equal [4.0, [4.0, 4.0], "FILL", "FILL"],
                 [kids[0]["h"], held.dig("layout", "padding").values_at("l", "r"), held.dig("sizing", "h"),
                  held["children"][0].dig("sizing", "h")]
  end

  # A Trace's tree line: a block 7 px in from its box's left by its margin, its border the line.
  # Its sibling at the box's edge takes no frame.
  def test_only_a_child_held_in_by_its_margin_sits_in_a_margin_frame
    line = el("div", { "x" => 7, "y" => 0, "w" => 193, "h" => 40 }, style: { "marginLeft" => "7px" }, colors: filled)
    flush = el("div", { "y" => 40, "w" => 200, "h" => 20 }, style: { "marginLeft" => "0px" }, colors: filled)
    kids = compile(el("div", { "w" => 200, "h" => 60 }, children: [line, flush]))["children"]

    assert_equal(%w[margin div], kids.map { |kid| kid["name"] })
    assert_equal [7.0, 0.0], kids[0].dig("layout", "padding").values_at("l", "r").map(&:to_f)
  end

  # Sera's Combobox search: Chrome sizes an input by its font, not its line height, so it is 17 px
  # tall under a 20 px line. Hugging that line drew it 3 px taller than Chrome's; it keeps
  # Chrome's height. An input with room for its line still hugs it.
  def test_an_input_shorter_than_its_texts_line_keeps_chromes_height
    look = { "fontSize" => "14px", "lineHeight" => "20px" }
    empty = { "value" => "", "placeholder" => "Search tools..." }
    search = ->(height) { el("input", { "w" => 174, "h" => height }, style: look, input: empty) }
    sizes = [17, 20].map do |height|
      compile(el("div", { "w" => 174, "h" => height }, children: [search.call(height)]))["children"].first
    end

    assert_equal(%w[FIXED HUG], sizes.map { |field| field.dig("sizing", "v") })
  end

  # Figma cannot set tabular figures: a digit is as wide as Chrome draws it through letter spacing, half after
  # the character before it and half after it, all after it when it starts the text.
  def test_a_tabular_figure_is_made_as_wide_as_chromes_with_spacing
    run = word("1 of 3", 0, 40).merge("figures" => [[0, 1.6], [5, 0.2]])
    step = el("p", { "w" => 40, "h" => 20 }, style: { "fontVariantNumeric" => "tabular-nums" }, children: [run])
    spacing = compile(step)["ranges"].map { it.values_at("start", "letterSpacing") }

    assert_equal [[0, 1.6], [4, 0.1], [5, 0.1]], spacing
  end

  # Meter: a label, its value pushed to the line's end by an auto margin, and the track on a line of its own. Figma
  # cannot hold the margin in a wrapping row, and spreads the row's lines instead; a value just past the gap keeps
  # its row packed.
  def test_a_wrapping_row_chrome_sets_end_to_end_is_spread
    look = { "display" => "flex", "flexDirection" => "row", "flexWrap" => "wrap", "columnGap" => "12px",
             "rowGap" => "12px" }
    meter = lambda do |value_x|
      label = el("span", { "x" => 0, "w" => 89.23, "h" => 20 }, children: [word("Storage used", 0, 89.23)])
      value = el("span", { "x" => value_x, "w" => 29.52, "h" => 20 }, children: [word("62%", value_x, 29.52)])
      track = el("div", { "x" => 0, "y" => 32, "w" => 448, "h" => 6 })
      row = el("div", { "w" => 448, "h" => 38 }, style: look, children: [label, value, track])
      compile(row).dig("layout", "primary")
    end

    assert_equal %w[SPACE_BETWEEN MIN], [meter.call(418.48), meter.call(101.23)]
  end

  # Figma rounds a hugging text's width up to a whole pixel and pushes what follows it: Trace's title, 142.25 px,
  # draws the character before its last 0.31 px closer, so that Figma rounds to 142. Not past half a pixel, not the
  # row's last layer, not a Button's label, not in a row its ends place.
  def test_a_hugging_text_is_drawn_closer_so_that_figma_rounds_its_width_down
    row = lambda do |title_w, slot: "trace-line", justify: "normal"|
      said = word("Ran git status --short", 0, title_w)
      title = el("span", { "x" => 0, "w" => title_w, "h" => 20 }, children: [said])
      time = el("span", { "x" => title_w + 8, "w" => 29.31, "h" => 20 }, children: [word("0.4s", title_w + 8, 29.31)])
      look = { "display" => "flex", "flexDirection" => "row", "columnGap" => "8px", "justifyContent" => justify }
      line = el("span", { "w" => title_w + 37.31, "h" => 20 }, style: look, children: [title, time])
      compile(line.merge("attrs" => { "data-slot" => slot }))["children"].map { it["ranges"] }
    end
    trimmed = [{ "start" => 20, "end" => 21, "letterSpacing" => -0.31 }]

    assert_equal [[trimmed, nil], [nil, nil], [nil, nil], [nil, nil]],
                 [row.call(142.25), row.call(142.6), row.call(142.25, slot: "button"),
                  row.call(142.25, justify: "space-between")]
  end

  # Chrome draws a single-line input's baseline on the CSS pixel, rounding half up: Inter 14 on 20 at 21.5, drawn
  # at 22, a pixel under Figma's (21.09, drawn at 21), so its box is 2 px taller, its text at the bottom. Its box on
  # a half pixel, the two land together. Inter's only: a command in monospace sits where Figma sets it.
  def test_an_inputs_text_sits_a_pixel_lower_than_in_flow
    look = { "fontSize" => "14px", "lineHeight" => "20px", "paddingTop" => "4px", "paddingBottom" => "4px" }
    empty = { "value" => "", "placeholder" => "Describe another feature" }
    field = el("input", { "w" => 200, "h" => 32 }, style: look, input: empty).merge("attrs" => { "type" => "text" })
    radio = field.merge("attrs" => { "type" => "radio" })
    command = field.merge("style" => field["style"].merge(MONO.slice("fontFamily")))
    half = field.merge("rect" => field["rect"].merge("y" => 0.5))
    texts = [field, radio, command, half].map do |input|
      compile(el("div", { "w" => 200, "h" => 32 }, children: [input]))["children"].first["children"].first
    end

    assert_equal([[22.0, "BOTTOM"], [nil, nil], [nil, nil], [nil, nil]],
                 texts.map { it.values_at("minHeight", "alignVertical") })
  end

  # A Sheet's panel: its close button is absolute, and its footer's auto margin (694 px) sends it to
  # the panel's foot. The button had kept that margin from making a spacer, so the footer sat under
  # the body text; the text, a bare run, takes its spacer like an element.
  def test_a_layer_out_of_the_flow_leaves_a_columns_margins_to_spacers
    stack = compile(panel(82, 100, 832, 68))["children"].map { |kid| kid["name"] == "spacer" ? kid["h"] : kid["name"] }

    assert_equal ["div", "text", 678.0, "div", "button"], stack
  end

  # A Dialog's body, its glyphs 2 px inside their 24 px line: measured by its line, its gaps are the
  # column's 16 px, with no spacer; by its glyphs they read as 18.
  def test_a_text_run_down_a_column_is_measured_by_its_line
    dialog = compile(panel(46, 64, 102, 36))

    names = dialog["children"].map { it["name"] }

    assert_equal [16.0, %w[div text div button]], [dialog.dig("layout", "gap", "value"), names]
  end

  # Nova's Sheet: its body, 17 px glyphs on a 20 px line, sits 1 px down in it, not 1.5. Centred, the line
  # read half a pixel high, the gap 15.5 though bound to 16 in Figma, and the footer landed 1.5 px low.
  def test_a_text_runs_line_starts_the_floored_half_leading_above_its_glyphs
    nova = compile(panel(78, 95, 836, 64, glyphs: 17, line: 20))
    stack = nova["children"].map { |kid| kid["name"] == "spacer" ? kid["h"] : kid["name"] }

    assert_equal [16.0, ["div", "text", 690.0, "div", "button"]], [nova.dig("layout", "gap", "value"), stack]
  end

  # A column of a header, a body run (16 px text on a 24 px line unless given), a footer, and an
  # absolute close button.
  def panel(header, text, footer, foot, glyphs: 20, line: 24)
    column = { "display" => "flex", "flexDirection" => "column", "rowGap" => "16px", "lineHeight" => "#{line}px" }
    body = { "kind" => "text", "text" => "Sheet body content.", "lines" => 1,
             "rect" => { "x" => 0, "y" => text, "w" => 154, "h" => glyphs } }
    close = el("button", { "x" => 336, "y" => 16, "w" => 32, "h" => 32 }, style: { "position" => "absolute" })
    kids = [el("div", { "w" => 384, "h" => header }, colors: filled), body,
            el("div", { "y" => footer, "w" => 384, "h" => foot }, colors: filled), close]
    el("div", { "w" => 384, "h" => footer + foot }, style: column, children: kids)
  end
end
