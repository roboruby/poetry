# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The CodeBlock's lines: one fragment per source line, highlighted by
    # rouge where the host has it, the escaped text where it has not.
    class CodeBlockHighlighterTest < Minitest::Test
      def highlight(lines, language: "ruby") = CodeBlockHighlighter.highlight_lines(lines, language: language)

      def test_a_source_is_its_lines_without_a_last_empty_one
        assert_equal [""], CodeBlockHighlighter.source_lines("")
        assert_equal [""], CodeBlockHighlighter.source_lines(nil)
        assert_equal %w[a b], CodeBlockHighlighter.source_lines("a\nb\n")
        assert_equal ["a", ""], CodeBlockHighlighter.source_lines("a\n\n")
      end

      # Rouge gives no line for the empty lines a source ends with; each
      # is still a line of the block.
      def test_empty_lines_at_the_end_keep_their_place
        assert_equal ['<span class="n">a</span>', "", ""], highlight(["a", "", ""])
      end

      # The count is the lines' count whatever rouge makes of them, here
      # a line that holds a line break.
      def test_there_is_one_fragment_for_each_line_given
        assert_equal ["one"], highlight(["one\ntwo"], language: "text")
      end

      def test_a_language_rouge_does_not_know_is_plain_escaped_text
        assert_equal ["x &lt; 1"], highlight(["x < 1"], language: "no-such-language")
      end

      def test_every_fragment_is_markup_the_page_may_take_as_it_is
        assert(highlight(["x < 1", ""]).all?(&:html_safe?))
        assert(without_rouge { highlight(["x < 1"]) }.all?(&:html_safe?))
      end

      def test_without_rouge_each_line_is_its_escaped_text
        plain = without_rouge { highlight(["x < 1", "", "y"]) }

        assert_equal ["x &lt; 1", "", "y"], plain
      end

      private

      def without_rouge
        original = CodeBlockHighlighter.method(:available?)
        CodeBlockHighlighter.define_singleton_method(:available?) { false }
        yield
      ensure
        CodeBlockHighlighter.define_singleton_method(:available?, original)
      end
    end
  end
end
