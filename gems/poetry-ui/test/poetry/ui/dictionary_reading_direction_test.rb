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

      # What each dictionary still names the left or the right in, whole:
      # a side a caller chose, a part centred by its left edge, or a line
      # drawn from one edge to the other. Every other dictionary names none.
      SIDES = {
        "sidebar" => %w[mr-auto ml-auto data-[side=left]:left-0
                        data-[side=left]:group-data-[collapsible=offcanvas]:left-[calc(var(--sidebar-width)*-1)]
                        data-[side=right]:right-0
                        data-[side=right]:group-data-[collapsible=offcanvas]:right-[calc(var(--sidebar-width)*-1)]
                        group-data-[side=left]:border-r group-data-[side=right]:border-l
                        group-data-[side=left]:-right-4 group-data-[side=right]:-left-4 after:left-1/2
                        group-data-[collapsible=offcanvas]:after:left-full
                        group-data-[side=right]:group-data-[collapsible=offcanvas]:after:-left-0.5],
        "toaster" => %w[left-0 left-1/2 right-0 left-0 left-1/2 right-0],
        "drawer" => %w[mr-auto ml-(--drawer-inset,0px) ml-auto mr-(--drawer-inset,0px)
                       after:right-full after:left-full],
        "markdown" => %w[text-left text-right],
        "slider" => %w[data-[orientation=vertical]:left-1/2],
        "carousel" => %w[left-1/2 left-1/2],
        "resizable" => %w[after:left-1/2 aria-[orientation=horizontal]:after:left-0]
      }.freeze

      # The classes in a dictionary's strings that name a side, in order.
      def named_sides(file)
        code = File.readlines(file, encoding: "UTF-8").reject { |line| line.lstrip.start_with?("#") }.join
        code.scan(/"([^"]*)"/).flatten.flat_map(&:split).grep(PHYSICAL)
      end

      def classes(component, element) = component::Style.new.css(element).split

      ELEMENTS.each do |component, elements, sides|
        elements.each do |element|
          test "#{component.name.demodulize}'s #{element} names #{sides.empty? ? "no side" : "its caller's side"}" do
            named = classes(component, element).grep(PHYSICAL)

            assert_equal sides, named
          end
        end
      end

      test "every dictionary names the start and the end of a line, but where the side is the caller's or a fact" do
        files = Dir[Ui.root.join("app/components/poetry/ui/*/style.rb").to_s]
        named = files.to_h { |file| [File.basename(File.dirname(file)), named_sides(file)] }

        assert_operator files.size, :>, 80
        assert_equal(SIDES, named.reject { |_, sides| sides.empty? })
      end

      # A translate names the left whichever way text runs, and a chevron
      # has one picture: each is turned round.
      test "what has no word for the start is turned round" do
        assert_equal %w[data-[side=right]:order-last rtl:data-[side=left]:order-last
                        rtl:data-[side=right]:order-none], classes(Sidebar, :peer).grep(/order-/)
        assert_equal %w[translate-x-px rtl:-translate-x-px], classes(Sidebar, :menu_sub).grep(/translate-x/)
        assert_equal %w[-translate-x-px rtl:translate-x-px], classes(Sidebar, :menu_sub_button).grep(/translate-x/)
        assert_equal %w[group-data-[orientation=vertical]/timeline:-translate-x-1/2
                        rtl:group-data-[orientation=vertical]/timeline:translate-x-1/2],
                     classes(Timeline, :separator).grep(/translate-x/)
        assert_includes classes(Trace, :chevron), "rtl:rotate-180"
        [DropdownMenu, ContextMenu, Menubar].each do |menu|
          assert_includes classes(menu, :sub_indicator), "rtl:rotate-180"
        end
      end

      # A popup that opens beside its anchor opens along the line, unless
      # the caller names a side. The sides of a Sheet and of a Sidebar are
      # edges of the window.
      test "no popup opens to the left or the right by default" do
        files = Dir[Ui.root.join("app/components/poetry/ui/*/component.rb").to_s]
        popups = files.map { |file| File.read(file, encoding: "UTF-8") }.grep(/behavior :popper/)
        sides = popups.filter_map { |code| code[/^ +option :side, :symbol, default: :"?([\w-]+)/, 1] }

        assert_operator sides.size, :>=, 4
        assert_includes sides, "inline-end"
        assert_empty sides & %w[left right]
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
