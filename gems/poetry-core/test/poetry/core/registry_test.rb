# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Poetry
  module Core
    class RegistryTest < Minitest::Test
      # The requires_content shape: one declaration drives the
      # runtime raise AND the registry's static contract.
      module ContentProbe
        class Component < Poetry::Core::Component
          requires_content "the probe body"

          def call
            content_tag(:span, content)
          end
        end
      end

      # A probe with a known problem: the troubleshooting fact.
      module TroubleProbe
        class Component < Poetry::Core::Component
          troubleshoot "The probe renders nothing.", "Give it `content`."

          def call
            content_tag(:span, content)
          end
        end
      end

      # A styled probe with a sidecar dictionary: the introspected-surface
      # fields (styles, bem_block, capsule) need a component that carries
      # them.
      module StyleProbe
        class Component < Poetry::Core::Component
          style :tone, default: :sky, required: true, variants: %i[sky rose]
          part "swatch", "The probe's one part"

          def call
            content_tag(:span, content, class: css)
          end
        end

        class Style < Poetry::Core::Style
          base "inline-flex"
          variant :tone, sky: "bg-sky-100", rose: "bg-rose-100"
        end
      end

      # `helper :name` lands in the entry; a gem entry carries the
      # convention, so no consumer guesses.
      module HelperProbe
        class Component < Poetry::Core::Component
          helper :probe_thing

          def call
            content_tag(:span, content)
          end
        end
      end

      def test_internal_marker_round_trips_and_keeps_the_root_out_of_the_consumer_roots
        Dir.mktmpdir do |dir|
          Registry.new(components: [ContentProbe::Component], source_root: dir, internal: true).generate!

          assert Registry.committed(dir).internal
          refute Registry.published_at?(dir)
          Registry.new(components: [ContentProbe::Component], source_root: dir).generate!

          assert Registry.published_at?(dir)
          refute Registry.committed(dir).internal
        end
      end

      def test_merged_unions_roots_and_resolves_block_templates_to_absolute_paths
        Dir.mktmpdir do |one|
          Dir.mktmpdir do |two|
            Registry.new(components: [ContentProbe::Component], source_root: one, helper_args: { "poetry_a" => 1 },
                         blocks: { "b" => { "title" => "B", "template" => "blocks/b.html.erb", "components" => [] } })
                    .generate!
            Registry.new(components: [HelperProbe::Component], source_root: two, helper_args: { "poetry_b" => 0 })
                    .generate!
            merged = Registry.merged([one, two], source_root: two)

            assert_includes merged.entries.keys, ContentProbe::Component.component_path
            assert_includes merged.entries.keys, HelperProbe::Component.component_path
            assert_equal({ "poetry_a" => 1, "poetry_b" => 0 }, merged.helper_args)
            assert_equal File.join(one, "blocks/b.html.erb"), merged.blocks.dig("b", "template")
            assert_equal Pathname.new(two), merged.source_root
          end
        end
      end

      def test_roots_and_gem_roots_skip_internal_registries
        # poetry-core's own registry is a gate artifact (internal: true).
        assert_predicate Pathname.new(Poetry::Core.root).join(Registry::RELATIVE_PATH), :exist?
        refute_includes Registry.roots.map(&:to_s), Poetry::Core.root.to_s
        refute_includes Registry.gem_roots.map(&:to_s), Poetry::Core.root.to_s
        assert_kind_of Array, Registry.gem_roots(app_root: Dir.pwd)
      end

      def test_helper_for_never_invents_a_helper_for_an_app_entry
        assert_equal "poetry_data_table_row", Registry.helper_for("poetry/ui/data_table/row")
        assert_equal "demo_badge", Registry.helper_for("demo/badge", "helper" => "demo_badge")
        assert_nil Registry.helper_for("demo/pill", "class_name" => "Demo::Pill::Component")
      end

      # The file is parsed once for each state of it, and no reader can
      # change what the next one reads.
      def test_every_reader_of_a_registry_file_gets_its_own_copy_of_the_file_as_it_is_now
        Dir.mktmpdir do |root|
          path = Pathname.new(root).join(Registry::RELATIVE_PATH)
          path.dirname.mkpath
          path.write("components:\n  demo/badge:\n    helper: badge\ninternals:\n- Demo::Hidden\n")
          first = Registry.read_file(root)
          first["components"]["demo/badge"]["helper"] = "changed by a reader"
          first["components"]["demo/extra"] = {}

          assert_equal({ "demo/badge" => { "helper" => "badge" } }, Registry.read_file(root)["components"])
          assert Registry.published_at?(root)
          assert_equal ["Demo::Hidden"], Registry.merged([root]).internals
          path.write("components:\n  demo/badge:\n    helper: pill\ninternal: true\n")

          assert_equal "pill", Registry.read_file(root).dig("components", "demo/badge", "helper")
          refute Registry.published_at?(root), "the file as it is now marks itself internal"
          path.delete

          assert_nil Registry.read_file(root)
          refute Registry.invalid_at?(root)
        end
      end

      def test_read_file_answers_nil_for_anything_that_is_not_a_registry
        Dir.mktmpdir do |root|
          path = Pathname.new(root).join(Registry::RELATIVE_PATH)
          path.dirname.mkpath

          refute Registry.invalid_at?(root), "no file is not invalid"
          shapes = { "empty" => "", "bad yaml" => "components: [\n", "nil components" => "components:\n",
                     "wrong shape" => "components: [a, b]\n", "nil entry" => "components:\n  demo/badge:\n" }
          shapes.each do |label, text|
            path.write(text)

            assert_nil Registry.read_file(root), label
            assert Registry.invalid_at?(root), "#{label}: invalid"
            refute Registry.published_at?(root), label
            refute_includes Registry.gem_roots(app_root: root).map(&:to_s), root, label
          end
          path.write("components:\n  demo/badge:\n    class_name: Demo::Badge::Component\n")

          assert_equal ["demo/badge"], Registry.read_file(root)["components"].keys
          assert Registry.published_at?(root)
          path.write("nope")
          error = assert_raises(Poetry::Core::Error) { Registry.committed(root) }
          assert_match(/not a poetry registry/, error.message)
        end
      end

      def test_a_declared_helper_is_the_entry_s_helper_key
        entries = Registry.new(components: [HelperProbe::Component, ContentProbe::Component]).entries

        assert_equal "probe_thing", entries.fetch(HelperProbe::Component.component_path)["helper"]
        # A gem-namespace entry carries the convention: every registry names its helpers.
        expected = "poetry_#{ContentProbe::Component.component_path.split("/").drop(2).join("_")}"

        assert_equal expected, entries.fetch(ContentProbe::Component.component_path)["helper"]
      end

      # use_stimulus declarations feed the registry's controllers section
      # directly (the constant scan remains for unmigrated components).
      module DeclaredProbe
        class Component < Poetry::Core::Component
          use_stimulus do
            on :root do
              controller(:accordion) { register }
              controller("host-thing") { register }
            end
          end

          def call
            content_tag(:div, content, **stimulus_attributes_for(:root))
          end
        end
      end

      # tool declarations feed the registry's tools section (the operate
      # surface), MCP Tool-shaped with the resolved dispatch descriptor.
      module ToolProbe
        class Component < Poetry::Core::Component
          use_stimulus do
            on :root do
              controller(:accordion) { register }
            end
          end

          tool :toggle_section, description: "Expand or collapse the section.",
                                params: { value: { type: "string", required: true } },
                                executes: :toggle, mutating: true

          def call
            content_tag(:div, content, **stimulus_attributes_for(:root))
          end
        end
      end

      def registry
        # Explicit component list: descendant discovery inside the test suite
        # would pick up test-defined probe components.
        Registry.new(components: [Poetry::Core::Box::Component, StyleProbe::Component])
      end

      # Defines a probe whose const_source_location is a REAL file with
      # controlled content - the identity derivation scans ancestor
      # sources, so probes defined inline would all share this test
      # file's text (which mentions the funnel).
      def eval_probe(dir, name, code)
        path = File.join(dir, "#{name}.rb")
        File.write(path, code)
        eval(File.read(path), TOPLEVEL_BINDING, path, 1) # rubocop:disable Security/Eval
      end

      def test_entries_are_keyed_by_component_path
        assert_equal %w[poetry/core/box poetry/core/registry_test/style_probe], registry.entries.keys.sort
      end

      def test_controllers_come_from_use_stimulus_declarations
        entry = Registry.new(components: [DeclaredProbe::Component])
                        .entries.fetch("poetry/core/registry_test/declared_probe")
        controllers = entry.fetch("controllers")

        assert_equal(["poetry--core--accordion"], controllers.map { |c| c["identifier"] })
        assert_includes controllers.first["actions"], "toggle"
      end

      def test_tools_come_from_tool_declarations
        entry = Registry.new(components: [ToolProbe::Component])
                        .entries.fetch("poetry/core/registry_test/tool_probe")
        tool = entry.fetch("tools").fetch(0)

        assert_equal "toggle_section", tool["name"]
        assert_equal "poetry--core--accordion#toggle", tool["executes"]
        assert_equal ["value"], tool.dig("inputSchema", "required")
        assert_equal({ "readOnlyHint" => false, "untrustedContentHint" => false, "consequentialHint" => false,
                       "debugging" => false }, tool["annotations"])
        refute registry.entries.fetch("poetry/core/box").key?("tools")
      end

      def test_entry_carries_the_introspected_surface
        entry = registry.entries.fetch("poetry/core/registry_test/style_probe")

        assert_equal "Poetry::Core::RegistryTest::StyleProbe::Component", entry["class_name"]
        assert_equal "poetry-core-registry_test-style_probe", entry["bem_block"]
        tone = entry["styles"].find { |style| style["name"] == "tone" }

        assert_includes tone["variants"], "sky"
        assert_equal "sky", tone["default"]
        assert_equal StyleProbe::Style.capsule, entry["capsule"]
      end

      def test_content_is_true_when_the_class_renders_its_block
        assert registry.entries.fetch("poetry/core/box")["content"], "Box renders its block"
        assert registry.entries.fetch("poetry/core/registry_test/style_probe")["content"]
      end

      def test_content_is_false_when_only_a_nested_class_renders_a_block
        Dir.mktmpdir do |dir|
          eval_probe(dir, "nested_probe", <<~RUBY)
            module ContentNestedProbe
              class Component < Poetry::Core::Component
                class Item < Poetry::Core::Component
                  def call = content_tag(:li, content)
                end

                def call = content_tag(:ul, "fixed")
              end
            end
          RUBY

          entry = Registry.new(components: [::ContentNestedProbe::Component]).entries.values.first

          assert entry.key?("content"), "the fact is always written"
          refute entry["content"], "the nested class's block is its own"
        end
      end

      def test_content_sees_a_sidecar_template
        Dir.mktmpdir do |dir|
          # The template sits where ViewComponent looks: beside the class, named for it.
          File.write(File.join(dir, "component.html.erb"), "<%# the block %>\n<div><%= content %></div>\n")
          eval_probe(dir, "component", <<~RUBY)
            module ContentTemplatedProbe
              class Component < Poetry::Core::Component
              end
            end
          RUBY

          entry = Registry.new(components: [::ContentTemplatedProbe::Component]).entries.values.first

          assert entry["content"], "the sidecar template renders the block"
        end
      end

      def test_content_sees_a_family_module
        Dir.mktmpdir do |dir|
          eval_probe(dir, "family_module", <<~RUBY)
            module ContentFamilyProbe
              module Body
                def body = content? ? content : "empty"
              end
            end
          RUBY
          eval_probe(dir, "family_component", <<~RUBY)
            module ContentFamilyProbe
              class Component < Poetry::Core::Component
                include Body

                def call = content_tag(:div, body)
              end
            end
          RUBY

          entry = Registry.new(components: [::ContentFamilyProbe::Component]).entries.values.first

          assert entry["content"], "the module's body renders the block for its includers"
        end
      end

      def test_content_scan_reads_a_template_call_and_nothing_that_looks_like_one
        scan = Registry::ContentScan

        assert scan.template?("<%= content %>")
        assert scan.template?("<% if content? %>x<% end %>")
        assert scan.template?("<%= element_tag(:div, **root_attributes) do %><%= content %><% end -%>")
        refute scan.template?("<%# <%= content %> %>")
        refute scan.template?("<%= content_for(:x) %><%= item.content %><%= render(content: 1) %>")
        refute scan.template?("<% content = capture { 1 } %><%= content_attributes %>")
      end

      def test_identity_is_false_for_components_that_never_mint
        entry = registry.entries.fetch("poetry/core/box")

        assert entry.key?("identity"), "the derived fact must be emitted, not just absent"
        refute entry["identity"], "Box's family never reaches poetry_instance_id"
      end

      def test_identity_is_absent_when_the_class_source_reaches_the_funnel
        Dir.mktmpdir do |dir|
          eval_probe(dir, "minting_probe", <<~RUBY)
            module IdentityMintingProbe
              class Component < Poetry::Core::Component
                def call
                  content_tag(:div, content, id: poetry_instance_id("probe"))
                end
              end
            end
          RUBY

          entry = Registry.new(components: [::IdentityMintingProbe::Component]).entries.values.first

          refute entry.key?("identity"), "a funnel call in the class's own source = minting"
        end
      end

      def test_identity_sees_family_modules_below_the_base_class
        Dir.mktmpdir do |dir|
          eval_probe(dir, "family_module", <<~RUBY)
            module IdentityFamilyProbe
              module Identity
                def instance_id = (@instance_id ||= poetry_instance_id("fam"))
              end
            end
          RUBY
          eval_probe(dir, "family_component", <<~RUBY)
            module IdentityFamilyProbe
              class Component < Poetry::Core::Component
                include Identity

                def call = content_tag(:div, content)
              end
            end
          RUBY

          entry = Registry.new(components: [::IdentityFamilyProbe::Component]).entries.values.first

          refute entry.key?("identity"), "the module's source carries the funnel for its includers"
        end
      end

      def test_identity_constant_overrides_the_derivation
        Dir.mktmpdir do |dir|
          eval_probe(dir, "override_probe", <<~RUBY)
            module IdentityOverrideProbe
              class Component < Poetry::Core::Component
                # Composition: the rendered DOM carries ids minted by the
                # components this one renders.
                IDENTITY = true

                def call = content_tag(:div, content)
              end
            end
          RUBY

          entry = Registry.new(components: [::IdentityOverrideProbe::Component]).entries.values.first

          refute entry.key?("identity"), "IDENTITY = true forces minting for compositional DOMs"
        end
      end

      def test_yaml_is_plain_data_with_no_ruby_tags
        yaml = registry.to_yaml

        refute_includes yaml, "!ruby", "symbols must be stringified for language-agnostic consumers"
        parsed = YAML.safe_load(yaml)

        assert parsed["components"].key?("poetry/core/box")
      end

      def test_generate_and_verify_round_trip
        Dir.mktmpdir do |dir|
          refute registry.verified?(root: dir), "missing registry must not verify"
          registry.generate!(root: dir)

          assert registry.verified?(root: dir)

          File.write(File.join(dir, Registry::RELATIVE_PATH), "components: {}\n")

          refute registry.verified?(root: dir), "tampering must be detected"
        end
      end

      def test_committed_reads_the_generated_sections_boot_free
        Dir.mktmpdir do |dir|
          registry.generate!(root: dir)
          committed = Registry.committed(dir)

          assert_equal registry.entries.keys, committed.entries.keys
          assert_equal Pathname.new(dir), committed.source_root
          assert_nil committed.blocks, "a registry generated without blocks reads back without them"
        end
      end

      def test_helpers_section_is_emitted_when_given_and_absent_otherwise
        contracts = {
          "poetry_widget_addon" => {
            "options" => [{ "name" => "align", "type" => :symbol, "variants" => %i[inline-start inline-end] }]
          },
          "poetry_widget_group" => {}
        }
        with_helpers = Registry.new(components: [Poetry::Core::Box::Component], helpers: contracts)
        parsed = YAML.safe_load(with_helpers.to_yaml)

        assert_equal %w[poetry_widget_addon poetry_widget_group], parsed["helpers"].keys
        align = parsed.dig("helpers", "poetry_widget_addon", "options").first

        assert_equal %w[inline-start inline-end], align["variants"], "helper contracts must be plain data"
        refute_includes with_helpers.to_yaml, "!ruby"
        refute YAML.safe_load(registry.to_yaml).key?("helpers"), "no helpers given means no helpers key"
      end

      def test_blocks_section_is_emitted_when_given_and_absent_otherwise
        blocks = {
          "data-index" => { "title" => "Data index", "description" => "A records screen.",
                            "components" => %w[badge table], "template" => "blocks/data_index.html.erb" }
        }
        with_blocks = Registry.new(components: [Poetry::Core::Box::Component], blocks: blocks)
        parsed = YAML.safe_load(with_blocks.to_yaml)

        assert_equal %w[badge table], parsed.dig("blocks", "data-index", "components")
        assert_equal "blocks/data_index.html.erb", parsed.dig("blocks", "data-index", "template")
        refute YAML.safe_load(registry.to_yaml).key?("blocks"), "no blocks given means no blocks key"
      end

      def test_requires_content_is_emitted_when_declared_and_absent_otherwise
        entries = Registry.new(components: [ContentProbe::Component, Poetry::Core::Box::Component]).entries
        probe = entries.fetch(ContentProbe::Component.component_path)

        assert_equal "the probe body", probe["requires_content"]
        refute entries.fetch("poetry/core/box").key?("requires_content"),
               "no declaration means no requirement claimed"
      end

      def test_troubleshooting_is_emitted_as_plain_data_when_declared_and_absent_otherwise
        registry = Registry.new(components: [TroubleProbe::Component, Poetry::Core::Box::Component])
        probe = YAML.safe_load(registry.to_yaml).dig("components", TroubleProbe::Component.component_path)

        assert_equal [{ "symptom" => "The probe renders nothing.", "fix" => "Give it `content`." }],
                     probe["troubleshooting"]
        refute registry.entries.fetch("poetry/core/box").key?("troubleshooting"), "no declaration means no entry"
      end

      def test_ensure_content_raises_the_declared_hint
        component = ContentProbe::Component.new
        def component.content? = false
        error = assert_raises(ArgumentError) { component.ensure_content! }

        assert_equal "ContentProbe requires a content block (the probe body)", error.message
        def component.content? = true

        assert_nil component.ensure_content!
      end

      def test_committed_registry_is_in_sync_with_source
        # The CI drift gate as a unit test: default discovery filters to
        # components whose source lives in this gem, so the set is identical
        # here and under the rake task's fresh boot.
        assert_predicate Registry.new(internal: true), :verified?,
                         "committed component registry drifted - run `bin/rake registry:generate` and commit"
      end

      # The internal-component marker: full Component machinery without a
      # registry entry (discovery rejects the flag; every registry-derived
      # surface follows). Inherited so nested subclasses stay internal.
      def test_internal_component_marker_semantics
        refute Poetry::Core::Component.internal_component,
               "the base class must not be internal (it would blank discovery)"

        internal = Class.new(Poetry::Core::Component) { internal_component! }
        nested = Class.new(internal)
        regular = Class.new(Poetry::Core::Component)

        assert internal.internal_component
        assert nested.internal_component, "internal is inherited"
        refute regular.internal_component
      end

      def test_the_committed_registry_carries_the_gems_internals_top_most_only
        internals = Registry.committed(Poetry::Core.root).internals

        assert_includes internals, "Poetry::Core::Check"
        refute_includes internals, "Poetry::Core::Check::Finding"
        assert_equal internals, ApiInternals.scan(Poetry::Core.root)
      end
    end
  end
end
