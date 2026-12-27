# frozen_string_literal: true

require "test_helper"

# Words only a screen reader hears, set against the text they add to. The
# span that holds them is out of flow. Inside a flex row (a button, a link
# with an icon) with the text before it ending in no space, the line break
# after the span becomes an item of the row: it draws nothing and takes a
# gap, so a button's label sits off centre and a link is wider than its
# words. A space before the span is the end of the text's own line and
# takes no room.
class HiddenWordsTest < Minitest::Test
  # A character of text, or the end of an output tag, straight against a
  # span of hidden words.
  AGAINST_TEXT = /(?:[^\s>]|<%=[^%]*%>)<span class="sr-only">/

  def test_a_space_parts_hidden_words_from_the_text_before_them
    against = TemplateTree.each.flat_map do |category, relative|
      TemplateTree.read(category, relative).scan(AGAINST_TEXT).map { |found| "#{category}/#{relative}: #{found}" }
    end

    assert_empty against
  end

  def test_the_billing_links_name_what_they_open
    source = TemplateTree.read("billing", "billing/_charges.html.erb")

    %w[invoice receipt].each do |kind|
      assert_includes source, %(<%= t(".view") %> <span class="sr-only"><%= t(".#{kind}") %></span>)
    end
  end
end
