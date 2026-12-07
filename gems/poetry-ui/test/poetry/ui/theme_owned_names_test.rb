# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The override audit's ownership set: gem dictionaries plus the
    # installed fragment; a host kit's classes are never in it.
    class ThemeOwnedNamesTest < ActiveSupport::TestCase
      test "the theme-owned set holds the gem dictionaries and the fragment's own names, not a host kit's" do
        Rails.application.eager_load!
        owned = Poetry::Ui.theme_owned_names(theme_css: Poetry::Ui.root.join("themes/default.css").read)

        assert_includes owned, "cn-button"
        assert_includes owned, "cn-alert-title"
        assert_includes owned, "cn-font-heading", "a consumer utility the fragment defines on purpose"
        refute_includes owned, "cn-acme-pill"
        scan = Poetry::Core::CSS::OverrideScan.new(
          sources: { "app/assets/kit.css" => ".cn-acme-pill { color: red; } .cn-button { color: red; }" },
          declarations: [], owned: owned
        )

        assert_equal [["app/assets/kit.css", ["cn-button"]]], scan.undeclared
        assert_equal owned.uniq.sort, owned, "a name both sets hold is listed once"
      end

      # The gem's dictionaries own their names whatever the fragment holds:
      # a fragment that misses one is what the coverage gate is there to
      # find. A style class with no name (made at run time) is passed over.
      test "the gem dictionaries own their names under a fragment that holds none" do
        Rails.application.eager_load!
        nameless = Class.new(Poetry::Core::Style)
        owned = Poetry::Ui.theme_owned_names(theme_css: "")

        assert_includes owned, "cn-button"
        assert_includes owned, "cn-alert-title"
        assert_nil nameless.name
      end
    end
  end
end
