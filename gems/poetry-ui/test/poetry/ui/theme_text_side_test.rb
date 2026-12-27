# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # Which side a part's words start from, held per theme. Six rules named
    # the left: an accordion's trigger, the headers of a dialog and of a
    # drawer, an item's description, a marker and a select's value. Where
    # text runs right to left each of them kept its words on the left, the
    # far side, while the parts around it followed the direction (the
    # table's head was the seventh: theme_table_rules_test.rb).
    #
    # The pictures are drawn left to right and never saw it, and the
    # transcription-fidelity gate records a difference from the source
    # without knowing what it is for. `rake test:testers` reads the sides
    # in a browser, in the theme the previews are built with.
    class ThemeTextSideTest < ActiveSupport::TestCase
      THEMES = Dir[File.expand_path("../../../themes/*.css", __dir__)]

      # The parts, and the token each starts its words with in every theme.
      # A dialog's header says a side in two themes only; the rest leave it
      # to the page, which is the direction's side already.
      PARTS = {
        ".cn-accordion-trigger" => "text-start", ".cn-drawer-header" => "md:text-start",
        ".cn-item-description" => "text-start", ".cn-marker" => "text-start", ".cn-select-value" => "text-start"
      }.freeze

      # Three more, whose rules place words in the eight ported themes. The
      # default theme leaves them to the page, or to the part's own class.
      PORTED = {
        ".cn-alert" => "text-start", ".cn-field-description" => "text-start", ".cn-sidebar-menu-button" => "text-start"
      }.freeze
      DIALOG_HEADERS = { "default" => "sm:text-start", "lyra" => "text-start" }.freeze

      def rule(css, selector)
        body = css[/^#{Regexp.escape(selector)} \{\n  @apply ([^\n]*);\n\}/, 1] or flunk "#{selector} missing"
        body.split
      end

      test "the theme roster is present" do
        assert_equal 9, THEMES.size
      end

      THEMES.each do |path|
        theme = File.basename(path, ".css")

        parts = PARTS.merge(theme == "default" ? {} : PORTED, ".cn-dialog-header" => DIALOG_HEADERS[theme])
        parts.compact.each do |selector, token|
          test "#{theme}: a #{selector} starts its words on the side text starts from" do
            assert_includes rule(File.read(path), selector), token
          end
        end
      end
    end
  end
end
