# frozen_string_literal: true

require "test_helper"

# The edges of writing a block's line items back as one paragraph (see ErbInlineTest): which blocks and rows
# collapse, the spaces between the items, and an instance whose call takes more than one line.
class ErbInlineEdgesTest < Minitest::Test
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

  def row(children, gap: 3.94, name: "::inline")
    frame(name, children, layout: layout("HORIZONTAL", gap: gap, counter: "BASELINE", wrap: true))
  end

  def text(characters, **extra)
    { "kind" => "text", "name" => "text", "characters" => characters, "style" => "text-sm", "fill" => "foreground" }
      .merge(extra.transform_keys(&:to_s))
  end

  def badge(label, **extra)
    { "kind" => "component", "id" => "poetry/ui/badge", "name" => "badge", "variant" => {},
      "texts" => { "Label" => label }, "swaps" => {}, "slots" => {}, "sizing" => { "h" => "HUG", "v" => "HUG" } }
      .merge(extra.transform_keys(&:to_s))
  end

  def emitter
    badge = { "id" => "poetry/ui/badge",
              "code" => { "helper" => "poetry_badge", "block" => "badge",
                          "texts" => { "Label" => { "to" => "content" } },
                          "swaps" => { "Icon" => { "form" => "block", "name" => "icon" } } } }
    Poetry::Figma::Erb.new({ "textStyles" => [], "components" => [badge] })
  end

  # The markup of a block on a page (the design's root keeps its frame), a level out.
  def written(block)
    emitter.render(frame("Page", [block])).lines.map(&:chomp)[1...-1].map { |line| line.delete_prefix("  ") }
  end

  def paragraph?(lines)
    lines.length == 1 && lines.first.start_with?("<p")
  end

  # --- which blocks collapse ------------------------------------------------------------------------------------

  # A block's one layer is its row only when that layer is a frame named "::inline".
  def test_only_a_frame_named_inline_is_a_blocks_row
    other = written(frame("div", [row([text("Filed under"), badge("Rails")], name: "Tags")]))
    named = written(frame("div", [text("Filed under", name: "::inline")]))

    refute paragraph?(other)
    assert_equal [%(<div class="flex flex-col">), %(  <div class="flex flex-wrap gap-[3.94px] items-baseline">)],
                 other.first(2)
    assert_equal [%(<div class="flex flex-col">), %(  <p class="text-sm text-foreground">Filed under</p>), "</div>"],
                 named
  end

  # A block that shows another layer after its row keeps its div: the row is a paragraph in it.
  def test_a_block_showing_more_than_its_row_keeps_its_div
    lines = written(frame("div", [row([text("Filed under"), badge("Rails")]), text("Updated today")]))

    assert_equal [%(<div class="flex flex-col">),
                  %(  <p class="text-sm text-foreground">Filed under <%= poetry_badge { "Rails" } %></p>),
                  %(  <p class="text-sm text-foreground">Updated today</p>), "</div>"], lines
  end

  # A snapshot written by hand, or before the reader sent every frame's surface and padding, collapses as one
  # whose surface and padding draw nothing.
  def test_a_block_without_a_surface_or_padding_collapses
    bare = frame("div", [row([text("Filed under"), badge("Rails")])]).except("surface")
    unpadded = frame("div", [row([text("Filed under"), badge("Rails")])],
                     layout: layout.except("padding"))

    assert paragraph?(written(bare))
    assert paragraph?(written(unpadded))
  end

  # Padding on one side is padding: the block keeps its div.
  def test_a_block_padded_on_one_side_keeps_its_div
    padded = frame("div", [row([text("Filed under"), badge("Rails")])],
                   layout: layout(padding: { "t" => 0, "r" => 0, "b" => 0, "l" => 8 }))

    refute paragraph?(written(padded))
  end

  # A hidden layer in the row is left out, whatever it is.
  def test_a_hidden_frame_in_a_row_leaves_it_a_paragraph
    hidden = frame("Panel", [text("Closed")], hidden: true)

    assert paragraph?(written(frame("div", [row([text("Filed under"), badge("Rails"), hidden])])))
  end

  # --- the spaces between items ---------------------------------------------------------------------------------

  # A row of instances alone: no text to take classes from, so the paragraph has none.
  def test_a_row_of_instances_alone_is_a_paragraph_without_classes
    assert_equal [%(<p><%= poetry_badge { "Rails" } %> <%= poetry_badge { "Hotwire" } %></p>)],
                 written(frame("div", [row([badge("Rails"), badge("Hotwire")])]))
  end

  # The compiler makes no gap of half a pixel or less (it is no space): the items touch.
  def test_a_gap_of_half_a_pixel_is_no_space
    assert_equal [%(<p class="text-sm text-foreground">Filed<%= poetry_badge { "Rails" } %></p>)],
                 written(frame("div", [row([text("Filed"), badge("Rails")], gap: 0.5)]))
  end

  # A text that already ends with its space, or begins with one, takes no second.
  def test_a_text_with_its_own_space_takes_no_second
    assert_equal [%(<p class="text-sm text-foreground">Tags: <%= poetry_badge { "Rails" } %> today</p>)],
                 written(frame("div", [row([text("Tags: "), badge("Rails"), text(" today")])]))
  end

  # An instance whose call takes lines (a tag with an icon) is written on one, a space between its parts.
  def test_an_instance_whose_call_takes_lines_is_written_on_one
    tagged = badge("Rails", swaps: { "Icon" => "check" })

    assert_equal [%(<p class="text-sm text-foreground">Filed under <%= poetry_badge do |badge| %> ) +
                  %(<% badge.with_icon { poetry_icon(name: :check) } %> Rails <% end %></p>)],
                 written(frame("div", [row([text("Filed under"), tagged])]))
  end
end
