# frozen_string_literal: true

require "test_helper"
require "rails/generators"
require "rails/generators/test_case"
require "generators/poetry/agents/agents_generator"

module Poetry
  class AgentsGeneratorTest < Rails::Generators::TestCase
    tests Poetry::AgentsGenerator
    destination File.expand_path("../tmp/agents-dest", __dir__)
    setup :prepare_destination

    SECTION_SPAN = /#{Regexp.escape(Generators::AgentsSection::BEGIN_MARKER)}.*
                    #{Regexp.escape(Generators::AgentsSection::END_MARKER)}/mx

    def test_creates_agents_md_when_absent
      run_generator

      assert_file "AGENTS.md" do |content|
        assert_match(/\A#{Regexp.escape(Generators::AgentsSection::BEGIN_MARKER)}/o, content)
        assert_match(/Building UI with Poetry \(\d+ components/, content, "count derives from the registry")
        assert_operator content[/\((\d+) components/, 1].to_i, :>, 10,
                        "count reads the components map, not the YAML root"
        assert_match %r{/poetry/llms-full\.txt}, content
        assert_match(/poetry:check/, content)
        assert_match(/poetry-agent/, content, "the MCP server is part of the documented workflow")
        assert_match(/poetry:design:export/, content, "the DESIGN.md interop surface is part of the front door")
        assert_match(/poetry:block/, content, "blocks are part of the documented workflow")
        assert_match(/describe_block/, content, "the boot-free block path is named")
        assert_match(/\+ \d+ blocks\)/, content, "the block count derives from the registry")
        refute_match(/app components/, content, "an app without a registry of its own adds no count")
      end
    end

    def test_appends_section_to_an_existing_agents_md_without_markers
      hand_written = "# Agents\n\nHouse rules the host wrote.\n"
      FileUtils.mkdir_p(destination_root)
      File.write(File.join(destination_root, "AGENTS.md"), hand_written)

      run_generator

      assert_file "AGENTS.md" do |content|
        assert content.start_with?(hand_written), "host content stays first, untouched"
        assert_match(/Building UI with Poetry/, content)
      end
    end

    def test_refreshes_only_the_marked_section_on_rerun
      FileUtils.mkdir_p(destination_root)
      File.write(File.join(destination_root, "AGENTS.md"), <<~MD)
        # Agents

        Above the section.

        #{Generators::AgentsSection::BEGIN_MARKER}
        stale poetry content from an older version
        #{Generators::AgentsSection::END_MARKER}

        Below the section.
      MD

      run_generator

      assert_file "AGENTS.md" do |content|
        assert_match(/Above the section\./, content)
        assert_match(/Below the section\./, content)
        assert_no_match(/stale poetry content/, content)
        assert_match(/Building UI with Poetry/, content)
        assert_equal 1, content.scan(Generators::AgentsSection::BEGIN_MARKER).size
      end
    end

    def test_rerun_is_idempotent
      run_generator
      first = File.read(File.join(destination_root, "AGENTS.md"))

      run_generator
      second = File.read(File.join(destination_root, "AGENTS.md"))

      assert_equal first, second
      assert_equal 1, second.scan(SECTION_SPAN).size
    end

    TWO_COMPONENTS = "components:\n  invoice_card: {}\n  ledger_row: {}\n"

    def write_registry(yaml)
      path = File.join(destination_root, "config/component_registry.yml")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, yaml)
    end

    # Rails.root as the app's for the block; nil is no app booted.
    def as_the_app_root(root)
      booted = Rails.method(:root)
      Rails.define_singleton_method(:root) { root }
      yield
    ensure
      Rails.define_singleton_method(:root, booted)
    end

    # The app's own registry, once bin/rails poetry:registry has written it,
    # is counted apart from the gems'; one that lists no components adds
    # none.
    def test_an_app_that_publishes_its_registry_has_its_components_counted_apart
      app = Pathname.new(destination_root)
      write_registry TWO_COMPONENTS
      as_the_app_root(app) { run_generator }

      assert_file "AGENTS.md" do |content|
        assert_match(/\(\d+ components \+ 2 app components \+ \d+ blocks\)/, content)
      end

      write_registry "blocks: {}\n"
      as_the_app_root(app) { run_generator }

      assert_file "AGENTS.md" do |content|
        assert_match(/\(\d+ components \+ \d+ blocks\)/, content)
      end
    end

    # One component of the app's own is counted in the singular; the
    # heading once read "1 app components".
    def test_an_app_with_one_component_of_its_own_has_it_counted_in_the_singular
      write_registry "components:\n  invoice_card: {}\n"
      as_the_app_root(Pathname.new(destination_root)) { run_generator }

      assert_file "AGENTS.md" do |content|
        assert_match(/\(\d+ components \+ 1 app component \+ \d+ blocks\)/, content)
      end
    end

    # With no app booted (the MCP server sends this text before any boot)
    # the roots are the bundle's, and the app is where the caller says.
    def test_with_no_app_booted_the_app_is_where_the_caller_says
      write_registry TWO_COMPONENTS
      app = destination_root
      section = Object.new.extend(Generators::AgentsSection)
      section.define_singleton_method(:agents_app_root) { app }
      text = as_the_app_root(nil) { section.agents_section }

      assert_match(/\(\d+ components \+ 2 app components \+ \d+ blocks\)/, text)
    end
  end
end
