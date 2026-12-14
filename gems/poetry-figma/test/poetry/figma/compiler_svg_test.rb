# frozen_string_literal: true

require "test_helper"

# What the compiler reads off an element without compiling it: an icon's
# drawing, to know one icon wherever it renders; an svg Figma can import; and
# the colors an element draws its own box in.
class CompilerSvgTest < Minitest::Test
  Compiler = Poetry::Figma::Compiler

  def test_an_icons_shape_is_its_drawing_without_its_svg_tag_ids_or_spaces
    svg = %(<svg width="24" data-pf-id="1"><path data-pf-id="2" d="M0 0 L4 4" fill="none"/></svg>)

    assert_equal %(<pathd="M00L44"fill="none"/>), Compiler.shape(svg)
  end

  def test_a_portable_svg_writes_each_color_as_hex_and_drops_its_ids
    svg = %(<svg data-pf-id="1"><path data-pf-id="2" stroke="rgb(255, 128, 0)"/><circle fill="currentColor"/></svg>)

    assert_equal %(<svg><path stroke="#ff8000"/><circle fill="currentColor"/></svg>), Compiler.portable_svg(svg)
  end

  def test_a_masters_svg_is_black_wherever_it_has_a_color
    svg = %(<svg><path stroke="rgb(255, 128, 0)" fill="none"/></svg>)

    assert_equal %(<svg><path stroke="#000000" fill="none"/></svg>), Compiler.portable_svg(svg, black: true)
  end

  def test_an_elements_look_is_its_background_and_border_color
    el = { "colors" => { "backgroundColor" => "rgb(1, 2, 3)", "borderTopColor" => "rgb(4, 5, 6)" } }

    assert_equal ["rgb(1, 2, 3)", "rgb(4, 5, 6)"], Compiler.look(el)
  end
end
