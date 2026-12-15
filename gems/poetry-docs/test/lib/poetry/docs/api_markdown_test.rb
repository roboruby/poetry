require "test_helper"

# The /api pages' docstring renderer (Poetry::Docs::ApiMarkdown): the
# narrow subset the docstrings use - paragraphs, "- " lists, fenced code,
# `code` spans and **bold** - each escaped before it is marked up.
class ApiMarkdownTest < ActiveSupport::TestCase
  Markdown = Poetry::Docs::ApiMarkdown
  LIST = "<ul class=\"list-disc pl-5 flex flex-col gap-1\">".freeze
  PRE = "<pre class=\"rounded-md border bg-muted/50 p-3 font-mono text-xs overflow-x-auto\"><code>".freeze
  CODE = "<code class=\"font-mono text-[0.8em] text-foreground\">".freeze

  test "no text renders as nothing, marked safe" do
    assert_equal [ "", "", "" ], [ Markdown.render(nil), Markdown.render(""), Markdown.render(" \n") ]
    assert_predicate Markdown.render(nil), :html_safe?
  end

  test "lines join into a paragraph, and an empty line starts the next" do
    rendered = Markdown.render("One\n  two\n\nThree")

    assert_equal "<p>One two</p>\n<p>Three</p>", rendered
    assert_predicate rendered, :html_safe?
  end

  test "a list ends the paragraph before it, and a line of prose ends the list" do
    assert_equal "<p>Intro</p>\n#{LIST}<li>a</li><li>indented</li></ul>\n<p>After</p>", Markdown.render("Intro\n- a\n  - indented\nAfter")
  end

  test "an empty line ends a list, so the next item starts another" do
    assert_equal "#{LIST}<li>a</li></ul>\n#{LIST}<li>b</li></ul>", Markdown.render("- a\n\n- b")
  end

  test "a fence ends the paragraph before it and keeps its lines as written, escaped, to its closing fence however indented" do
    assert_equal "<p>Text</p>\n#{PRE}code &lt;b&gt;\n  more</code></pre>\n<p>After</p>",
                 Markdown.render("Text\n```ruby\ncode <b>\n  more\n  ```\nAfter")
  end

  test "a fence may open indented" do
    assert_equal "#{PRE}  kept</code></pre>", Markdown.render("  ```\n  kept\n```")
  end

  test "lines indented after an empty line are code, kept as written less their shared indent" do
    rendered = Markdown.render("Wire it:\n\n  <%= poetry_dialog do |dialog| %>\n    <% dialog.with_title { \"Hi\" } %>\n  <% end %>\n\nAfter")

    assert_equal "<p>Wire it:</p>\n#{PRE}&lt;%= poetry_dialog do |dialog| %&gt;\n  &lt;% dialog.with_title { &quot;Hi&quot; } %&gt;\n" \
                 "&lt;% end %&gt;</code></pre>\n<p>After</p>", rendered
  end

  test "an indented block runs on through empty lines while the next line stays indented" do
    assert_equal "#{PRE}class Post\n\n  def x; end</code></pre>\n<p>Done</p>",
                 Markdown.render("  class Post\n\n    def x; end\n\nDone")
  end

  test "an indented block ends at the first line back at the margin, and the prose after it reads as before" do
    assert_equal "#{PRE}code</code></pre>\n<p>After</p>\n<p>More</p>", Markdown.render("  code\n\nAfter\n\nMore")
  end

  test "an indented block the text ends in is code too" do
    assert_equal "<p>Run:</p>\n#{PRE}bin/rails poetry:check</code></pre>", Markdown.render("Run:\n\n  bin/rails poetry:check\n\n")
  end

  test "an indented line inside a paragraph or a list item stays prose" do
    assert_equal "<p>One two</p>", Markdown.render("One\n  two")
    assert_equal "#{LIST}<li>a</li></ul>", Markdown.render("\n  - a")
  end

  test "a fence ends the list before it, and one left open runs to the end" do
    assert_equal "#{LIST}<li>a</li></ul>\n#{PRE}left open</code></pre>", Markdown.render("- a\n```\nleft open")
  end

  test "code spans and bold are marked up after the text is escaped" do
    assert_equal "Use #{CODE}x &lt; y</code> and <strong>bold</strong> &amp; &lt;i&gt;", Markdown.inline("Use `x < y` and **bold** & <i>")
    assert_equal "<p>#{CODE}a</code> then #{CODE}b</code></p>", Markdown.render("`a` then `b`")
  end
end
