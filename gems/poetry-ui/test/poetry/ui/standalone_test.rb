# frozen_string_literal: true

require "test_helper"
require "open3"
require "json"

module Poetry
  module Ui
    # poetry-ui in a process that reads and never renders (poetry/core/standalone):
    # the entry file loads with no engine and none of the framework, and what
    # the boot-free surfaces read of this gem is all there.
    class StandaloneTest < Minitest::Test
      def test_the_gem_loads_standing_alone_and_answers_what_the_boot_free_surfaces_ask
        script = <<~SCRIPT
          require "bundler/setup"
          require "json"
          require "poetry/core/standalone"
          require "poetry/ui"
          helpers = Poetry::Ui.helper_names
          skill = Poetry::Ui.agent_skills.fetch("poetry").call
          recipes = Poetry::Ui.recipe_items.summaries
          heavy = $LOADED_FEATURES.grep(%r{/(view_component|railties|actionpack|activemodel|tailwind_merge)-})
          puts JSON.generate(
            "helpers" => helpers, "skill" => skill.keys.first,
            "recipes" => recipes.size, "tiers" => Poetry::Ui::CheckCatalog.tiers.size, "heavy" => heavy,
            "engine" => defined?(Poetry::Ui::Engine) ? true : false, "rails" => defined?(Rails) ? true : false
          )
        SCRIPT
        gemfile = ENV.fetch("BUNDLE_GEMFILE", Poetry::Ui.root.join("Gemfile").to_s)
        out, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => gemfile },
                                          "ruby", "-e", script, chdir: Poetry::Ui.root.to_s)

        assert_predicate status, :success?, err
        alone = JSON.parse(out)

        assert_empty alone.fetch("heavy"), "poetry-ui loaded part of the framework standing alone"
        assert_equal [false, false], alone.values_at("engine", "rails")
        # Outside an app the helper module's file cannot load (it names
        # component classes), so the names are read from its source, as
        # they were before the gem could load standing alone; the ones a
        # method defines at load are the registry's to add.
        assert_includes alone.fetch("helpers"), "poetry_button"
        assert_operator alone.fetch("helpers").size, :>, 100
        assert_equal "SKILL.md", alone.fetch("skill")
        assert_equal [Poetry::Ui.recipe_items.summaries.size, 1], alone.values_at("recipes", "tiers")
      end

      def test_in_an_app_the_engine_is_loaded_as_it_was
        assert_equal "Poetry::Ui::Engine", Poetry::Ui::Engine.name
        refute_predicate Poetry::Core, :standalone?
      end
    end
  end
end
