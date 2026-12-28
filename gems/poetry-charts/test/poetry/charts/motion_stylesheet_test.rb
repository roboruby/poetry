# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The motion stylesheet says its rules twice: where the system does not
    # ask for less motion, unless <html> says data-motion="reduce", and
    # where <html> says data-motion="full". A rule changed in one of the two
    # and not in the other would give one person another chart. What a page
    # then does is held in a browser (rake test:interaction).
    class MotionStylesheetTest < Minitest::Test
      SYSTEM = ':where(:root:not([data-motion="reduce"])) '
      PAGE = ':where(:root[data-motion="full"]) '

      def css
        @css ||= Poetry::Charts.root.join("app/assets/stylesheets/poetry-charts.css").read.gsub(%r{/\*.*?\*/}m, "")
      end

      # The stylesheet's rules in one form: what the system's media query
      # holds, or everything outside it that is no keyframe or property.
      def system_form = css[/^@media \(prefers-reduced-motion: no-preference\) \{\n(.*?)^\}/m, 1]

      def page_form
        css.sub(/^@media \(prefers-reduced-motion: no-preference\) \{\n.*?^\}/m, "")
           .gsub(/^@(?:property|keyframes) [^{]+\{.*?^\}/m, "")
      end

      def test_the_two_forms_hold_the_same_rules
        assert_equal system_form.gsub(SYSTEM, "").split, page_form.gsub(PAGE, "").split
        assert_equal 13, system_form.scan("{\n").size, "twelve rules and the query the hold sits in"
      end

      def test_every_rule_that_moves_a_chart_asks_the_page
        [[system_form, SYSTEM], [page_form, PAGE]].each do |form, scope|
          selectors = form.lines.grep(/\[data-animate\]/)

          assert_equal 15, selectors.size
          assert_empty(selectors.reject { |line| line.strip.start_with?(scope.strip) })
        end
      end

      def test_nothing_else_reads_the_system
        assert_equal 1, css.scan("prefers-reduced-motion").size
      end
    end
  end
end
