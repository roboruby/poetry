# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The components whose own classes, beside the theme's, place words and
    # parts: they name the start and the end of a line. What still names the
    # left or the right hangs on the side a caller chose, or centres a part
    # by its left edge. Left to right the two draw the same, so no picture
    # tells them apart.
    class DictionaryReadingDirectionTest < ActiveSupport::TestCase
      PHYSICAL = /(?:\A|:)-?(?:text-(?:left|right)|(?:scroll-)?[mp][lr]-\S+|(?:left|right)-\S+|
                  border-[lr](?![a-z])\S*)\z/x

      # [component, element, classes that name a side]. The Sidebar's `side:`
      # names a side of the window, and its dialog's margin holds it there.
      ELEMENTS = [
        [Sidebar, %i[peer menu_button menu_action menu_badge menu_sub menu_sub_button menu_sub_item], []],
        [Sidebar, %i[mobile_left], %w[mr-auto]], [Sidebar, %i[mobile_right], %w[ml-auto]],
        [Trace, %i[line collapsible_trigger chevron], []],
        [Bubble, %i[content reactions], []],
        [AlertDialog, %i[header_size_default], []]
      ].freeze

      def classes(component, element) = component::Style.new.css(element).split

      ELEMENTS.each do |component, elements, sides|
        elements.each do |element|
          test "#{component.name.demodulize}'s #{element} names #{sides.empty? ? "no side" : "its caller's side"}" do
            named = classes(component, element).grep(PHYSICAL)

            assert_equal sides, named
          end
        end
      end

      # A translate names the left whichever way text runs, and a chevron
      # has one picture: each is turned round.
      test "what has no word for the start is turned round" do
        assert_equal %w[data-[side=right]:order-last rtl:data-[side=left]:order-last
                        rtl:data-[side=right]:order-none], classes(Sidebar, :peer).grep(/order-/)
        assert_equal %w[translate-x-px rtl:-translate-x-px], classes(Sidebar, :menu_sub).grep(/translate-x/)
        assert_equal %w[-translate-x-px rtl:translate-x-px], classes(Sidebar, :menu_sub_button).grep(/translate-x/)
        assert_includes classes(Trace, :chevron), "rtl:rotate-180"
      end

      # The inset gives up its margin beside the column while it is open:
      # the left, or the right for a column on the right, whichever way
      # text runs.
      Dir[Ui.root.join("themes/*.css").to_s].each do |path|
        test "#{File.basename(path, ".css")}: the inset meets the column on the column's side" do
          rule = File.read(path)[/^\.cn-sidebar-inset \{(.*?)\}/m, 1]
          inset = "md:peer-data-[variant=inset]"

          assert_equal ["#{inset}:ml-0", "#{inset}:peer-data-[state=collapsed]:ml-2",
                        "#{inset}:peer-data-[side=right]:ml-2",
                        "#{inset}:peer-data-[state=expanded]:peer-data-[side=right]:mr-0"],
                       rule.scan(/\S*:m[lr]-[\d.]+/)
        end
      end
    end
  end
end
