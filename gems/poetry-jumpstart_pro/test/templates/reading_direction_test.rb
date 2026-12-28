# frozen_string_literal: true

require "test_helper"

# The screens follow the direction the app is read in: a class that names the
# left or the right puts an Arabic page's amounts, its actions and a quote's
# rule on the wrong side. Left to right the two draw the same, so nobody sees
# it there.
class ReadingDirectionTest < Minitest::Test
  PHYSICAL = /(?<![\w.-])-?(?:text-(?:left|right)|float-(?:left|right)|(?:scroll-)?[mp][lr]-[\w.\[]+|
              border-[lr](?![a-z])|rounded-(?:l|r|tl|tr|bl|br)(?![a-z])|(?:left|right)-(?:\d|\[|auto|full))/x

  # An arrow or a chevron that points along the line: onward, or back.
  ALONG = /poetry_icon\((?:[^()]|\([^()]*\))*?name: :"(?:arrow|chevron)-(?:left|right)"(?:[^()]|\([^()]*\))*\)/m

  def test_the_templates_name_the_start_and_the_end_of_a_line
    templates = TemplateTree.each.select { |_, relative| relative.end_with?(".erb") }
    physical = templates.flat_map do |category, relative|
      TemplateTree.read(category, relative).lines.each_with_index.filter_map do |line, index|
        "#{category}/#{relative}:#{index + 1} #{line[PHYSICAL]}" if line.match?(PHYSICAL)
      end
    end

    assert_operator templates.size, :>, 50
    assert_empty physical
  end

  def test_an_arrow_that_points_onward_or_back_turns_with_the_line
    templates = TemplateTree.each.select { |_, relative| relative.end_with?(".erb") }
    arrows = templates.flat_map do |category, relative|
      TemplateTree.read(category, relative).scan(ALONG).map { |icon| ["#{category}/#{relative}", icon] }
    end
    still = arrows.reject { |_, icon| icon.match?(/cn-rtl-flip|rtl:rotate-180/) }

    assert_operator arrows.size, :>, 5
    assert_empty still
  end
end
