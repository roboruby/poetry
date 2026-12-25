# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # What a menu row in focus is drawn in, held per theme and per family.
    # The accessibility walk reads pages at rest and never sees a row in
    # focus, and the transcription-fidelity gate records a difference from
    # the source without knowing what it is for. Both facts were measured
    # in Chrome against the fill a row in focus wears, the translucent
    # panel's neutral tint and, in a submenu, the theme's own:
    #
    # 1. A destructive row's red. The token on that fill is 3.84:1 in light
    #    mode (3.99:1 on a submenu's destructive tint), so the row in focus
    #    takes the library's darkened red there and the token again in
    #    dark mode, where the token holds.
    # 2. The shortcut hint. Muted, it is 3.99:1 on that fill in light mode,
    #    so under a row in focus it takes the row's focus colour, whatever
    #    kind of row it sits in: an item, a checkbox item, a radio item.
    class ThemeMenuRulesTest < ActiveSupport::TestCase
      THEMES = Dir[File.expand_path("../../../themes/*.css", __dir__)]
      FAMILIES = %w[dropdown-menu context-menu menubar].freeze
      CHECKED_ROWS = %w[checkbox-item radio-item].freeze
      DARKENED = "data-[variant=destructive]:focus:text-[oklch(from_var(--destructive)_calc(l*0.85)_c_h)]"
      TOKEN = "data-[variant=destructive]:focus:text-destructive"

      def rule(css, selector)
        body = css[/^#{Regexp.escape(selector)} \{\n  @apply ([^\n]*);\n\}/, 1] or flunk "#{selector} missing"
        body.split
      end

      test "the theme roster is present" do
        assert_equal 9, THEMES.size
      end

      THEMES.each do |path|
        theme = File.basename(path, ".css")

        FAMILIES.each do |family|
          test "#{theme}: a destructive .cn-#{family}-item in focus is the darkened red in light mode alone" do
            item = rule(File.read(path), ".cn-#{family}-item")

            assert_includes item, DARKENED, "#{theme}: the token alone is 3.84:1 on the fill of a row in focus"
            assert_includes item, "dark:#{TOKEN}", "#{theme}: dark mode keeps the token, which holds there"
            refute_includes item, TOKEN, "#{theme}: the token in both modes is the rule this replaced"
            assert_includes item, "data-[variant=destructive]:text-destructive",
                            "#{theme}: at rest the row keeps the token"
          end

          test "#{theme}: a .cn-#{family}-shortcut takes the focus colour of every kind of row" do
            css = File.read(path)
            shortcut = rule(css, ".cn-#{family}-shortcut")
            under_any_row = shortcut.include?("[:focus>&]:text-accent-foreground")
            item = rule(css, ".cn-#{family}-item")

            assert under_any_row || shortcut.include?("group-focus/#{family}-item:text-accent-foreground") ||
                   item.include?("focus:**:text-accent-foreground"),
                   "#{theme}: the hint of an item in focus stays muted, 3.99:1 on the row's fill"
            CHECKED_ROWS.each do |row|
              assert under_any_row || rule(css, ".cn-#{family}-#{row}").include?("focus:**:text-accent-foreground"),
                     "#{theme}: the hint of a #{row.tr("-", " ")} in focus stays muted, 3.99:1 on the row's fill"
            end
          end
        end
      end
    end
  end
end
