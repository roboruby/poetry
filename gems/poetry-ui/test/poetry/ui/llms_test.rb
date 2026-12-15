# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # llms.txt / llms-full.txt: generated from the registry, served by the
    # engine ("llms.txt is served" is the contract).
    class LlmsTest < ActionDispatch::IntegrationTest
      def test_llms_txt_is_served_with_the_component_index
        get "/llms.txt"

        assert_response :success
        assert_includes response.body, "# Poetry for Rails"
        assert_includes response.body, "- button: `poetry_button`"
        assert_includes response.body, "default|destructive|outline|secondary|ghost|link"
      end

      def test_llms_full_txt_carries_contracts_and_agent_rules
        get "/llms-full.txt"

        assert_response :success
        assert_includes response.body, "## button (`poetry_button`)"
        assert_includes response.body, "- `variant:` (symbol) - one of default|destructive|outline|secondary|ghost|link"
        assert_includes response.body, "- RULE: Use poetry_button - never a raw <button> with hand-written Tailwind."
        assert_includes response.body, "## icon (`poetry_icon`)"
      end

      # A chart's entry as poetry-charts' committed registry holds it.
      AREA_CHART = { "class_name" => "Poetry::Charts::AreaChart::Component", "helper" => "poetry_area_chart",
                     "description" => "An area chart for volume over a continuous axis.",
                     "styles" => [], "options" => [], "slots" => [] }.freeze

      # Registry.roots for the block: this gem's, one more published
      # registry in a folder, and the app's.
      def with_another_registry
        roots = Poetry::Core::Registry.method(:roots)
        Dir.mktmpdir do |dir|
          other = Pathname(dir)
          other.join("config").mkpath
          other.join(Poetry::Core::Registry::RELATIVE_PATH)
               .write(YAML.dump({ "components" => { "poetry/charts/area_chart" => AREA_CHART.dup } }))
          Poetry::Core::Registry.define_singleton_method(:roots) { [Poetry::Ui.root, other, Rails.root] }
          yield
        end
      ensure
        Poetry::Core::Registry.define_singleton_method(:roots, roots)
      end

      # The catalog is every registry the host publishes, as the AGENTS.md
      # section counts them: poetry-charts', poetry-motion's and
      # poetry-island's components follow this gem's. This bundle holds
      # poetry-ui alone, so a registry in a folder stands in for theirs.
      def test_the_catalog_lists_every_registry_the_host_publishes
        with_another_registry do
          get "/llms.txt"
          index = response.body

          get "/llms-full.txt"
          full = response.body

          assert_includes index, "- area_chart: `poetry_area_chart` - An area chart for volume over a continuous axis."
          assert_operator index.index("- button: "), :<, index.index("- area_chart: "), "after this gem's"
          assert_includes full, "## area_chart (`poetry_area_chart`)"
        end
        get "/llms.txt"

        refute_includes response.body, "area_chart"
      end

      def test_llms_full_txt_carries_the_stimulus_wiring_surface
        get "/llms-full.txt"

        # Phase 5 element-level projection: an agent wiring by hand sees
        # WHICH element carries which controller, values, actions (with
        # their events), and targets - not just the controllers' API.
        assert_includes response.body, "- WIRING root: `poetry--core--dialog` registers; values dismissible"
        assert_includes response.body,
                        "- WIRING content: `poetry--core--dialog` actions close on cancel, " \
                        "backdropClose on click; targets dialog"
        assert_includes response.body, "- WIRING trigger: `poetry--core--dialog` actions open"
        # The command palette dialog helper is addressed by its full path,
        # not the last-segment poetry_dialog (which collides).
        assert_includes response.body, "## command_dialog (`poetry_command_dialog`)"
      end
    end
  end
end
