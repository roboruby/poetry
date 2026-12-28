# frozen_string_literal: true

require "test_helper"

# The examples are written to be copied, so they follow the direction the
# reader's page is read in: a class that names the left or the right puts an
# Arabic page's amounts, rules and gaps on the wrong side. Left to right the
# two draw the same, so nobody sees it here. The docs' own pages, their
# layouts and header among them, are held to the same.
class SamplesReadingDirectionTest < ActiveSupport::TestCase
  PHYSICAL = /(?<![\w.-])-?(?:text-(?:left|right)|float-(?:left|right)|(?:scroll-)?[mp][lr]-[\w.\[]+|
              border-[lr](?![a-z])|rounded-(?:l|r|tl|tr|bl|br)(?![a-z])|(?:left|right)-(?:\d|\[|auto|full))/x

  # A cell's align attribute names a side itself.
  ALIGNED = /\[&\[align=\w+\]\]:text-\w+/

  # An arrow or a chevron that points along the line: onward, or back.
  ALONG = /poetry_icon\((?:[^()]|\([^()]*\))*?name: :"(?:arrow|chevron)-(?:left|right)"(?:[^()]|\([^()]*\))*\)/m

  # The arrows that are not a way onward or back, each with the reason.
  NOT_TURNED = {
    "app/views/examples/components/icon/_default.html.erb" => "the example is the icon itself",
    "app/views/examples/components/dropdown-menu/_radio_with_icons.html.erb" => "a picture beside a choice, no way onward"
  }.freeze

  # Every place a template names a side, comments apart: "file:line class".
  def physical(files)
    files.flat_map do |file|
      File.readlines(file, encoding: "UTF-8").each_with_index.filter_map do |line, index|
        next if line.lstrip.start_with?("<%#")

        side = line.gsub(ALIGNED, "")[PHYSICAL]
        "#{file.delete_prefix("#{Poetry::Docs.root}/")}:#{index + 1} #{side}" if side
      end
    end
  end

  test "the examples name the start and the end of a line, not the left and the right" do
    examples = Dir[Poetry::Docs.root.join("app/views/examples/**/*.erb").to_s]

    assert_operator examples.size, :>, 100
    assert_empty physical(examples)
  end

  test "the docs' own pages, layouts and header do too" do
    pages = Dir[Poetry::Docs.root.join("app/views/{layouts,poetry,shared}/**/*.erb").to_s]

    assert_operator pages.size, :>, 50
    assert_empty physical(pages)
  end

  test "an arrow that points onward or back turns with the line" do
    arrows = Dir[Poetry::Docs.root.join("app/views/**/*.erb").to_s].flat_map do |file|
      File.read(file, encoding: "UTF-8").scan(ALONG).map { |icon| { file: file.delete_prefix("#{Poetry::Docs.root}/"), icon: icon } }
    end
    still = arrows.reject { |arrow| arrow[:icon].match?(/cn-rtl-flip|rtl:rotate-180/) }.pluck(:file)

    assert_operator arrows.size, :>, 10
    assert_equal NOT_TURNED.keys.sort, still.sort
  end
end
