# frozen_string_literal: true

require "test_helper"

# No preview layout stills a page for the browser walks. Until December
# 2026 each switched every animation and transition off under the reduced
# motion the walks emulate, for the pictures, and that hid for five
# months that most components ignored the preference: one that ignored it
# looked the same as one that honoured it. Poetry's own rule stills its
# parts now, as in an app, and the walks cancel and judge the rest
# (tools/visual/running.rb). A layout may say what a picture needs and
# nothing about motion.
class PreviewLayoutsTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  LAYOUTS = %w[poetry-charts poetry-motion poetry-ui].map do |gem|
    "gems/#{gem}/test/dummy/app/views/layouts/component_preview.html.erb"
  end.freeze
  # A declaration of an animation or a transition, whatever it says.
  MOTION = /(?<![\w-])(?:animation|transition)(?:-[a-z-]+)?\s*:[^;}]*/

  def test_the_preview_layouts_are_the_three_this_test_reads
    assert_equal LAYOUTS, Dir.glob("gems/*/test/dummy/app/views/layouts/component_preview.html.erb", base: ROOT).sort
  end

  # The layouts may say what a picture needs and nothing about motion: a
  # declaration of an animation or a transition there, on or off, would
  # make every walk blind again.
  def test_no_preview_layout_declares_an_animation_or_a_transition
    LAYOUTS.each do |layout|
      declared = styles(layout).scan(MOTION)

      assert_empty declared, "#{layout} says how things move: #{declared.inspect}"
    end
  end

  def test_each_preview_layout_still_hides_the_caret_and_poetry_uis_the_layers
    LAYOUTS.each do |layout|
      assert_match(/caret-color:\s*transparent\s*!important/, styles(layout), layout)
    end
    assert_match(/will-change:\s*auto\s*!important/, styles(LAYOUTS.last))
  end

  # The check above reads declarations, not words: a comment may say
  # "animation: none" and a declaration may not.
  def test_a_declaration_is_found_and_a_comment_or_a_longer_name_is_not
    css = "<style>/* once: animation: none !important; */ a { transition : none; animation-name:x }\n" \
          ".b { caret-color: red; --my-transition: 1; view-transition-name: card }</style>"
    found = css.gsub(%r{/\*.*?\*/}m, "").scan(MOTION)

    assert_equal ["transition : none", "animation-name:x "], found
  end

  private

  # What a layout's style blocks declare, their comments left out.
  def styles(layout)
    File.read(File.join(ROOT, layout)).scan(%r{<style\b[^>]*>(.*?)</style>}m).join("\n").gsub(%r{/\*.*?\*/}m, "")
  end
end
