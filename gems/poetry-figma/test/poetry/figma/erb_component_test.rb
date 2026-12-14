# frozen_string_literal: true

require "test_helper"

# A Poetry instance read back from Figma, as its helper call (Erb#component):
# texts, swaps, slots, items, held components, required options and the
# page's own restyling, each by lookup in the plan's code hints.
class ErbComponentTest < Minitest::Test
  STYLE = { "to" => "style", "default" => "default" }.freeze

  def layout(mode = "VERTICAL", gap: 0)
    { "mode" => mode, "gap" => gap, "primary" => "MIN", "counter" => "MIN",
      "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 }, "paddingVars" => {} }
  end

  def text(characters, **extra)
    { "kind" => "text", "name" => "text", "characters" => characters, "style" => "text-sm", "fill" => "foreground" }
      .merge(extra.transform_keys(&:to_s))
  end

  def frame(name, children, **extra)
    { "kind" => "frame", "name" => name, "layout" => layout, "width" => 100, "height" => 20,
      "sizing" => { "h" => "HUG", "v" => "HUG" }, "children" => children }.merge(extra.transform_keys(&:to_s))
  end

  def instance(id, **extra)
    { "kind" => "component", "id" => "poetry/ui/#{id}", "name" => id, "variant" => {}, "texts" => {}, "swaps" => {},
      "slots" => {}, "sizing" => { "h" => "HUG", "v" => "HUG" } }.merge(extra.transform_keys(&:to_s))
  end

  def component(id, code)
    { "id" => "poetry/ui/#{id}", "code" => { "helper" => "poetry_#{id}", "block" => id }.merge(code) }
  end

  # The ERB of one instance, alone in a page, and what was reported.
  def render(snap, *components)
    erb = Poetry::Figma::Erb.new({ "textStyles" => [], "components" => components })
    page = erb.render(frame("Page", [snap]))
    [page.lines.map(&:chomp)[1..-2].map { |line| line.delete_prefix("  ") }, erb.warnings]
  end

  def button
    component("button", "axes" => { "size" => STYLE, "variant" => STYLE },
                        "texts" => { "Label" => { "to" => "content" } },
                        "swaps" => { "Leading" => { "name" => "leading", "argument" => "name", "form" => "block" } })
  end

  def test_an_instance_of_a_component_without_code_hints_is_reported
    lines, warnings = render(instance("chart", "name" => "Chart"), { "id" => "poetry/ui/chart" })

    assert_equal [%(<%# Figma: Poetry poetry/ui/chart without code hints "Chart" not translated %>)], lines
    assert_equal [%(Poetry poetry/ui/chart without code hints "Chart" is not a Poetry instance or a frame; left out)],
                 warnings
    assert_equal [%(<%# Figma: Poetry poetry/ui/gauge without code hints "Gauge" not translated %>)],
                 render(instance("gauge", "name" => "Gauge")).first
  end

  def test_a_text_the_design_leaves_unset_is_left_out
    assert_equal ["<%= poetry_button %>"], render(instance("button"), button).first
  end

  def test_a_swapped_icon_is_written_as_its_slots_form
    assert_equal ["<%= poetry_button do |button| %>", "  <% button.with_leading { poetry_icon(name: :plus) } %>",
                  "  New", "<% end %>"],
                 render(instance("button", "texts" => { "Label" => "New" }, "swaps" => { "Leading" => "plus" }),
                        button).first
  end

  def test_a_variant_read_without_values_gives_no_arguments
    axes = component("badge", "axes" => { "variant" => STYLE, "tone" => nil })

    assert_equal ["<%= poetry_badge %>"], render(instance("badge").except("variant"), axes).first
    assert_equal ["<%= poetry_badge %>"], render(instance("badge", "variant" => { "tone" => "muted" }), axes).first
  end

  def sheet(texts: {})
    component("sheet", "texts" => texts,
                       "held" => { "trigger" => { "component" => "poetry/ui/button", "layer" => "button" } })
  end

  def test_a_held_slot_the_design_does_not_fill_writes_nothing
    assert_equal ["<%= poetry_sheet %>"], render(instance("sheet"), sheet, button).first
  end

  # A trigger the texts already wrote as the component's call is not written again from its layer.
  def test_a_held_slot_the_texts_wrote_is_written_once
    held = instance("button", "texts" => { "Label" => "Open" })
    snap = instance("sheet", "texts" => { "Trigger" => "Open" },
                             "nested" => { "sheet-trigger" => held, "button" => held })
    lines, = render(snap, sheet(texts: { "Trigger" => { "to" => "slot", "name" => "trigger" } }), button)

    assert_equal ["<%= poetry_sheet do |sheet| %>", %(  <% sheet.with_trigger { "Open" } %>), "<% end %>"], lines
  end

  def card(**slots)
    component("card", "slots" => { "Content" => { "to" => "content" } }.merge(slots))
  end

  def test_a_slot_the_design_leaves_out_or_empty_writes_nothing
    empty = { "Content" => { "layout" => layout, "children" => [] } }

    assert_equal ["<%= poetry_card %>"], render(instance("card"), card).first
    assert_equal ["<%= poetry_card %>"], render(instance("card", "slots" => empty), card).first
  end

  def test_a_slot_grows_only_where_the_design_grows_it_and_an_option_classes_it
    grown = { "Content" => { "layout" => layout, "grow" => true, "children" => [text("$19")] } }
    still = { "Content" => { "layout" => layout, "children" => [text("$19")] } }
    classed = card("Content" => { "to" => "content", "class" => "content_class" })

    assert_equal "<%= poetry_card do |card| %>", render(instance("card", "slots" => grown), card).first.first
    assert_equal "<%= poetry_card do |card| %>", render(instance("card", "slots" => still), classed).first.first
  end

  def test_a_hidden_layer_in_a_slot_is_left_out
    slots = { "Content" => { "layout" => layout, "children" => [text("Shown"), text("Gone", hidden: true)] } }
    lines, = render(instance("card", "slots" => slots), card)

    assert_equal ["<%= poetry_card do |card| %>", %(  <p class="text-sm text-foreground">Shown</p>), "<% end %>"], lines
  end

  # Only a slot that is a part of its own is a block: its call wraps it even with nothing else to write.
  def test_a_slot_block_is_written_in_the_components_block
    slots = { "Footer" => { "layout" => layout, "children" => [text("Total")] } }
    lines, = render(instance("card", "slots" => slots), card("Footer" => { "to" => "slot", "name" => "footer" }))

    assert_equal ["<%= poetry_card do |card| %>", "  <% card.with_footer do %>",
                  %(    <p class="text-sm text-foreground">Total</p>), "  <% end %>", "<% end %>"], lines
  end

  # An alert's title and description both go to its content: two texts are written in its block.
  def test_two_content_texts_are_written_in_the_block
    alert = component("alert", "texts" => { "Title" => { "to" => "content" }, "Description" => { "to" => "content" } })
    lines, = render(instance("alert", "texts" => { "Title" => "Heads up", "Description" => "It changed." }), alert)

    assert_equal ["<%= poetry_alert do |alert| %>", "  Heads up", "  It changed.", "<% end %>"], lines
  end

  def test_a_text_property_without_a_code_hint_is_reported
    _, warnings = render(instance("badge", "texts" => { "Label" => "New" }), component("badge", {}))
    _, hinted = render(instance("badge", "texts" => { "Label" => "New" }),
                       component("badge", "texts" => { "Label" => { "to" => "content" } }))
    _, untexted = render(instance("badge").except("texts"), component("badge", {}))

    assert_equal ["poetry/ui/badge: text property Label has no code hint"], warnings
    assert_empty hinted
    assert_empty untexted
  end

  def input
    component("input", "texts" => { "Placeholder" => { "to" => "option", "name" => "placeholder" } },
                       "required" => { "placeholder" => '"Email"', "name" => nil, "type" => ":email" })
  end

  # A required option the design gives is written once; one from the preview is written and reported; one with
  # neither is reported.
  def test_required_options_come_from_the_design_then_the_preview
    lines, warnings = render(instance("input", "texts" => { "Placeholder" => "Card number" }), input)

    assert_equal [%(<%= poetry_input(placeholder: "Card number", type: :email) %>)], lines
    assert_equal ["poetry_input: name: is required and the design does not give it",
                  "poetry_input: type: :email from the component's preview (the design does not show it)"], warnings
  end

  # Where the page restyled an instance: its fill, its border's color (its widths and corners are the main's) and its
  # shadow, none at all where the page took it off.
  def test_an_instance_carries_only_the_restyling_its_options_can_take
    look = { "stroke" => { "var" => "primary", "opacity" => 1 }, "weights" => [0, 0, 2, 0], "radius" => 8,
             "shadows" => [] }

    assert_equal [%(<%= poetry_badge(class: "border-primary shadow-none") %>)],
                 render(instance("badge", "look" => look), component("badge", {})).first
  end

  def accordion(**hint)
    component("accordion", "slots" => { "Items" => { "to" => "items", "method" => "with_item",
                                                     "item" => "accordion-item" }.merge(hint.transform_keys(&:to_s)) })
  end

  def items(*children)
    instance("accordion", "slots" => { "Items" => { "layout" => layout, "children" => children } })
  end

  def item(title, answer = nil, open: true, name: "accordion-item")
    kids = [frame("accordion-trigger", [text(title)])]
    kids << frame("accordion-content", answer ? [text(answer)] : [], hidden: !open) unless answer == false
    frame(name, kids)
  end

  def test_an_item_with_no_keywords_is_its_bare_call
    lines, warnings = render(items(item("One", false)), accordion)

    assert_equal ["<%= poetry_accordion do |accordion| %>", "  <% accordion.with_item %>", "<% end %>"], lines
    assert_empty warnings
  end

  def test_a_hidden_item_is_left_out
    lines, = render(items(item("One", false), item("Two", false).merge("hidden" => true)),
                    accordion(keywords: { "title" => "accordion-trigger" }))

    assert_equal [%(  <% accordion.with_item(title: "One") %>)], lines[1..-2]
  end

  def test_a_keyword_whose_part_shows_no_text_is_left_out
    blank = frame("accordion-item", [frame("accordion-trigger", [])])
    keywords = { "title" => "accordion-trigger", "badge" => "accordion-badge" }

    assert_equal ["  <% accordion.with_item %>"], render(items(blank), accordion(keywords: keywords)).first[1..-2]
  end

  # A required value: no part shows is made from the item's first text, and reported.
  def test_a_required_value_nothing_shows_is_made_from_the_text_and_reported
    lines, warnings = render(items(item("Can I cancel?", "Yes.")),
                             accordion(keywords: { "title" => "accordion-trigger", "content" => "accordion-content" },
                                       required: ["value"]))

    assert_equal %(<%= poetry_accordion(open: %w[can-i-cancel]) do |accordion| %>), lines.first
    assert_equal [%(with_item: value: made from the item's text ("can-i-cancel"))], warnings
  end

  # An open item has a value to name it by; without one, or with nothing in its panel, it is not listed open.
  def test_only_an_item_with_a_value_and_an_answer_is_listed_open
    keywords = { "title" => "accordion-trigger", "content" => "accordion-content" }
    unvalued = render(items(item("Can I cancel?", "Yes.")), accordion(keywords: keywords)).first
    unanswered = render(items(item("Can I cancel?", nil)), accordion(keywords: keywords, required: ["value"]))

    assert_equal "<%= poetry_accordion do |accordion| %>", unvalued.first
    assert_equal "<%= poetry_accordion do |accordion| %>", unanswered.first.first
  end

  def test_an_item_with_no_content_in_the_design_gets_an_empty_block
    keywords = { "title" => "accordion-trigger", "content" => "accordion-content" }
    lines, warnings = render(items(item("One", false)), accordion(keywords: keywords))
    _, answered = render(items(item("One", "Yes.")), accordion(keywords: keywords))

    assert_equal [%(  <% accordion.with_item(title: "One") { "" } %>)], lines[1..-2]
    assert_equal ["with_item: an item with no content in the design gets an empty block"], warnings
    assert_empty answered
  end

  # A keyword the item itself renders is the item's whole text, whatever the designer named the item's layer.
  def test_a_keyword_rendered_by_the_item_itself_is_all_its_text
    keywords = { "label" => "accordion-item" }
    named = render(items(item("One", "Yes.")), accordion(keywords: keywords)).first[1..-2]
    renamed = render(items(item("One", "Yes.", name: "Item 1")), accordion(keywords: keywords)).first[1..-2]
    blank = render(items(frame("accordion-item", [])), accordion(keywords: keywords)).first[1..-2]

    assert_equal [%(  <% accordion.with_item(label: "One Yes.") %>)], named
    assert_equal [%(  <% accordion.with_item(label: "One Yes.") %>)], renamed
    assert_equal ["  <% accordion.with_item %>"], blank
  end

  def menu
    component("dropdown_menu", "texts" => { "Trigger" => { "to" => "slot", "name" => "trigger" } })
  end

  def trigger_line(held, *components)
    snap = instance("dropdown_menu", "texts" => { "Trigger" => "Open" },
                                     "nested" => { "dropdown-menu-trigger" => held })
    render(snap, menu, *components).first[1]
  end

  def test_a_held_component_without_code_hints_is_written_as_text
    assert_equal %(  <% dropdown_menu.with_trigger { "Open" } %>), trigger_line(instance("toggle"))
  end

  def test_a_held_text_button_is_its_text_with_its_options
    held = instance("button", "variant" => { "size" => "default", "variant" => "ghost" },
                              "texts" => { "Label" => "Open menu" }, "swaps" => { "Leading" => "plus" })

    assert_equal %(  <% dropdown_menu.with_trigger(variant: :ghost) { "Open menu" } %>), trigger_line(held, button)
    assert_equal %(  <% dropdown_menu.with_trigger { "Open menu" } %>),
                 trigger_line(held.merge("variant" => {}), button)
  end

  # A pager's page number: an icon-size button whose text is shown is a text button.
  def test_a_held_icon_button_showing_its_text_is_its_text
    held = instance("button", "variant" => { "size" => "icon" }, "texts" => { "Label" => "2" },
                              "booleans" => { "Text" => true })

    assert_equal %(  <% dropdown_menu.with_trigger(size: :icon) { "2" } %>), trigger_line(held, button)
  end

  def test_a_held_icon_button_is_its_first_icon_labelled_by_its_text
    held = instance("button", "variant" => { "size" => "icon" }, "swaps" => { "Leading" => "bell", "Trailing" => "x" })

    assert_equal %(  <% dropdown_menu.with_trigger(size: :icon) { poetry_icon(name: :bell) } %>),
                 trigger_line(held, button)
    assert_equal %(  <% dropdown_menu.with_trigger(size: :icon, label: "Alerts") { "Alerts" } %>),
                 trigger_line(held.merge("texts" => { "Label" => "Alerts" }).except("swaps"), button)
  end

  def test_a_held_component_with_no_texts_or_swaps_is_empty
    bare = component("button", "axes" => { "size" => STYLE })

    assert_equal %(  <% dropdown_menu.with_trigger(size: :icon) { "" } %>),
                 trigger_line(instance("button", "variant" => { "size" => "icon" }).except("swaps"), bare)
  end

  def slotted(gap, *children)
    instance("card", "slots" => { "Content" => { "layout" => layout(gap: gap), "children" => children } })
  end

  # The card's main: its own gap 24, its Content slot's 12.
  def laid_out_card
    slot = { "type" => "FRAME", "name" => "card-content", "slot" => "Content",
             "layout" => { "mode" => "VERTICAL", "gap" => { "value" => 12.0 } }, "children" => [] }
    tree = { "type" => "FRAME", "name" => "card", "layout" => { "mode" => "VERTICAL", "gap" => { "value" => 24.0 } },
             "children" => [slot] }
    card.merge("variants" => [{ "props" => {}, "tree" => tree }])
  end

  def test_a_slot_whose_gap_is_its_mains_holds_its_children_unwrapped
    two = [text("One"), text("Two")]

    refute_includes render(slotted(12, *two), laid_out_card).first.join("\n"), "<div"
    refute_includes render(slotted(12.5, *two), laid_out_card).first.join("\n"), "<div"
    refute_includes render(slotted(16, text("One")), laid_out_card).first.join("\n"), "<div"
    refute_includes render(slotted(16, *two), card).first.join("\n"), "<div"
  end

  def test_a_slot_whose_gap_the_designer_changed_is_wrapped
    lines, = render(slotted(16, text("One"), text("Two")), laid_out_card)

    assert_equal %(  <div class="flex flex-col gap-4">), lines[1]
  end

  # In a slot left as it is, a child that fills the slot's width keeps to its own classes.
  def test_a_filling_child_of_an_unchanged_slot_takes_no_stretch
    filling = frame("row", [text("One")], sizing: { "h" => "FILL", "v" => "HUG" })

    assert_equal %(  <div class="flex flex-col">), render(slotted(12, filling), laid_out_card).first[1]
  end
end
