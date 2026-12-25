# frozen_string_literal: true

# Markup recorded before an option existed, held against what the
# component renders now for a caller who passes none of the options added
# since: the promise that such a caller gets the markup they had, byte for
# byte. The files under test/fixtures/markup were written by Rails' own
# template engine, with the ids a fixed seed gives. Another engine (the
# suite runs under several) spaces every template its own way, before a
# change as after it, so there the two are compared with their whitespace
# run together.
module RecordedMarkup
  FIXTURES = Poetry::Ui.root.join("test/fixtures/markup")

  # Fails unless the markup is the recorded one.
  #
  # @param name [String] the fixture, as a path under test/fixtures/markup without its extension
  # @param html [String] what rendered
  def assert_markup_recorded(name, html)
    recorded = FIXTURES.join("#{name}.html").read
    return assert_equal(recorded, html) if rails_own_engine?

    assert_equal spaced_once(recorded), spaced_once(html)
  end

  # Whether templates are compiled by the engine the fixtures were written under.
  def rails_own_engine?
    handler = ActionView::Template.handler_for_extension(:erb)
    handler.instance_of?(ActionView::Template::Handlers::ERB) &&
      ActionView::Template::Handlers::ERB.erb_implementation.name.end_with?("::Erubi")
  end

  # Markup with each run of whitespace as one space, and none between two tags.
  def spaced_once(markup) = markup.gsub(/\s+/, " ").gsub("> <", "><").strip
end
