# frozen_string_literal: true

require "test_helper"

# The examples are written to be copied, so they follow the direction the
# reader's page is read in: a class that names the left or the right puts an
# Arabic page's amounts, rules and gaps on the wrong side. Left to right the
# two draw the same, so nobody sees it here.
class SamplesReadingDirectionTest < ActiveSupport::TestCase
  PHYSICAL = /(?<![\w.-])-?(?:text-(?:left|right)|float-(?:left|right)|(?:scroll-)?[mp][lr]-[\w.\[]+|
              border-[lr](?![a-z])|rounded-(?:l|r|tl|tr|bl|br)(?![a-z]))/x

  # The Carousel's own gutter is physical, and the utilities a caller gives
  # replace it side for side. A cell's align attribute names a side itself.
  CAROUSEL = %r{/carousel/}
  ALIGNED = /\[&\[align=\w+\]\]:text-\w+/

  test "the examples name the start and the end of a line, not the left and the right" do
    examples = Dir[Poetry::Docs.root.join("app/views/examples/**/*.erb").to_s].grep_v(CAROUSEL)
    physical = examples.flat_map do |file|
      File.readlines(file, encoding: "UTF-8").each_with_index.filter_map do |line, index|
        side = line.gsub(ALIGNED, "")[PHYSICAL]
        "#{file.delete_prefix("#{Poetry::Docs.root}/")}:#{index + 1} #{side}" if side
      end
    end

    assert_operator examples.size, :>, 100
    assert_empty physical
  end
end
