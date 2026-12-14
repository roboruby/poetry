# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# Images beside a component's label (ScreenCompiler): one its main can show
# in an icon's box (an avatar in an icon button) is no structure in the
# label; any other image, or markup, is.
class ScreenImageTest < Minitest::Test
  include ScreenFacts

  def misses(library, element)
    compiler = screen_compiler_of(library)
    compiler.screen(page(element))
    compiler.misses
  end

  def button(*boxes)
    tree = layer("FRAME", "button", children: boxes + [text_layer("label", "Label")])
    library_entry("button", tree, code: { "texts" => { "Label" => { "to" => "content" } } })
  end

  def icon_box = layer("FRAME", "box", children: [{ "type" => "ICON", "name" => "plus", "icon" => "plus" }])

  def avatar(**attrs)
    el("img", [0, 0, 16, 16], attrs: attrs, image: { "data" => "data:image/png;base64,AAAA", "fit" => "cover" })
  end

  def labelled(*before)
    part("button", [0, 0, 60, 20], before + [words("Hi", [20, 0, 20, 20])])
  end

  def test_an_image_where_the_main_boxes_no_icon_is_structure
    assert_equal ["Button: Label holds more than text in this page (a img)"], misses(button, labelled(avatar))
  end

  def test_an_image_that_is_a_component_is_structure
    found = misses(button(icon_box), labelled(avatar("data-component" => "avatar")))

    assert_equal ["Button: Label holds more than text in this page (a avatar)"], found
  end

  def test_markup_beside_the_label_is_structure_where_the_main_boxes_an_icon
    found = misses(button(icon_box), labelled(el("div", [0, 0, 16, 16], [words("A", [0, 0, 8, 16])])))

    assert_equal ["Button: Label holds more than text in this page (a div)"], found
  end
end
