# frozen_string_literal: true

require "test_helper"

# A screen's own frames and texts read back from Figma, as Tailwind markup
# (Erb#frame, #text and their classes): layout, padding, grids, surfaces,
# spacers, placement in the parent, text styles and icons.
class ErbMarkupTest < Minitest::Test
  def layout(mode = "VERTICAL", gap: 0, **extra)
    { "mode" => mode, "gap" => gap, "primary" => "MIN", "counter" => "MIN",
      "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 }, "paddingVars" => {} }.merge(extra.transform_keys(&:to_s))
  end

  def frame(name, children = [], layout: self.layout, **extra)
    { "kind" => "frame", "name" => name, "layout" => layout, "width" => 100, "height" => 20,
      "sizing" => { "h" => "HUG", "v" => "HUG" }, "children" => children }.merge(extra.transform_keys(&:to_s))
  end

  def text(characters, **extra)
    { "kind" => "text", "name" => "text", "characters" => characters, "style" => "text-sm", "fill" => "foreground" }
      .merge(extra.transform_keys(&:to_s))
  end

  def badge(**extra)
    { "kind" => "component", "id" => "poetry/ui/badge", "name" => "badge", "variant" => {}, "texts" => {},
      "swaps" => {}, "slots" => {}, "sizing" => { "h" => "HUG", "v" => "HUG" }, "width" => 40 }
      .merge(extra.transform_keys(&:to_s))
  end

  def emitter(text_styles: [])
    badge = { "id" => "poetry/ui/badge", "code" => { "helper" => "poetry_badge" } }
    Poetry::Figma::Erb.new({ "textStyles" => text_styles, "components" => [badge] })
  end

  def lines(snap, erb = emitter)
    erb.render(snap).lines.map(&:chomp)
  end

  # The opening tag of a frame rendered alone.
  def tag(**frame_extra)
    lines(frame("Box", **frame_extra)).first
  end

  def test_a_hidden_root_draws_nothing
    assert_equal "\n", emitter.render(text("Gone", hidden: true))
  end

  # Only a text named ::marker is the list's bullet: a frame of that name is the design's own.
  def test_only_a_marker_text_is_left_to_the_lists_css
    assert_includes lines(frame("List", [frame("::marker", [text("1.")])])),
                    %(    <p class="text-sm text-foreground">1.</p>)
  end

  def test_an_icon_is_its_poetry_icon_call_with_its_size_and_color
    plain = { "kind" => "icon", "name" => "plus" }
    sized = { "kind" => "icon", "name" => "chevron-right", "size" => 16,
              "color" => { "var" => "primary", "opacity" => 1 } }
    row = frame("Row", [plain, frame("spacer", width: 8, height: 0), sized], layout: layout("HORIZONTAL"))

    assert_equal ["  <%= poetry_icon(name: :plus) %>",
                  %(  <%= poetry_icon(name: :"chevron-right", class: "ml-2 size-4 text-primary") %>)], lines(row)[1..2]
  end

  def test_padding_comes_back_as_the_fewest_classes
    pads = lambda do |t, r, b, l, vars = {}|
      tag(layout: layout.merge("padding" => { "t" => t, "r" => r, "b" => b, "l" => l }, "paddingVars" => vars))
    end

    assert_equal %(<div class="flex flex-col p-4">), pads.call(16, 16, 16, 16)
    assert_equal %(<div class="flex flex-col py-2 px-4">), pads.call(8, 16, 8, 16)
    assert_equal %(<div class="flex flex-col px-4">), pads.call(0, 16, 0, 16)
    assert_equal %(<div class="flex flex-col pt-2 pb-4">), pads.call(8, 0, 16, 0)
    assert_equal %(<div class="flex flex-col pr-4">), pads.call(0, 16, 0, 0)
  end

  # Padding bound to a spacing variable is that step, whatever its pixels (a theme on another base).
  def test_padding_bound_to_a_spacing_variable_is_its_step
    vars = %w[t r b l].to_h { |side| [side, "spacing/4"] }

    assert_equal %(<div class="flex flex-col p-4">),
                 tag(layout: layout.merge("padding" => { "t" => 20, "r" => 20, "b" => 20, "l" => 20 },
                                          "paddingVars" => vars))
    assert_equal %(<div class="flex flex-col">), tag(layout: layout.except("padding", "paddingVars"))
  end

  def test_a_text_style_outside_tailwinds_sizes_gives_only_its_weight
    assert_includes lines(frame("Box", [text("Hi", style: "body/medium")])),
                    %(  <p class="font-medium text-foreground">Hi</p>)
  end

  # A fill bound to a variable is its class; a raw color only where there is none; an opacity under one as a step.
  def test_a_texts_color_is_its_variable_else_its_hex
    color = ->(**extra) { lines(frame("Box", [text("Hi", **extra)]))[1] }

    assert_equal %(  <p class="text-sm text-[#ff0000]">Hi</p>), color.call(fill: nil, hex: "#ff0000")
    assert_equal %(  <p class="text-sm text-primary">Hi</p>), color.call(fill: "primary", hex: "#ff0000")
    assert_equal %(  <p class="text-sm text-primary/50">Hi</p>), color.call(fill: "primary", opacity: 0.5)
    assert_equal %(  <p class="text-sm text-primary">Hi</p>), color.call(fill: "primary", opacity: 1)
    assert_equal %(  <p class="text-sm text-primary">Hi</p>), color.call(fill: "primary", opacity: 0.995)
  end

  def test_a_text_without_a_style_is_reported
    erb = emitter

    assert_equal %(  <p class="text-foreground">Hi</p>), lines(frame("Box", [text("Hi", style: nil)]), erb)[1]
    assert_equal [%(text "Hi" has no text style)], erb.warnings
  end

  def test_a_text_is_escaped
    assert_equal %(  <p class="text-sm text-foreground">a &lt; b &amp; c &gt; d</p>),
                 lines(frame("Box", [text("a < b & c > d")]))[1]
  end

  def test_a_text_styles_line_height_comes_back_only_where_it_is_not_tailwinds
    styles = [["text-sm/medium", 14.0, 20.0], ["text-sm/semibold", 14.0, 22.0], ["text-sm/bold", 14.0, 20.5],
              ["text-xs/medium", 14.0, 14.0], ["text-xs/bold", 14.0, 14.5], ["text-5xl/bold", 48.0, 48.0]]
    erb = emitter(text_styles: styles.map do |name, size, line|
      { "name" => name, "size" => size, "lineHeight" => line }
    end)
    classes = styles.map do |name, _, _|
      lines(frame("Box", [text("Hi", style: name, fill: nil)]), erb)[1][/class="([^"]*)"/, 1]
    end

    assert_equal ["text-sm font-medium", "text-sm font-semibold leading-[22.0px]", "text-sm font-bold leading-[20.5px]",
                  "text-xs font-medium leading-none", "text-xs font-bold leading-[14.5px]", "text-5xl font-bold"],
                 classes
  end

  def test_a_row_wraps_where_the_design_wraps_it
    assert_equal %(<div class="flex flex-wrap">), tag(layout: layout("HORIZONTAL", wrap: true))
  end

  def test_a_frame_without_auto_layout_is_reported
    erb = emitter

    assert_equal %(<div class="">), lines(frame("Box", layout: layout("NONE")), erb).first
    assert_equal ["a frame without auto layout keeps its children's order only"], erb.warnings
  end

  # Spread apart, Figma ignores the gap it holds; a gap bound to a spacing variable was the page's own.
  def test_a_spread_row_keeps_a_gap_bound_to_the_scale
    spread = layout("HORIZONTAL", gap: 16, primary: "SPACE_BETWEEN", gapVar: "spacing/4")

    assert_equal %(<div class="flex gap-4 justify-between">), tag(layout: spread)
    assert_equal %(<div class="flex flex-col">), tag(layout: layout(gap: 0))
  end

  def test_a_grid_takes_its_own_gaps_only
    grid = lambda do |columns: 3, column: 24, row: 24, gap: 0|
      tag(layout: layout("GRID", gap: gap,
                                 grid: { "columns" => columns, "columnGap" => column, "rowGap" => row }.compact))
    end

    assert_equal %(<div class="grid grid-cols-3 gap-6">), grid.call(gap: 8)
    assert_equal %(<div class="grid grid-cols-1 gap-6">), grid.call(columns: nil)
    assert_equal %(<div class="grid grid-cols-3 gap-x-6 gap-y-[24.5px]">), grid.call(row: 24.5)
    assert_equal %(<div class="grid grid-cols-3 gap-x-4 gap-y-6">), grid.call(column: 16)
    assert_equal %(<div class="grid grid-cols-3">), grid.call(column: 0, row: 0)
    assert_equal %(<div class="grid grid-cols-3 gap-x-4">), grid.call(column: 16, row: 0)
    assert_equal %(<div class="grid grid-cols-3 gap-y-6">), grid.call(column: 0)
    assert_equal %(<div class="grid grid-cols-1">), tag(layout: layout("GRID"))
  end

  def test_a_surface_comes_back_as_fill_border_corners_and_shadow
    surface = ->(**extra) { tag(surface: extra.transform_keys(&:to_s)) }

    assert_equal %(<div class="flex flex-col bg-[#ff0000]">), surface.call(fill: { "hex" => "#ff0000" })
    assert_equal %(<div class="flex flex-col bg-muted">), surface.call(fill: { "var" => "muted" })
    assert_equal %(<div class="flex flex-col bg-muted/99">), surface.call(fill: { "var" => "muted", "opacity" => 0.99 })
    assert_equal %(<div class="flex flex-col bg-muted">), surface.call(fill: { "var" => "muted", "opacity" => 0.995 })
    assert_equal %(<div class="flex flex-col border">), surface.call(stroke: { "var" => "border" })
    assert_equal %(<div class="flex flex-col border-b border-primary">),
                 surface.call(stroke: { "var" => "primary" }, weights: [0, 0, 1, 0])
    assert_equal %(<div class="flex flex-col border-t border-b">), surface.call(stroke: { "var" => "border" },
                                                                                weights: [1, 0, 1, 0])
    assert_equal %(<div class="flex flex-col rounded-[8.0px]">), surface.call(radius: 8)
    assert_equal %(<div class="flex flex-col rounded-full">), surface.call(radius: 9999)
    assert_equal %(<div class="flex flex-col rounded-full">), surface.call(radius: 999)
    assert_equal %(<div class="flex flex-col rounded-[998.0px]">), surface.call(radius: 998)
    # A border whose color token is named like a side (b) gives the same class twice: it is written once.
    assert_equal %(<div class="flex flex-col border-b">), surface.call(stroke: { "var" => "b" }, weights: [0, 0, 1, 0])
    assert_equal %(<div class="flex flex-col rounded-lg">), surface.call(radius: 8, radiusVar: "radius-lg")
  end

  def test_a_shadow_is_tailwinds_step_for_its_first_shadow
    shadow = ->(*shadows) { tag(surface: { "shadows" => shadows }) }

    assert_equal %(<div class="flex flex-col shadow-none">), shadow.call
    assert_equal %(<div class="flex flex-col shadow-sm">),
                 shadow.call({ "y" => 1, "blur" => 3 }, { "y" => 1, "blur" => 2 })
    assert_equal %(<div class="flex flex-col shadow-sm">), shadow.call({ "y" => 7, "blur" => 9 })
  end

  # A spacing variable's step stands; pixels off Poetry's scale are kept, reported, however close to a step.
  def test_spacing_is_the_variables_step_or_the_pixels
    erb = emitter

    assert_equal %(<div class="flex gap-4">), tag(layout: layout("HORIZONTAL", gap: 20, gapVar: "spacing/4"))
    assert_equal %(<div class="flex gap-1.5">), tag(layout: layout("HORIZONTAL", gap: 6, gapVar: "spacing/1_5"))
    assert_equal %(<div class="flex gap-[0.04px]">),
                 lines(frame("Box", layout: layout("HORIZONTAL", gap: 0.04)), erb).first
    assert_equal ["gap 0.04px is not on Poetry's spacing scale"], erb.warnings
  end

  def test_a_spacer_is_a_margin_on_what_follows_it
    row = frame("Row", [text("A"), frame("spacer", width: 24, height: 0), text("B")],
                layout: layout("HORIZONTAL", gap: 8))
    column = frame("Col", [text("A"), frame("spacer", width: 0, height: 0), text("B")])

    assert_equal %(  <p class="text-sm text-foreground ml-8">B</p>), lines(row)[2]
    assert_equal %(  <p class="text-sm text-foreground mt-0">B</p>), lines(column)[2]
  end

  def test_only_an_empty_frame_named_spacer_is_a_spacer
    named = frame("Col", [frame("spacer", [text("Kept")]), text("B")])
    unnamed = frame("Col", [frame("divider", height: 1), text("B")])
    texted = frame("Col", [text("spacer", name: "spacer"), text("B")])

    assert_includes lines(named), %(    <p class="text-sm text-foreground">Kept</p>)
    assert_equal [%(  <div class="flex flex-col">), "  </div>"], lines(unnamed)[1..2]
    assert_equal %(  <p class="text-sm text-foreground">spacer</p>), lines(texted)[1]
  end

  def test_a_hidden_spacer_adds_no_margin
    column = frame("Col", [text("A"), frame("spacer", height: 24, hidden: true), text("B")])

    assert_equal %(  <p class="text-sm text-foreground">B</p>), lines(column)[2]
  end

  def filled
    frame("Bar", sizing: { "h" => "FILL", "v" => "HUG" }, surface: { "fill" => { "var" => "muted" } })
  end

  # A column holding what would show a stretch (an instance, a frame with a surface) holds it at its start, and
  # stretches only what fills.
  def test_a_column_holding_a_hugging_instance_holds_it_at_its_start
    column = lines(frame("Col", [badge, filled]))
    framed = lines(frame("Col", [frame("Tag", surface: { "fill" => { "var" => "muted" } }), text("B")]))

    assert_equal [%(<div class="flex flex-col items-start">), "  <%= poetry_badge %>",
                  %(  <div class="flex flex-col bg-muted self-stretch">)], column[0..2]
    assert_equal %(<div class="flex flex-col items-start">), framed.first
  end

  def test_a_column_holds_nothing_at_its_start_unless_it_would_show
    centered = frame("Col", [badge], layout: layout.merge("counter" => "CENTER"))
    hidden = frame("Col", [badge(hidden: true), text("B")])
    bare = frame("Col", [frame("Tag"), text("B")])

    assert_equal %(<div class="flex flex-col items-center">), lines(centered).first
    assert_equal %(<div class="flex flex-col">), lines(hidden).first
    assert_equal %(<div class="flex flex-col">), lines(bare).first
  end

  def test_a_frame_filling_its_row_grows_in_it
    row = frame("Row", [frame("Grow", sizing: { "h" => "FILL", "v" => "HUG" }), frame("Keep")],
                layout: layout("HORIZONTAL"))

    assert_equal [%(  <div class="flex flex-col flex-1">), "  </div>", %(  <div class="flex flex-col">)],
                 lines(row)[1..3]
  end

  def test_a_fixed_instance_in_a_column_keeps_no_max_width
    assert_equal "  <%= poetry_badge %>", lines(frame("Col", [badge(sizing: { "h" => "FIXED", "v" => "HUG" })]))[1]
  end

  # A fixed frame in a column is a max-width: Tailwind's step where there is one, centered where its column centers.
  def test_a_fixed_frame_in_a_column_is_held_to_its_width
    fixed = ->(width) { frame("Box", width: width, sizing: { "h" => "FIXED", "v" => "HUG" }) }

    assert_equal %(  <div class="flex flex-col w-full max-w-[500px]">), lines(frame("Col", [fixed.call(500)]))[1]
    assert_equal %(  <div class="flex flex-col w-full max-w-md">), lines(frame("Col", [fixed.call(448)]))[1]
  end

  def test_only_the_root_keeps_its_fixed_width_and_only_without_a_surface
    fixed = { "h" => "FIXED", "v" => "HUG" }

    assert_equal %(<div class="flex flex-col w-[100px]">), tag(sizing: fixed)
    assert_equal %(<div class="flex flex-col bg-muted">),
                 tag(sizing: fixed, surface: { "fill" => { "var" => "muted" } })
    assert_equal %(  <div class="flex flex-col w-full max-w-[100px]">),
                 lines(frame("Col", [frame("Box", sizing: fixed)]))[1]
  end
end
