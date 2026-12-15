# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

module Poetry
  module Ui
    # What the gem's module answers when a part it reads cannot be had, or
    # is had only in part: a sibling gem, the host app, a block's header.
    class GemModuleTest < Minitest::Test
      # The sibling gems the module reads when the host bundles them, by
      # name and module. None of them is in this gem's bundle.
      SIBLINGS = { "charts" => :Charts, "motion" => :Motion, "island" => :Island }.freeze

      # A host where the helper module cannot load on its own still gets
      # the helpers written out in it (the ones defined by a loop are
      # what it misses).
      def test_the_helper_names_fall_back_to_the_helpers_written_out
        full = Poetry::Ui.helper_names
        Poetry::Ui.define_singleton_method(:require) { |*| raise StandardError, "cannot load on its own" }
        written = Poetry::Ui.helper_names

        assert_includes written, "poetry_button"
        assert_includes written, "poetry_card"
        refute_includes written, "poetry_chat_group", "a private helper is the module's own"
        assert(written.all? { |name| name.is_a?(String) && name.start_with?("poetry_") })
        assert_operator written.size, :<, full.size, "the part helpers defined by a loop are missed"
      ensure
        Poetry::Ui.singleton_class.send(:remove_method, :require)
      end

      def test_an_app_whose_components_cannot_be_read_has_no_host_registry
        refute_nil Poetry::Ui.host_registry, "the dummy app's own components"

        stubbing(Poetry::Core::HostComponents, :registry, ->(**) { raise "unreadable" }) do
          assert_nil Poetry::Ui.host_registry
        end
      end

      def test_outside_an_app_the_host_registry_is_not_read
        stubbing(Poetry::Core::HostComponents, :registry, ->(**) { :read }) do
          assert_equal :read, Poetry::Ui.host_registry

          stubbing(Rails, :application, -> {}) { assert_nil Poetry::Ui.host_registry }
        end
      end

      # A booted sibling gem is known by its engine: a module of its name
      # without one is a stand-in or a part, and is passed over. A gem
      # whose registry cannot be built is passed over too.
      def test_a_sibling_gems_registry_is_read_only_beside_its_engine
        SIBLINGS.each do |name, const|
          reader = :"#{name}_registry"

          with_sibling(const, engine: true, registry: name) { assert_equal name, Poetry::Ui.public_send(reader) }
          with_sibling(const, registry: name) { assert_nil Poetry::Ui.public_send(reader), "#{name}, no engine" }
          with_sibling(const, engine: true, registry: -> { raise "unbuilt" }) do
            assert_nil Poetry::Ui.public_send(reader), "#{name}, unbuilt"
          end
        end
      end

      # Boot-free, nothing has loaded a sibling gem the bundle holds: its
      # committed registry is read after requiring it.
      def test_a_sibling_gem_in_the_bundle_is_loaded_for_its_committed_registry
        SIBLINGS.each do |name, const|
          reader = :"committed_#{name}_registry"

          assert_nil Poetry::Ui.public_send(reader), "poetry-#{name} is not in this bundle"
          bundled("poetry/#{name}", const, sibling(root: Poetry::Ui.root)) do
            assert_equal Poetry::Ui.root, Poetry::Ui.public_send(reader).source_root, name
          end
        end
      end

      # What a host's llms text and agent rules add to this gem's catalog:
      # every other registry it publishes (poetry-charts', poetry-motion's,
      # poetry-island's), never this gem's again, nor the app's, whose
      # components come from its sources.
      def test_the_other_registries_are_every_published_one_but_this_gems_and_the_apps
        assert_empty Poetry::Ui.other_registries, "this bundle publishes poetry-ui's alone"
        Dir.mktmpdir do |dir|
          other = Pathname(dir)
          other.join("config").mkpath
          entry = { "helper" => "poetry_area_chart" }
          other.join(Poetry::Core::Registry::RELATIVE_PATH)
               .write(YAML.dump({ "components" => { "poetry/charts/area_chart" => entry } }))

          stubbing(Poetry::Core::Registry, :roots, -> { [Poetry::Ui.root, other, Rails.root] }) do
            registries = Poetry::Ui.other_registries

            assert_equal [other], registries.map(&:source_root)
            assert_equal ["poetry/charts/area_chart"], registries.first.entries.keys
          end
        end
      end

      def test_an_app_that_published_no_registry_adds_nothing_to_the_usage_skill
        Dir.mktmpdir do |app|
          files = Poetry::Ui.agent_skills(app_root: app).fetch("poetry").call

          assert_includes files.keys, "SKILL.md"
          refute_includes files.keys, "references/app.md"
        end
      end

      # A process that has not loaded the skills section still gets either
      # static skill: each loads the section itself.
      def test_each_static_skill_loads_the_skills_section_itself
        %w[poetry-design poetry-component].each do |name|
          files = without_the_skills_section { Poetry::Ui.agent_skills.fetch(name).call }

          assert_includes files.keys, "SKILL.md", name
        end
      end

      def test_the_template_classes_are_the_committed_lists_lines_without_its_notes
        Dir.mktmpdir do |root|
          list = File.join(root, TEMPLATE_CLASSES_PATH)
          FileUtils.mkdir_p(File.dirname(list))
          File.write(list, "# the templates' classes\n  cn-card  \n\ncn-card-title\n   \n")

          stubbing(Poetry::Ui, :root, -> { Pathname(root) }) do
            assert_equal %w[cn-card cn-card-title], Poetry::Ui.template_classes
          end
        end
      end

      def test_a_gem_root_without_descriptions_has_none
        assert_kind_of Hash, Poetry::Ui.registry_descriptions

        Dir.mktmpdir do |root|
          stubbing(Poetry::Ui, :root, -> { Pathname(root) }) { assert_nil Poetry::Ui.registry_descriptions }
        end
      end

      # The linter holds a call to a helper's arity only where it knows one:
      # a helper that takes a splat has none.
      def test_a_helper_that_takes_a_splat_has_no_arity_in_the_registry
        ComponentsHelper.define_method(:poetry_gem_module_probe) { |*items| items }
        args = Poetry::Ui.registry.helper_args

        assert_includes Poetry::Ui.helper_names, "poetry_gem_module_probe"
        assert args.key?("poetry_button")
        refute args.key?("poetry_gem_module_probe")
      ensure
        ComponentsHelper.send(:remove_method, :poetry_gem_module_probe)
      end

      def test_a_block_without_keywords_has_none_and_one_without_its_header_is_refused
        Dir.mktmpdir do |root|
          blocks = File.join(root, BLOCKS_DIR)
          FileUtils.mkdir_p(blocks)
          File.write(File.join(blocks, "sign_in.html.erb"),
                     %(<%# poetry:block title="Sign in" description="A form" %>\n<%= poetry_card do %><% end %>\n))

          stubbing(Poetry::Ui, :root, -> { Pathname(root) }) do
            assert_equal({ "sign-in" => { "title" => "Sign in", "description" => "A form", "components" => ["card"],
                                          "template" => "#{BLOCKS_DIR}/sign_in.html.erb" } },
                         Poetry::Ui.registry_blocks(component_paths: ["poetry/ui/card"]))

            File.write(File.join(blocks, "bare.html.erb"), "<%= poetry_card %>\n")
            error = assert_raises(Poetry::Core::Error) { Poetry::Ui.registry_blocks(component_paths: []) }

            assert_equal "#{File.join(blocks, "bare.html.erb")} is missing its poetry:block header", error.message
          end
        end
      end

      # A call counts as the longest title it is or starts with, once; a
      # call that starts with no title is no component.
      def test_a_helper_call_counts_as_the_longest_title_it_starts_with
        source = "<%= poetry_sidebar_menu_badge %><%= poetry_sidebar %><%= poetry_card_title %><%= poetry_card %>" \
                 "<%= poetry_tooltip %>"

        assert_equal %w[card sidebar sidebar_menu],
                     Poetry::Ui.block_components(source, titles: %w[card sidebar sidebar_menu])
      end

      private

      # The method name on object answers as body does for the block.
      def stubbing(object, name, body)
        original = object.method(name)
        object.define_singleton_method(name, &body)
        yield
      ensure
        object.define_singleton_method(name, original)
      end

      # The skills section unloaded for the block, as in a process that has
      # not required it; the one loaded before is put back after.
      def without_the_skills_section
        require "generators/poetry/skills_section"
        feature = $LOADED_FEATURES.find { |loaded| loaded.end_with?("/generators/poetry/skills_section.rb") }
        section = Poetry::Generators.send(:remove_const, :SkillsSection)
        $LOADED_FEATURES.delete(feature)
        begin
          yield
        ensure
          Poetry::Generators.module_eval do
            remove_const(:SkillsSection) if const_defined?(:SkillsSection, false)
            const_set(:SkillsSection, section)
          end
          $LOADED_FEATURES << feature unless $LOADED_FEATURES.include?(feature)
        end
      end

      # A stand-in for a sibling gem's module: an engine or none, and what
      # its registry and root answer (a registry that is a lambda raises).
      def sibling(engine: false, registry: nil, root: nil)
        Module.new do
          const_set(:Engine, Class.new) if engine
          define_singleton_method(:registry) { registry.respond_to?(:call) ? registry.call : registry }
          define_singleton_method(:root) { root }
        end
      end

      # The stand-in loaded as Poetry::<const> for the block.
      def with_sibling(const, **answers)
        refute Poetry.const_defined?(const, false), "Poetry::#{const} is not in this bundle"
        Poetry.const_set(const, sibling(**answers))
        yield
      ensure
        Poetry.send(:remove_const, const) if Poetry.const_defined?(const, false)
      end

      # The bundle holds the gem at path: requiring it loads the stand-in as
      # Poetry::<const>.
      def bundled(path, const, stand_in)
        Poetry::Ui.define_singleton_method(:require) do |name|
          name == path ? Poetry.const_set(const, stand_in).equal?(stand_in) : super(name)
        end
        yield
      ensure
        Poetry::Ui.singleton_class.send(:remove_method, :require)
        Poetry.send(:remove_const, const) if Poetry.const_defined?(const, false)
      end
    end
  end
end
