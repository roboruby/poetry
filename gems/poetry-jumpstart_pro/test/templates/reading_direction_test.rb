# frozen_string_literal: true

require "test_helper"

# The screens follow the direction the app is read in: a class that names the
# left or the right puts an Arabic page's amounts, its actions and a quote's
# rule on the wrong side. Left to right the two draw the same, so nobody sees
# it there.
class ReadingDirectionTest < Minitest::Test
  PHYSICAL = /(?<![\w.-])-?(?:text-(?:left|right)|float-(?:left|right)|(?:scroll-)?[mp][lr]-[\w.\[]+|
              border-[lr](?![a-z])|rounded-(?:l|r|tl|tr|bl|br)(?![a-z])|(?:left|right)-(?:\d|\[|auto|full))/x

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
end
