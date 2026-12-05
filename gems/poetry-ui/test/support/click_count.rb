# frozen_string_literal: true

require "capybara"

# What a session with no browser was asked to click, each by its slot (or
# its tag): a tester's press is seen, and so is a tester that presses
# nothing because the component is already as asked.
module ClickCount
  # @return [Array<String>] the clicks so far, oldest first
  def self.clicks = (@clicks ||= [])

  # Notes the click, then makes it.
  def click(*, **)
    ClickCount.clicks << (self["data-slot"] || tag_name)
    super
  end
end
Capybara::RackTest::Node.prepend(ClickCount)
