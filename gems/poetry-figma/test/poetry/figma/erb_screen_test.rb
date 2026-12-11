# frozen_string_literal: true

require "test_helper"

# A screen read back from Figma, back to a view: the page's own frames
# become Tailwind markup (grids, surfaces, centered columns, margins where
# Figma had spacers), and its instances helper calls carrying how the page
# restyled them.
class ErbScreenTest < Minitest::Test
  def plan
    accordion = { "id" => "poetry/ui/accordion", "name" => "Accordion",
                  "code" => { "helper" => "poetry_accordion", "block" => "accordion", "axes" => {}, "texts" => {},
                              "swaps" => {}, "required" => {},
                              "slots" => { "Items" => { "to" => "items", "method" => "with_item",
                                                        "item" => "accordion-item",
                                                        "keywords" => { "title" => "accordion-trigger",
                                                                        "content" => "accordion-content" },
                                                        "required" => %w[value title] } } } }
    badge = { "id" => "poetry/ui/badge", "name" => "Badge",
              "code" => { "helper" => "poetry_badge", "block" => "badge", "axes" => {}, "swaps" => {}, "slots" => {},
                          "required" => {}, "texts" => { "Label" => { "to" => "content" } } } }
    card = { "id" => "poetry/ui/card", "name" => "Card",
             "code" => { "helper" => "poetry_card", "block" => "card", "axes" => {}, "texts" => {}, "swaps" => {},
                         "required" => {},
                         "slots" => { "Content" => { "to" => "content", "class" => "content_class" } } } }
    { "components" => [accordion, badge, card], "textStyles" => [] }
  end

  def layout(mode, gap: 0, counter: "MIN", grid: nil)
    { "mode" => mode, "gap" => gap, "primary" => "MIN", "counter" => counter, "wrap" => false,
      "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 }, "paddingVars" => {}, "grid" => grid }.compact
  end

  def frame(name, layout, children, surface: {}, width: 100, height: 20, sizing: %w[FILL HUG])
    { "kind" => "frame", "name" => name, "layout" => layout, "surface" => surface, "width" => width,
      "height" => height, "sizing" => { "h" => sizing[0], "v" => sizing[1] }, "children" => children }
  end

  def text(characters, hidden: false)
    { "kind" => "text", "name" => "text", "characters" => characters, "style" => "text-sm", "fill" => "foreground",
      "hidden" => hidden }
  end

  def item(title, answer, open:)
    frame("accordion-item", layout("VERTICAL"), [
            frame("accordion-trigger", layout("HORIZONTAL"), [text(title)]),
            frame("accordion-content", layout("VERTICAL"), [text(answer)]).merge("hidden" => !open)
          ])
  end

  def screen
    band = frame("section", layout("HORIZONTAL", gap: 16), [text("Enterprise")],
                 surface: { "fill" => { "var" => "muted", "opacity" => 0.5 },
                            "stroke" => { "var" => "border", "opacity" => 1 },
                            "weights" => [1, 1, 1, 1], "radius" => 14, "radiusVar" => "radius-xl" })
    badge = { "kind" => "component", "id" => "poetry/ui/badge", "name" => "badge", "variant" => {},
              "texts" => { "Label" => "New" }, "swaps" => {}, "slots" => {}, "sizing" => { "h" => "HUG", "v" => "HUG" },
              "look" => { "fill" => { "var" => "primary", "opacity" => 1 },
                          "shadows" => [{ "x" => 0, "y" => 10, "blur" => 15, "spread" => -3, "alpha" => 0.1 }] },
              "textColor" => "primary-foreground" }
    accordion = { "kind" => "component", "id" => "poetry/ui/accordion", "name" => "accordion", "variant" => {},
                  "texts" => {}, "swaps" => {}, "sizing" => { "h" => "FILL", "v" => "HUG" },
                  "slots" => { "Items" => { "layout" => layout("VERTICAL"),
                                            "children" => [item("Can I change?", "Yes.", open: true),
                                                           item("Can I cancel?", "Any time.", open: false)] } } }
    spread = frame("div", layout("HORIZONTAL", gap: 185.53).merge("primary" => "SPACE_BETWEEN"),
                   [text("Talk to sales")])
    grid = frame("div", layout("GRID", grid: { "columns" => 3, "rows" => 1, "columnGap" => 24, "rowGap" => 24 }),
                 [badge])
    spacer = frame("spacer", layout("VERTICAL"), [], height: 24, sizing: %w[FIXED FIXED])
    column = frame("div", layout("VERTICAL", gap: 24),
                   [text("Plans"), spacer, grid, band, spread, text("gone", hidden: true), accordion],
                   width: 1024, sizing: %w[FIXED HUG])
    frame("Pricing", layout("VERTICAL", counter: "CENTER"), [column], width: 1440, sizing: %w[FIXED HUG])
  end

  def view
    @view ||= Poetry::Figma::Erb.new(plan).render(screen)
  end

  def test_a_capped_column_is_centered_and_held_to_its_width
    assert_includes view, %(<div class="flex flex-col gap-6 mx-auto w-full max-w-5xl">)
  end

  def test_a_grid_and_a_surface_become_tailwind_classes
    assert_includes view, %(<div class="grid grid-cols-3 gap-6 mt-12">)
    assert_includes view, %(<div class="flex gap-4 bg-muted/50 border rounded-xl">)
  end

  def test_a_spread_row_drops_the_spacing_figma_ignores
    assert_includes view, %(<div class="flex justify-between">)
  end

  # A style's name is its classes: one with leading and tracking gives back both.
  def test_a_text_styles_leading_and_tracking_come_back_as_classes
    spaced = text("Esc").merge("style" => "text-xs/medium/leading-none/tracking-widest")
    page = Poetry::Figma::Erb.new(plan).render(frame("section", layout("VERTICAL"), [spaced]))

    assert_includes page, %(<p class="text-xs font-medium leading-none tracking-widest text-foreground">Esc</p>)
  end

  def test_an_uppercase_style_comes_back_as_uppercase
    badge = text("New").merge("style" => "text-xs/medium/tracking-wider/uppercase")
    page = Poetry::Figma::Erb.new(plan).render(frame("section", layout("VERTICAL"), [badge]))

    assert_includes page, %(<p class="text-xs font-medium tracking-wider uppercase text-foreground">New</p>)
  end

  def test_a_monospace_style_comes_back_as_font_mono
    code = text("bin/dev").merge("style" => "text-sm/regular/leading-relaxed/font-mono")
    page = Poetry::Figma::Erb.new(plan).render(frame("section", layout("VERTICAL"), [code]))

    assert_includes page, %(<p class="text-sm leading-relaxed font-mono text-foreground">bin/dev</p>)
  end

  def test_an_italic_style_comes_back_as_italic
    aside = text("very").merge("style" => "text-sm/regular/italic")
    page = Poetry::Figma::Erb.new(plan).render(frame("section", layout("VERTICAL"), [aside]))

    assert_includes page, %(<p class="text-sm italic text-foreground">very</p>)
  end

  # A list item's bullet is the list's CSS: the browser draws it again.
  def test_a_list_marker_is_left_to_the_lists_css
    bullet = text("•").merge("name" => "::marker")
    page = Poetry::Figma::Erb.new(plan).render(frame("section", layout("VERTICAL"), [bullet, text("It fits")]))

    refute_includes page, "•"
  end

  def test_an_underline_drawn_as_a_layer_is_left_to_the_texts_css
    line = frame("::underline", layout("VERTICAL"), [])
    erb = Poetry::Figma::Erb.new(plan)

    assert_equal erb.render(frame("Links", layout("VERTICAL"), [text("Docs")])),
                 erb.render(frame("Links", layout("VERTICAL"), [text("Docs"), line]))
  end

  def test_a_hidden_layer_is_left_out
    refute_includes view, "gone"
  end

  def test_an_instance_the_page_restyled_carries_its_classes
    assert_includes view, %(<%= poetry_badge(class: "bg-primary shadow-lg text-primary-foreground") { "New" } %>)
  end

  def test_a_slot_the_design_grows_is_grown_through_its_parts_class_option
    card = { "kind" => "component", "id" => "poetry/ui/card", "name" => "card", "variant" => {}, "texts" => {},
             "swaps" => {}, "sizing" => { "h" => "FILL", "v" => "FIXED" },
             "slots" => { "Content" => { "layout" => layout("VERTICAL"), "grow" => true,
                                         "children" => [text("$19")] } } }
    view = Poetry::Figma::Erb.new(plan).render(frame("Pricing", layout("VERTICAL"), [card]))

    assert_includes view, %(<%= poetry_card(content_class: "grow") do |card| %>)
  end

  def test_the_items_a_design_shows_open_are_server_rendered_open_with_every_items_content
    assert_includes view, %(poetry_accordion(open: %w[can-i-change]))
    assert_includes view, %(accordion.with_item(value: "can-i-cancel", title: "Can I cancel?") { "Any time." })
  end
end
