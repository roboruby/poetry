# frozen_string_literal: true

require "test_helper"
require_relative "../../../rakelib/support/motion_rule"

module Poetry
  module Ui
    # The rule that stills every named part under reduced motion is a few
    # lines of poetry-core's tokens/aliases.css, and everything it does
    # rests on how they are written: outside every layer, with no
    # specificity, nothing important, the same in both forms, sparing what
    # says work is going on. css:verify_reduced_motion asks that of a
    # compiled build; this asks it of the source, and holds the check
    # itself to each way the rule could be broken.
    class MotionRuleTest < Minitest::Test
      Rule = PoetryMotion::Rule

      def source = @source ||= Poetry::Core.root.join("tokens/aliases.css").read

      # The rule alone, cut from the stylesheet: from its media query to the
      # comment that follows its last block.
      def rule
        @rule ||= begin
          from = source.index("@media (prefers-reduced-motion: reduce)")
          source[from...source.index("\n/* NativeSelect", from)]
        end
      end

      def test_the_rule_is_whole_in_the_source
        assert_empty Rule.missing(source)
        assert_empty Rule.missing(rule)
      end

      # A build of motion-off:hidden and motion-on:hidden, one form of each to
      # a line, as a compile writes them.
      def variants
        Rule::VARIANTS.flat_map do |name, (preference, unless_page, page)|
          system = ":root:not([data-motion=\"#{unless_page}\"])"
          query = "@media (prefers-reduced-motion: #{preference})"
          said = ":root[data-motion=\"#{page}\"]"
          ["#{query} { :where(#{system}, #{system} *).#{name}\\:hidden { a: b } }",
           ":where(#{said}, #{said} *).#{name}\\:hidden { a: b }"]
        end
      end

      def test_the_motion_variants_are_whole_when_each_has_both_forms
        assert_empty Rule.variants_missing(variants.join("\n"))
        assert_empty Rule.variants_missing("@layer utilities {\n#{variants.join("\n")}\n}")
      end

      def test_a_motion_variant_with_a_form_gone_is_missed_by_name
        names = Rule::VARIANTS.keys.flat_map { |name| ["#{name}: in the system's form", "#{name}: in the page's form"] }

        variants.each_index do |at|
          rest = variants.reject.with_index { |_, index| index == at }

          assert_equal [names[at]], Rule.variants_missing(rest.join("\n"))
        end
        assert_equal names, Rule.variants_missing(".motion-off\\:hidden { a: b }")
      end

      def test_a_motion_variants_page_form_inside_a_media_query_is_missed
        assert_equal ["motion-off: in the page's form"],
                     Rule.variants_missing(variants.tap { |all| all[1] = "@media print { #{all[1]} }" }.join("\n"))
      end

      def test_a_motion_variant_a_minifier_wrote_into_one_rule_with_another_is_found
        merged = variants.map { |rule| rule.sub("{ a: b }") { ", .other { a: b }" } }

        assert_empty Rule.variants_missing(merged.join("\n"))
      end

      # The shimmer's three rules, one to a line, as a compile writes them.
      def shimmer
        query = "@media (prefers-reduced-motion: reduce)"
        page = ->(word) { ":where(:root[data-motion=\"#{word}\"], :root[data-motion=\"#{word}\"] *).shimmer" }
        ["@layer utilities { #{query} { #{page.call("full")} { animation: tw-shimmer 2s; } } }",
         "@layer utilities { #{page.call("reduce")} { animation: none; } }",
         "#{query} { :where(:root[data-motion=\"full\"]) .shimmer { animation: revert-layer; } }"]
      end

      def test_the_shimmer_follows_the_page_when_its_three_rules_are_there
        assert_empty Rule.shimmer_missing(shimmer.join("\n"))
        assert_equal Rule::SHIMMER.keys, Rule.shimmer_missing(".shimmer { animation: tw-shimmer 2s }")
      end

      def test_a_shimmer_rule_gone_or_saying_something_else_is_missed_by_name
        shimmer.each_index do |at|
          rest = shimmer.reject.with_index { |_, index| index == at }
          changed = shimmer.tap { |all| all[at] = all[at].sub("animation:", "color:") }

          assert_equal [Rule::SHIMMER.keys[at]], Rule.shimmer_missing(rest.join("\n"))
          assert_equal [Rule::SHIMMER.keys[at]], Rule.shimmer_missing(changed.join("\n"))
        end
      end

      def test_a_shimmer_rule_for_the_page_inside_a_media_query_is_missed
        inside = shimmer.tap { |all| all[1] = "@media print { #{all[1]} }" }

        assert_equal [Rule::SHIMMER.keys[1]], Rule.shimmer_missing(inside.join("\n"))
      end

      def test_a_stylesheet_without_the_rule_lacks_all_of_it
        assert_equal ["transitions under the system's preference", "animations under the system's preference",
                      'transitions under data-motion="reduce"', 'animations under data-motion="reduce"'],
                     Rule.missing("[data-slot] { color: red; }")
      end

      def test_a_minified_build_reads_the_same
        minified = rule.gsub(/\s+/, " ").gsub(/ ?([{};,]) ?/, '\1').delete('"').gsub("::", ":").gsub(";}", "}")

        refute_includes minified, "\n"
        assert_empty Rule.missing(minified)
      end

      def test_one_form_gone_is_missed_and_the_other_is_not
        forced = rule[rule.index(':where(:root[data-motion="reduce"])')..]
        system = rule[0...rule.index(':where(:root[data-motion="reduce"])')]

        assert_equal ["transitions under the system's preference", "animations under the system's preference"],
                     Rule.missing(forced)
        assert_equal ['transitions under data-motion="reduce"', 'animations under data-motion="reduce"'],
                     Rule.missing(system)
      end

      def test_inside_a_layer_the_rule_would_lose_to_the_theme_and_is_missed
        assert_equal 4, Rule.missing("@layer base {\n#{rule}}\n").size
        assert_equal 4, Rule.missing("@layer components{@layer inner{#{rule}}}").size
      end

      def test_the_system_form_outside_its_media_query_or_under_another_is_missed
        bare = rule.sub("@media (prefers-reduced-motion: reduce) {", "@media (min-width: 0) {")
        doubled = "@media (min-width: 0) {\n#{rule}}\n"

        assert_equal ["transitions under the system's preference", "animations under the system's preference"],
                     Rule.missing(bare)
        assert_equal 4, Rule.missing(doubled).size
      end

      def test_a_declaration_marked_important_would_be_a_floor_and_is_missed
        assert_equal ["animations under the system's preference", 'animations under data-motion="reduce"'],
                     Rule.missing(rule.gsub("animation: none;", "animation: none !important;"))
        assert_equal ["transitions under the system's preference", 'transitions under data-motion="reduce"'],
                     Rule.missing(rule.gsub("transition: none;", "transition: none !important;"))
      end

      def test_a_zero_duration_is_not_the_rule
        assert_equal ["animations under the system's preference", 'animations under data-motion="reduce"'],
                     Rule.missing(rule.gsub("animation: none;", "animation-duration: 0s;"))
        assert_equal 2, Rule.missing(rule.gsub("transition: none;", "transition-duration: 0s;")).size
      end

      def test_a_kept_kind_dropped_from_one_selector_is_missed
        once = rule.sub('[class*="animate-pulse"],', "")

        assert_equal ["animations under the system's preference"], Rule.missing(once)
        PoetryMotion::KEPT.each do |kind|
          assert_equal 2, Rule.missing(rule.gsub(%([class*="#{kind}"]), '[class*="other"]')).size, kind
        end
      end

      def test_a_pseudo_element_left_out_is_missed
        %w[::before ::after ::backdrop].each do |pseudo|
          forced = rule.sub(%(:where(:root[data-motion="reduce"]) :where([data-slot])#{pseudo}), ".other")

          assert_equal ['transitions under data-motion="reduce"'], Rule.missing(forced), pseudo
        end
      end

      def test_the_rule_may_share_a_block_with_other_selectors
        shared = rule.sub(':where(:root[data-motion="reduce"]) :where([data-slot]),',
                          '.shimmer, :where(:root[data-motion="reduce"]) :where([data-slot]),')

        assert_empty Rule.missing(shared)
      end

      def test_the_rule_spares_what_the_gate_spares
        PoetryMotion::KEPT.each { |kind| assert_includes rule, %([class*="#{kind}"]), kind }
        assert_equal PoetryMotion::KEPT.size * 8, rule.scan("[class*=").size
      end

      # -- the reader -----------------------------------------------------

      def test_rules_are_read_with_the_at_rules_around_them
        css = <<~CSS
          @import "other.css";
          @layer theme, base;
          /* a comment with a brace { in it */
          .a { color: red; }
          @layer base {
            .b, .c { color: blue; }
            @media (min-width: 1px) { .d { color: green } }
          }
          @keyframes spin { to { rotate: 360deg } }
          @property --x { syntax: "*"; inherits: false }
          .e { .f { color: black } }
        CSS

        assert_equal [[[], ".a", " color: red; "],
                      [["@layer base"], ".b, .c", " color: blue; "],
                      [["@layer base", "@media (min-width: 1px)"], ".d", " color: green "],
                      [[], ".e", " .f { color: black } "]], Rule.rules(css)
      end

      def test_a_brace_in_a_string_and_an_escaped_quote_in_a_class_name_are_text
        css = %(.a::before { content: "}{"; } .\\[\\&_\\[data-slot\\=\\'icon\\'\\]\\]\\:size-4 { width: 1rem } ) +
              %(.b { background: url('data:image/svg+xml,{') } .c { content: "a\\"}" })

        assert_equal([".a::before", ".\\[\\&_\\[data-slot\\=\\'icon\\'\\]\\]\\:size-4", ".b", ".c"],
                     Rule.rules(css).map { |_, selector, _| selector })
      end

      def test_a_block_that_never_closes_is_an_error
        error = assert_raises(ArgumentError) { Rule.rules(".a { color: red; .b { color: blue }") }

        assert_equal "a block of the stylesheet never closes", error.message
      end

      def test_a_selector_list_is_split_between_selectors_only
        assert_equal [":where(.a:not(.b,.c)):before", ".d", ":is(.e,:not(.f,.g))"],
                     Rule.selectors(":where(.a:not(.b,.c)):before,.d,:is(.e,:not(.f,.g))")
        assert_equal [".a"], Rule.selectors(".a")
      end

      def test_what_a_minifier_may_change_is_dropped
        assert_equal ":where(:root[data-motion=reduce]):where([data-slot]):before",
                     Rule.squeeze(%(:where(:root[data-motion="reduce"])\n  :where([data-slot])::before))
        assert_equal "[class*=animate-spin]", Rule.squeeze("[class*='animate-spin']")
      end
    end
  end
end
