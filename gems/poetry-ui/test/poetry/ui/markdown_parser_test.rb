# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The parser seam: which gem writes the HTML, how a host names another,
    # and what is rendered when there is none.
    class MarkdownParserTest < Minitest::Test
      def teardown
        MarkdownParser.parser = nil
        MarkdownParser.renderer = nil
      end

      def test_commonmarker_is_preferred_when_the_host_bundles_both
        assert_equal :commonmarker, MarkdownParser.parser
        assert_predicate MarkdownParser, :available?
      end

      def test_a_host_can_name_the_parser_or_ask_for_the_plain_rendering
        MarkdownParser.parser = :redcarpet

        assert_equal :redcarpet, MarkdownParser.parser

        MarkdownParser.parser = false

        assert_nil MarkdownParser.parser
        refute_predicate MarkdownParser, :available?
        assert_equal "<p>**plain**</p>\n", MarkdownParser.to_html("**plain**")

        MarkdownParser.parser = nil

        assert_equal :commonmarker, MarkdownParser.parser
      end

      def test_a_parser_it_does_not_know_is_refused
        error = assert_raises(ArgumentError) { MarkdownParser.parser = :kramdown }

        assert_equal "unknown Markdown parser :kramdown", error.message
      end

      # A host that bundles neither gem gets the plain rendering, and
      # cannot name a gem it does not have.
      def test_without_either_gem_the_text_renders_plain
        without_gems do
          MarkdownParser.parser = nil

          assert_nil MarkdownParser.parser
          refute_predicate MarkdownParser, :available?
          assert_equal "<p>**plain**</p>\n", MarkdownParser.to_html("**plain**")
          error = assert_raises(LoadError) { MarkdownParser.parser = :redcarpet }
          assert_equal "redcarpet is not in the bundle", error.message
        end
      end

      # Commonmarker before 1.0 names its module CommonMarker and renders
      # through other methods: it is passed over for the next gem.
      def test_a_commonmarker_before_1_0_is_passed_over
        require "commonmarker"
        without_constant(:Commonmarker) do
          MarkdownParser.parser = nil

          assert_equal :redcarpet, MarkdownParser.parser
          assert_raises(LoadError) { MarkdownParser.parser = :commonmarker }

          Object.const_set(:Commonmarker, Module.new)
          MarkdownParser.parser = nil

          assert_equal :redcarpet, MarkdownParser.parser, "a Commonmarker that cannot write HTML is passed over"
          Object.send(:remove_const, :Commonmarker)
        end
      end

      # Commonmarker is run safe: it writes no script address. Redcarpet
      # does; the Markdown component rebuilds every link through Addresses,
      # which keeps neither (its own tests hold that for both gems).
      def test_commonmarker_writes_no_script_address
        refute_includes MarkdownParser.to_html("[x](javascript:alert(1))", with: :commonmarker), "javascript:"
      end

      # What is rendered is a string, whatever it was given as.
      def test_a_hosts_renderer_and_the_plain_rendering_are_handed_a_string
        MarkdownParser.renderer = ->(text) { text.class.name }

        assert_equal "String", MarkdownParser.to_html(nil)
        assert_equal "", MarkdownParser.to_html(nil, with: false)
      end

      def test_a_hosts_renderer_takes_the_place_of_the_gems
        MarkdownParser.renderer = ->(text) { "<p>#{text.upcase}</p>" }

        assert_equal :custom, MarkdownParser.parser
        assert_equal "<p>HELLO</p>", MarkdownParser.to_html("hello")
      end

      def test_each_gem_writes_the_same_marks
        %i[commonmarker redcarpet].each do |gem_name|
          html = MarkdownParser.to_html("A **bold** word and `code`.\n\n```ruby\nputs 1\n```\n", with: gem_name)

          assert_includes html, "<strong>bold</strong>", gem_name
          assert_includes html, "<code>code</code>", gem_name
          assert_match(%r{<pre[^>]*><code[^>]*>puts 1\n</code></pre>}, html, gem_name)
        end
      end

      def test_raw_html_is_escaped_by_either_gem
        %i[commonmarker redcarpet].each do |gem_name|
          html = MarkdownParser.to_html("Use the <div> tag.\n\n<script>alert(1)</script>\n", with: gem_name)

          refute_includes html, "<script>", gem_name
          refute_includes html, "<div>", gem_name
          assert_includes html, "&lt;div&gt;", gem_name
        end
      end

      def test_hard_breaks_reach_either_gem
        %i[commonmarker redcarpet].each do |gem_name|
          refute_includes MarkdownParser.to_html("one\ntwo", with: gem_name), "<br", gem_name
          assert_includes MarkdownParser.to_html("one\ntwo", hard_breaks: true, with: gem_name), "<br", gem_name
        end
      end

      def test_the_plain_rendering_keeps_paragraphs_line_breaks_and_fenced_code
        html = MarkdownParser.plain("One <b>line</b>\nand another\n\n```ruby\nputs 1 < 2\n```\n\n~~~\nstill open")

        assert_equal "<p>One &lt;b&gt;line&lt;/b&gt;<br>\nand another</p>\n" \
                     "<pre><code class=\"language-ruby\">puts 1 &lt; 2</code></pre>\n" \
                     "<pre><code>still open</code></pre>\n", html
      end

      # A fence closes only on a line of its own marks: a fence of the
      # other kind, or one that names a language, is a line of the code.
      def test_a_fence_closes_only_on_its_own_marks_alone_on_a_line
        assert_equal "<pre><code>~~~\n```ruby</code></pre>\n<p>after</p>\n",
                     MarkdownParser.plain("```\n~~~\n```ruby\n```\nafter")
      end

      def test_a_fence_ends_the_paragraph_before_it_and_a_line_of_spaces_ends_one
        assert_equal "<p>before</p>\n<pre><code>x</code></pre>\n<p>one</p>\n<p>two</p>\n",
                     MarkdownParser.plain("before\n```\nx\n```\none\n   \ntwo")
      end

      private

      # A bundle with neither gem: each require the seam makes fails.
      def without_gems
        MarkdownParser.define_singleton_method(:require) { |name| raise LoadError, "cannot load such file -- #{name}" }
        yield
      ensure
        MarkdownParser.singleton_class.send(:remove_method, :require)
      end

      # A constant hidden for the block, as if its gem had never defined it.
      def without_constant(name)
        saved = Object.send(:remove_const, name)
        yield
      ensure
        Object.const_set(name, saved) if saved
      end
    end
  end
end
