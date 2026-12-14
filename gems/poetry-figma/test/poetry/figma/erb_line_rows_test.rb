# frozen_string_literal: true

require "test_helper"

# A paragraph the compiler set line by line where its text broke beside a box (a sentence citing its sources, a
# key in a sentence) comes back as the one paragraph the app wrote: each "::line" row's items and each text
# between them joined as they are, their spaces their own characters (Matt's "Inline comes back inline" and
# "Option B", decision 61).
class ErbLineRowsTest < Minitest::Test
  def layout(mode = "VERTICAL", gap: 0, **extra)
    { "mode" => mode, "gap" => gap, "primary" => "MIN", "counter" => "MIN",
      "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 }, "paddingVars" => {} }.merge(extra.transform_keys(&:to_s))
  end

  # A frame as plugin/src/read.ts reads one: its surface always there, empty where it draws none.
  def frame(name, children = [], layout: self.layout, **extra)
    { "kind" => "frame", "name" => name, "layout" => layout, "width" => 340, "height" => 28,
      "sizing" => { "h" => "FILL", "v" => "HUG" }, "surface" => {}, "children" => children }
      .merge(extra.transform_keys(&:to_s))
  end

  # A line holding a box, as the compiler sets one: a row that does not wrap, its items nothing apart.
  def line(children, primary: "MIN")
    frame("::line", children, layout: layout("HORIZONTAL", counter: "BASELINE", primary: primary))
  end

  def text(characters, **extra)
    { "kind" => "text", "name" => "text", "characters" => characters, "style" => "text-sm/normal/leading-7",
      "fill" => "muted-foreground" }.merge(extra.transform_keys(&:to_s))
  end

  def cite(number)
    { "kind" => "component", "id" => "poetry/ui/citation", "name" => "citation", "variant" => {},
      "texts" => { "Label" => number }, "swaps" => {}, "slots" => {}, "sizing" => { "h" => "HUG", "v" => "HUG" } }
  end

  def spacer
    frame("spacer", width: 4, height: 0)
  end

  def emitter
    citation = { "id" => "poetry/ui/citation",
                 "code" => { "helper" => "poetry_citation", "texts" => { "Label" => { "to" => "content" } } } }
    Poetry::Figma::Erb.new({ "textStyles" => [], "components" => [citation] })
  end

  # The markup of a block on a page (the design's root keeps its frame), a level out.
  def written(block, erb = emitter)
    erb.render(frame("Page", [block])).lines.map(&:chomp)[1...-1].map { |line| line.delete_prefix("  ") }
  end

  def paragraph(words, classes = "text-sm leading-7 text-muted-foreground")
    %(<p class="#{classes}">#{words}</p>)
  end

  # "Orders ship within two working days [1], and a / refund is issued within five [2]. ORD-1041 is past / the
  # first of those [1]." at 340 px, as the compiler sets it.
  def citations
    frame("p", [line([text("Orders ship within two working days"), spacer, cite("1"), text(", and a ")]),
                line([text("refund is issued within five "), cite("2"), text(". ORD-1041 is past ")]),
                line([text("the first of those "), cite("1"), text(".")])])
  end

  def test_a_paragraph_set_line_by_line_comes_back_as_one_paragraph
    erb = emitter

    words = [%(Orders ship within two working days <%= poetry_citation { "1" } %>, and a refund is issued),
             %(within five <%= poetry_citation { "2" } %>. ORD-1041 is past the first of those),
             %(<%= poetry_citation { "1" } %>.)].join(" ")

    assert_equal [paragraph(words)], written(citations, erb)
    assert_empty erb.warnings
  end

  # The lines with no box after a line with an icon are a text that wraps: it joins the line before as it is.
  def test_a_wrapping_text_after_a_line_joins_it
    icon = { "kind" => "icon", "name" => "plus", "size" => 16 }
    block = frame("p", [line([text("Press the "), icon, text(" button in the toolbar to ")]),
                        text("add a row to the table, then save it.")])

    assert_equal [paragraph(%(Press the <%= poetry_icon(name: :plus, class: "size-4") %> button in the toolbar ) \
                            "to add a row to the table, then save it.")], written(block)
  end

  # A text, a line, a text: a box that ended its line keeps the space after it, a text of one space.
  def test_text_a_line_and_text_join_in_order
    block = frame("p", [text("Press the keys "), line([cite("1"), spacer, cite("2"), text(" ")]),
                        text("anywhere to open the command menu.")])

    assert_equal [paragraph(%(Press the keys <%= poetry_citation { "1" } %> <%= poetry_citation { "2" } %> ) +
                            %(anywhere to open the command menu.))], written(block)
  end

  # Centred lines are a centred paragraph, as the first row's alignment says; the text alone says nothing.
  def test_the_lines_alignment_is_the_paragraphs
    block = frame("p", [text("This is the public homepage. "), line([cite("1")], primary: "CENTER"),
                        line([text(" and "), cite("2")])])

    assert_equal [paragraph(%(This is the public homepage. <%= poetry_citation { "1" } %> and ) +
                            %(<%= poetry_citation { "2" } %>), "text-sm leading-7 text-muted-foreground text-center")],
                 written(block)
  end

  # A layer after the lines (a badge out of the flow) keeps its place after the paragraph.
  def test_a_layer_after_the_lines_keeps_its_place
    written = written(frame("p", [line([text("Orders ship "), cite("1")]), text("today."), frame("Note")]))

    assert_equal([%(  #{paragraph(%(Orders ship <%= poetry_citation { "1" } %>today.))})],
                 written.select { |markup| markup.start_with?("  <p") })
    assert_equal %w[p div], written.grep(/\A  <(p|div)\b/) { Regexp.last_match(1) }
  end

  # A text named as a line is a text.
  def test_a_text_named_as_a_line_is_a_text
    written = written(frame("p", [text("Orders ship ", name: "::line"), line([cite("1")])]))

    assert_equal [paragraph(%(Orders ship <%= poetry_citation { "1" } %>))], written
  end

  # A block drawing a box around its lines keeps it, the paragraph inside.
  def test_a_block_with_a_fill_keeps_its_box_around_the_paragraph
    written = written(citations.merge("surface" => { "fill" => { "var" => "muted", "opacity" => 1 } }))

    assert_equal [%(<div class="flex flex-col bg-muted">), "</div>"], written.values_at(0, -1)
    assert_equal 3, written.length
    assert written[1].start_with?(%(  <p class="text-sm leading-7 text-muted-foreground">Orders ship))
  end

  # The design's root keeps its frame and width: its lines are one paragraph inside it.
  def test_the_roots_lines_are_one_paragraph_inside_it
    written = emitter.render(citations).lines.map(&:chomp)

    assert_equal 3, written.length
    assert written[1].start_with?(%(  <p class="text-sm leading-7 text-muted-foreground">Orders ship))
  end

  # A layer a designer put between two lines keeps its place: the lines around it are not gathered past it, each
  # a paragraph of its own.
  def test_lines_split_by_another_layer_are_each_a_paragraph
    written = written(frame("p", [text("See "), line([text("Orders ship "), cite("1")]), frame("Note"),
                                  line([text("refund "), cite("2")])]))

    assert_equal([%(  #{paragraph("See ")}), %(  #{paragraph(%(Orders ship <%= poetry_citation { "1" } %>))}),
                  %(  #{paragraph(%(refund <%= poetry_citation { "2" } %>))})],
                 written.select { |markup| markup.start_with?("  <p") })
    assert_equal %w[p p div p], written.grep(/\A  <(p|div)\b/) { Regexp.last_match(1) }
  end

  # A line holding a layer no paragraph can (a frame of code) is written as the frames it is, and the writer says
  # so.
  def test_a_line_holding_a_frame_is_written_as_frames_with_a_warning
    erb = emitter
    code = frame("code", [text("app/views/home.html.erb")], layout: layout("HORIZONTAL"))
    written = written(frame("p", [text("Edit "), line([code]), line([text("or "), cite("1")])]), erb)

    assert_includes written.join("\n"), "app/views/home.html.erb"
    refute(written.any? { |markup| markup.start_with?("<p") })
    # The line beside it that a paragraph can hold is one, the frame's line not gathered with it.
    assert_includes written, %(  #{paragraph(%(or <%= poetry_citation { "1" } %>))})
    assert_includes erb.warnings, "::line holds a layer that is not a text, an instance or an icon: written as " \
                                  "frames, not one paragraph"
  end

  # Texts alone, with no line of a box among them, are written as they are today.
  def test_texts_with_no_line_are_written_as_texts
    written = written(frame("div", [text("One"), text("Two")]))

    assert_equal 4, written.length
    assert written[1].strip.start_with?("<p") && written[2].strip.start_with?("<p")
  end
end
