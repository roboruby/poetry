# frozen_string_literal: true

require "test_helper"
require "timeout"

module Poetry
  module Ui
    # The tail closer: each case is a reply cut where a stream might cut
    # it, and what it should read as until the rest arrives.
    class MarkdownTailTest < Minitest::Test
      CASES = {
        # Emphasis: closed where it stands, innermost first.
        "Ships **tomorr" => "Ships **tomorr**",
        "Ships *soon" => "Ships *soon*",
        "~~gone" => "~~gone~~",
        "**bold and _nested" => "**bold and _nested_**",
        "trailing space **bold " => "trailing space **bold** ",
        "- item **one**\n- item **tw" => "- item **one**\n- item **tw**",
        # A mark with nothing after it yet is taken out, not closed.
        "Here is **" => "Here is ",
        "word **" => "word ",
        # A closing mark half arrived is completed.
        "Here is **bold*" => "Here is **bold**",
        "Ships ~~today~" => "Ships ~~today~~",
        "About ~5 minutes" => "About ~5 minutes",
        # Code spans, with the marks opened before them.
        "Use `Arr" => "Use `Arr`",
        "Use `" => "Use ",
        "Use ``a ` b" => "Use ``a ` b``",
        "Use ``a `" => "Use ``a ` ``",
        "**bold `co" => "**bold `co`**",
        # A link whose address is still being written is its label; an image is nothing.
        "See [the fulf" => "See the fulf",
        # A citation's mark half written is left out until it is whole.
        "Ships in two days [1" => "Ships in two days ",
        "Ships in two days [" => "Ships in two days ",
        "See [the docs]" => "See the docs",
        "**see [the do" => "**see the do**",
        "Chart: ![sales ch" => "Chart: ",
        "Chart: ![sales chart]" => "Chart: ",
        "See [the docs](https://exam" => "See the docs",
        "See [the docs](https://example.com \"Our do" => "See the docs",
        "Chart: ![sales](https://ex" => "Chart: ",
        # A table's first row is a table at once; a row that is only its pipe waits.
        "Totals:\n\n|" => "Totals:\n\n",
        "| Name | Qty |" => "| Name | Qty |\n| --- | --- |\n",
        "| Name | Qty |\n|--" => "| Name | Qty |\n| --- | --- |\n",
        "| Name | Qty |\n| --- | --- |\n| Apple | 3" => "| Name | Qty |\n| --- | --- |\n| Apple | 3",
        "| Name | Qty |\n| --- | --- |\n| Apple | 3 |\n|" => "| Name | Qty |\n| --- | --- |\n| Apple | 3 |\n",
        # Only the last block is read.
        "```ruby\nputs 1\n```\n\nAfter **th" => "```ruby\nputs 1\n```\n\nAfter **th**",
        "An *open mark\n\nand a new block" => "An *open mark\n\nand a new block",
        # A fence of another kind inside a fence does not close it.
        "```\n~~~\n```\n\nAfter **th" => "```\n~~~\n```\n\nAfter **th**",
        # Marks at their edges: a second opener, a closer before a letter,
        # an underscore inside a word, a run of three.
        "*one *two" => "*one *two**",
        "*a*b and *c" => "*a*b and *c*",
        "_soon" => "_soon_",
        "_a snake_case" => "_a snake_case_",
        "wild*card" => "wild*card*",
        "***both" => "***both***",
        # Half a mark at the end is taken out, through trailing space too,
        # and the mark still open is closed whole.
        "Here is ** " => "Here is  ",
        "word**" => "word",
        "Text\n**" => "Text\n",
        "Text\n** " => "Text\n ",
        "**bold *" => "**bold** ",
        "**a _b*" => "**a _b_**",
        "~~a b*" => "~~a b~~",
        "Ships ~~today~ " => "Ships ~~today~~ ",
        "~~gone ~" => "~~gone~~ ",
        # A tilde that cannot be half of the closing mark is text.
        "~~about 5~10" => "~~about 5~10~~",
        "~~a *b~" => "~~a *b~*~~",
        # A mark whose every follower is taken out goes with them.
        "Ships **_" => "Ships ",
        "Ships **_`" => "Ships ",
        "Here is **`" => "Here is ",
        "Here is **` " => "Here is  ",
        "Use ` " => "Use  ",
        # Labels and links at their edges.
        "See [the docs] " => "See the docs ",
        "Ships in two days [1 " => "Ships in two days ",
        "See [the docs and [1" => "See the docs and ",
        # The last bracket left open goes first, so a citation's mark before it is still read as one.
        "Ships [1[" => "Ships ",
        "Use `x` and see [the do" => "Use `x` and see the do",
        "[what a day!" => "what a day!",
        "See [docs (new)](https://exam" => "See docs (new)",
        "See [plan b](https://exam" => "See plan b",
        "[the docs](https://example.com/wow!" => "the docs",
        # A header row that ends its line, and a delimiter row half written.
        "| Name | Qty |\n" => "| Name | Qty |\n| --- | --- |\n",
        "| Name | Qty |\n| --- | :" => "| Name | Qty |\n| --- | --- |\n"
      }.freeze

      UNTOUCHED = [
        "Ships **tomorrow**",
        "See [the docs](https://example.com)",
        "snake_case_name and more",
        "5 * 3 = 15",
        "a [b] c",
        "Ships in two days [1]",
        "Ships [12] and refunds [3]",
        "`items[0` is code",
        "Call items[0](see below and more",
        "* a bullet",
        "a \\*literal",
        "x `code` and more",
        "Text\n\n***\n",
        "Done.\n\n",
        "",
        # Inside an open fence nothing is closed: a parser reads it to the end.
        "Before\n\n```ruby\nputs **x",
        "~~~\nan `open span",
        "```\nfirst line\nputs **x",
        # Only a fence of the same kind, at least as long and alone on its line, closes one.
        "```\n```ruby\nputs **x",
        "```\n~~~\nputs **x",
        "````\n```\nputs **x",
        # Prose that only looks like a label, a link or a mark.
        "a stray bracket]",
        "a stray](https://exam",
        "an \\[escaped bracket",
        "the `items[0` call is code",
        "Call items(0",
        "a [b] call(x",
        "See [the docs](https://example.com/a*) now",
        "a ****b",
        "an _emphasized_ word",
        "about 5~10 minutes",
        "about ~",
        "about 5~",
        "Text\n***",
        # Two rows of pipes that are a whole table, or no table at all.
        "| Name | Qty |\n|:--|--:|",
        "| Name | Qty |\n| :-- | --: |",
        "| Name | Qty |\n| Apple | 3"
      ].freeze

      def test_what_a_stream_left_open_is_closed
        CASES.each do |written, shown|
          assert_equal shown, close(written), "for #{written.inspect}"
        end
      end

      def test_finished_text_is_returned_as_it_is
        UNTOUCHED.each do |text|
          assert_equal text, close(text), "for #{text.inspect}"
        end
      end

      def test_nil_is_an_empty_reply
        assert_equal "", MarkdownTail.close(nil)
      end

      def test_closing_twice_changes_nothing_more
        CASES.each_value do |shown|
          assert_equal shown, close(shown), "for #{shown.inspect}"
        end
      end

      private

      # The closer runs on every chunk of a stream, so it has to end: a scan
      # that stops moving forward fails here in two seconds, not never.
      def close(text)
        Timeout.timeout(2) { MarkdownTail.close(text) }
      end
    end
  end
end
