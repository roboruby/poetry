# frozen_string_literal: true

require "test_helper"

# A block's line items read back from Figma (the compiler's ::inline row: a label and its tags, an icon in a
# sentence) come back inline, as the one paragraph the app wrote, never as a flex container (Matt's "Inline
# comes back inline", decision 61).
class ErbInlineTest < Minitest::Test
  def layout(mode = "VERTICAL", gap: 0, **extra)
    { "mode" => mode, "gap" => gap, "primary" => "MIN", "counter" => "MIN",
      "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 }, "paddingVars" => {} }.merge(extra.transform_keys(&:to_s))
  end

  # A frame as plugin/src/read.ts reads one: its surface always there, empty where it draws none.
  def frame(name, children = [], layout: self.layout, **extra)
    { "kind" => "frame", "name" => name, "layout" => layout, "width" => 200, "height" => 20,
      "sizing" => { "h" => "FILL", "v" => "HUG" }, "surface" => {}, "children" => children }
      .merge(extra.transform_keys(&:to_s))
  end

  # The row the compiler gathered the items into, one space (3.94 px) apart unless given another gap.
  def row(children, gap: 3.94, **extra)
    frame("::inline", children, layout: layout("HORIZONTAL", gap: gap, counter: "BASELINE", wrap: true, **extra))
  end

  def text(characters, **extra)
    { "kind" => "text", "name" => "text", "characters" => characters, "style" => "text-sm", "fill" => "foreground" }
      .merge(extra.transform_keys(&:to_s))
  end

  def badge(label)
    { "kind" => "component", "id" => "poetry/ui/badge", "name" => "badge", "variant" => {},
      "texts" => { "Label" => label }, "swaps" => {}, "slots" => {}, "sizing" => { "h" => "HUG", "v" => "HUG" } }
  end

  def spacer
    frame("spacer", width: 4, height: 0)
  end

  def emitter
    badge = { "id" => "poetry/ui/badge",
              "code" => { "helper" => "poetry_badge", "texts" => { "Label" => { "to" => "content" } } } }
    Poetry::Figma::Erb.new({ "textStyles" => [], "components" => [badge] })
  end

  # The markup of a block on a page (the design's root keeps its frame), a level out.
  def written(block, erb = emitter)
    erb.render(frame("Page", [block])).lines.map(&:chomp)[1...-1].map { |line| line.delete_prefix("  ") }
  end

  # A label and its tags, a space apart: the paragraph in the block's place, its instances inline.
  def test_a_blocks_line_items_come_back_as_one_paragraph
    erb = emitter
    block = frame("div", [row([text("Filed under"), badge("Rails"), badge("Hotwire")])])

    assert_equal [%(<p class="text-sm text-foreground">Filed under <%= poetry_badge { "Rails" } %> ) +
                  %(<%= poetry_badge { "Hotwire" } %></p>)], written(block, erb)
    assert_empty erb.warnings
  end

  # In a row of no gap each text holds the spaces Chrome drew as its own characters: they join as they are, so
  # punctuation after an instance gets no space.
  def test_texts_join_with_the_spaces_they_hold
    block = frame("div", [row([text("Status "), badge("New"), text(", since today")], gap: 0)])

    assert_equal [%(<p class="text-sm text-foreground">Status <%= poetry_badge { "New" } %>, since today</p>)],
                 written(block)
  end

  # A spacer between two boxes is the space Chrome drew there, and an icon is its call.
  def test_a_spacer_between_two_boxes_is_a_space_and_an_icon_its_call
    icon = { "kind" => "icon", "name" => "plus", "size" => 16 }
    block = frame("div", [row([text("Press "), badge("⌘"), spacer, badge("K"), text(" or "), icon], gap: 0)])

    assert_equal [%(<p class="text-sm text-foreground">Press <%= poetry_badge { "⌘" } %> <%= poetry_badge { "K" } %>) +
                  %( or <%= poetry_icon(name: :plus, class: "size-4") %></p>)], written(block)
  end

  def test_a_centred_or_right_aligned_row_is_a_paragraph_aligned_alike
    centred = written(frame("div", [row([text("Hi"), badge("A")], primary: "CENTER")]))
    right = written(frame("div", [row([text("Hi"), badge("A")], primary: "MAX")]))

    assert_equal %(<p class="text-sm text-foreground text-center">Hi <%= poetry_badge { "A" } %></p>), centred.first
    assert_equal %(<p class="text-sm text-foreground text-right">Hi <%= poetry_badge { "A" } %></p>), right.first
  end

  # A block with a box of its own (padding, a fill) keeps it around the paragraph; the paragraph takes its place
  # in its parent (filling a row).
  def test_a_block_with_a_box_holds_the_paragraph_which_sits_in_its_parent_as_the_block_did
    items = row([text("Hi"), badge("A")])
    padded = frame("div", [items], layout: layout(padding: { "t" => 8, "r" => 8, "b" => 8, "l" => 8 }))
    filled = frame("div", [items], surface: { "fill" => { "var" => "muted", "opacity" => 1 } })
    filling = frame("Row", [frame("div", [items])], layout: layout("HORIZONTAL"))

    assert_equal [%(<div class="flex flex-col p-2">),
                  %(  <p class="text-sm text-foreground">Hi <%= poetry_badge { "A" } %></p>), "</div>"], written(padded)
    assert_equal %(<div class="flex flex-col bg-muted">), written(filled).first
    # A frame read with its fill alone (no surface) keeps it as well.
    older = filled.except("surface").merge("fill" => "muted")

    assert_equal %(<div class="flex flex-col bg-muted">), written(older).first
    assert_equal %(  <p class="text-sm text-foreground flex-1">Hi <%= poetry_badge { "A" } %></p>), written(filling)[1]
  end

  # A frame among the items (a code chip kept as layers, an image a designer dropped in) cannot sit in a
  # paragraph: the row is written as frames, as before, and the writer says so.
  def test_a_frame_among_the_items_falls_back_to_frames_with_a_warning
    erb = emitter
    chip = frame("code", [text("bin/dev", style: "text-sm/regular/font-mono")], fill: "muted")
    output = written(frame("div", [row([text("Run"), chip])]), erb)

    assert_equal %(<div class="flex flex-col">), output.first
    assert_equal %(  <div class="flex flex-wrap gap-[3.94px] items-baseline">), output[1]
    assert_includes erb.warnings,
                    "::inline holds a layer that is not a text, an instance or an icon: written as frames, " \
                    "not one paragraph"
  end

  # Only the compiler's row is a paragraph: a designer's own row of a text and an instance stays a flex row.
  def test_a_row_of_its_own_writes_as_before
    output = written(frame("Row", [text("Total"), badge("Paid")], layout: layout("HORIZONTAL", gap: 8)))

    assert_equal [%(<div class="flex gap-2">), %(  <p class="text-sm text-foreground">Total</p>),
                  %(  <%= poetry_badge { "Paid" } %>), "</div>"], output
  end

  # The design's root, a paragraph or not, keeps its frame (and with it the width it was given).
  def test_the_designs_root_keeps_its_frame
    output = emitter.render(frame("div", [row([text("Hi"), badge("A")])])).lines.map(&:chomp)

    assert_equal [%(<div class="flex flex-col">),
                  %(  <p class="text-sm text-foreground">Hi <%= poetry_badge { "A" } %></p>), "</div>"], output
  end

  # A layer the design hides is not in the paragraph.
  def test_a_hidden_item_is_left_out
    block = frame("div", [row([text("Hi"), badge("A").merge("hidden" => true), text("there").merge("hidden" => true),
                               badge("B")])])

    assert_equal [%(<p class="text-sm text-foreground">Hi <%= poetry_badge { "B" } %></p>)], written(block)
  end
end
