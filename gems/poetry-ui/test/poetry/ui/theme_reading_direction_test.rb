# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # A theme's rules name the start and the end of a line, not the left and
    # the right, so that a gutter, a corner, a rule or a corner button lands
    # on the right side of a page read right to left. Left to right the two
    # draw the same: no picture tells them apart, and the transcription-
    # fidelity gate records a difference from the source without knowing
    # what it is for. `rake test:testers` reads the parts in a browser.
    class ThemeReadingDirectionTest < ActiveSupport::TestCase
      THEMES = Dir[File.expand_path("../../../themes/*.css", __dir__)]

      # A utility that names a physical side, once its variants are off.
      PHYSICAL = /\A-?(?:text-(?:left|right)\z|float-|(?:scroll-)?[mp][lr]-|(?:left|right)-|border-[lr](?![a-z])|
                  rounded-(?:l|r|tl|tr|bl|br)(?![a-z]))/x

      # The rules whose side is not the reading direction's to choose, each
      # with the reason.
      PHYSICAL_RULES = {
        "cn-sheet-side-" => "the caller names the edge the sheet hangs on",
        "cn-drawer-direction-" => "the caller names the edge the drawer comes from",
        "cn-sidebar-mobile-" => "the caller names the edge the sidebar hangs on",
        "cn-sidebar-inset" => "the inset gives up its margin beside the sidebar, whose edge the caller names",
        "cn-input-otp-slot" => "a code's cells run left to right whatever the page does (the row is dir=ltr)",
        "cn-radio-group-indicator-icon" => "half the width with half its own size back: the middle, both ways round"
      }.freeze

      # Every [selector, token] of a theme's rules.
      def tokens(css)
        rules = css.scan(/^\s*([^@\s}][^{};]*?) \{\s*@apply ([^;]*);/)
        rules.flat_map { |selector, body| body.split.map { |token| [selector, token] } }
      end

      # The token without its variants, whose brackets may hold colons.
      def utility(token)
        token.gsub(/\[[^\[\]]*(?:\[[^\[\]]*\][^\[\]]*)*\](?=.*:)/, "").split(":").last
      end

      def physical(css) = tokens(css).select { |_, token| utility(token).match?(PHYSICAL) }

      test "the theme roster is present" do
        assert_equal 9, THEMES.size
      end

      test "a rule that names a side is told from one that names the start or the end" do
        css = <<~CSS
          .cn-one {
            @apply pl-2 md:pe-2 [&>[data-slot]~[data-slot]]:border-l-0 has-[>[data-align=inline-end]]:[&>input]:pr-1.5;
          }
          .cn-two {
            @apply text-start -ml-1 before:me-1 data-[side=left]:slide-in-from-right-2 ml-[calc(--spacing(2)-1px)];
          }
        CSS

        assert_equal [%w[.cn-one pl-2], %w[.cn-one [&>[data-slot]~[data-slot]]:border-l-0],
                      %w[.cn-one has-[>[data-align=inline-end]]:[&>input]:pr-1.5], %w[.cn-two -ml-1],
                      %w[.cn-two ml-[calc(--spacing(2)-1px)]]], physical(css)
      end

      THEMES.each do |path|
        theme = File.basename(path, ".css")

        test "#{theme}: only a rule whose side is the caller's, or a fact, names the left or the right" do
          css = File.read(path)

          assert_operator tokens(css).size, :>, 1000
          left = physical(css).reject { |selector, _| PHYSICAL_RULES.keys.any? { |name| selector.include?(name) } }

          assert_empty left
        end
      end

      test "each rule that may name a side still does somewhere" do
        named = THEMES.flat_map { |path| physical(File.read(path)).map(&:first) }.uniq

        assert_empty(PHYSICAL_RULES.keys.reject { |name| named.any? { |selector| selector.include?(name) } })
      end
    end
  end
end
