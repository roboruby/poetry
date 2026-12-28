# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # What a reader copies follows the direction their page is read in: a
    # preview or a block that aligns, spaces or edges by the left or the
    # right puts an Arabic page's amounts on the wrong side of the column.
    # Left to right the two draw the same, so no picture tells them apart.
    class SamplesReadingDirectionTest < ActiveSupport::TestCase
      # A utility that names a physical side, whatever variants lead it.
      PHYSICAL = /(?<![\w.-])-?(?:text-(?:left|right)|float-(?:left|right)|(?:scroll-)?[mp][lr]-[\w.\[]+|
                  border-[lr](?![a-z])|rounded-(?:l|r|tl|tr|bl|br)(?![a-z]))/x

      # An arrow or a chevron that points along the line: onward, or back.
      ALONG = /poetry_icon\((?:[^()]|\([^()]*\))*?name: :"(?:arrow|chevron)-(?:left|right)"(?:[^()]|\([^()]*\))*\)/m

      def physical(files)
        files.flat_map do |file|
          File.readlines(file, encoding: "UTF-8").each_with_index.filter_map do |line, index|
            next if line.strip.start_with?("#")

            "#{Pathname(file).relative_path_from(Ui.root)}:#{index + 1} #{line[PHYSICAL]}" if line.match?(PHYSICAL)
          end
        end
      end

      test "the previews name the start and the end of a line, not the left and the right" do
        previews = Dir[Ui.root.join("app/components/**/{preview.rb,*preview.html.erb}").to_s]

        assert_operator previews.size, :>, 90
        assert_empty physical(previews)
      end

      test "the blocks do too" do
        blocks = Dir[Ui.root.join("lib/generators/poetry/block/templates/*.erb").to_s]

        assert_operator blocks.size, :>, 5
        assert_empty physical(blocks)
      end

      test "an arrow in a block, a recipe or a scaffold that points onward or back turns with the line" do
        views = Dir[Ui.root.join("lib/generators/poetry/**/*.{erb,erb.tt}").to_s]
        arrows = views.flat_map { |file| File.read(file, encoding: "UTF-8").scan(ALONG) }

        assert_not_empty arrows
        assert_empty arrows.grep_v(/cn-rtl-flip|rtl:rotate-180/)
      end

      test "the views a scaffold writes do too" do
        views = Dir[Ui.root.join("lib/generators/poetry/scaffold_templates/templates/*.erb.tt").to_s]

        assert_operator views.size, :>, 3
        assert_empty physical(views)
      end
    end
  end
end
