# frozen_string_literal: true

require "test_helper"
require "rails/generators/test_case"
require "generators/poetry/install/install_generator"
require "generators/poetry/add/add_generator"

module Poetry
  # The availability probe's namespace (the gem is not bundled here).
  module Agent; end

  class InstallGeneratorTest < Rails::Generators::TestCase
    tests Poetry::InstallGenerator
    destination File.expand_path("../tmp/install-dest", __dir__)
    setup :prepare_destination

    # The install reads the shell for the agent that runs it; a test run
    # has to see the same nothing wherever it is run from.
    setup { Poetry::Generators::EditorChoice.environment = {} }
    teardown { Poetry::Generators::EditorChoice.environment = nil }

    # Each install builds the agent skills it writes from the registries,
    # most of an install's time, and nearly every test here runs one. These
    # tests read what an install does with the skills, so within this class
    # the text is built once per process for each set of registries: the
    # same text, from the same inputs.
    module SkillsOnce
      def skill_files(host_registry: nil)
        return super unless InstallGeneratorTest.skills_once

        key = [host_registry, charts_registry, motion_registry, island_registry].map { |held| Marshal.dump(held) }
        (@skills_once ||= {})[key] ||= super
      end
    end
    Poetry::Ui.singleton_class.prepend(SkillsOnce)

    class << self
      # Whether one of this class's tests is running.
      attr_accessor :skills_once
    end
    setup { InstallGeneratorTest.skills_once = true }
    teardown { InstallGeneratorTest.skills_once = false }

    def manifest
      YAML.safe_load_file(File.join(destination_root, "config/poetry_components.yml"))
    end

    CI_FILE = <<~RUBY
      CI.run do
        step "Setup", "bin/setup --skip-server"
        step "Tests: Rails", "bin/rails test"
      end
    RUBY

    # The previews, the screenshots and the eval's captures are all drawn
    # in the test app's layout. It once carried the body half of the base
    # layer and not the border half, and drew every border near-black.
    def test_the_preview_layout_draws_with_the_base_layer_an_install_writes
      squish = ->(css) { css.gsub(%r{/\*.*?\*/}m, "").gsub(/\s+/, " ").strip }
      layout = Poetry::Ui.root.join("test/dummy/app/views/layouts/component_preview.html.erb").read

      assert_includes squish.call(layout), squish.call(Poetry::InstallGenerator::BASE_CSS)
    end

    # bin/poetry: the app's launcher for the command line, Bundler's own
    # binstub shape, so the version the app's bundle holds is the one that
    # answers and the Gemfile is found from the launcher's own place.
    def test_install_writes_the_command_lines_launcher_once_and_leaves_it_to_the_app
      run_generator %w[--skip-bundle]

      assert_file "bin/poetry" do |launcher|
        assert_match(%r{\A#!/usr/bin/env ruby\n}, launcher)
        assert_includes launcher, %(ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../Gemfile", __dir__))
        assert_includes launcher, %(load Gem.bin_path("poetry-core", "poetry"))
      end
      assert File.executable?(File.join(destination_root, "bin/poetry")), "the launcher runs as written"

      File.write(File.join(destination_root, "bin/poetry"), "#!/usr/bin/env ruby\n# mine now\n")
      run_generator %w[--skip-bundle]

      assert_file "bin/poetry", "#!/usr/bin/env ruby\n# mine now\n"
    end

    def test_the_launcher_names_an_executable_poetry_core_ships
      assert_path_exists Poetry::Core.root.join("exe/poetry")
      assert_predicate Poetry::Core.root.join("exe/poetry"), :executable?
    end

    def test_install_writes_a_test_that_holds_the_suite_to_poetry_check_and_a_ci_step
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/ci.rb"), CI_FILE)
      run_generator %w[--skip-bundle]
      run_generator %w[--skip-bundle]

      assert_file "test/poetry_check_test.rb" do |test|
        assert_includes test, "errors = Poetry::Ui::CheckCatalog.errors(root: Rails.root)"
        assert_includes test, "class PoetryCheckTest < ActiveSupport::TestCase"
      end
      assert_file "config/ci.rb" do |ci|
        assert_equal 1, ci.scan("poetry:check").size, "the step is added once"
        assert_operator ci.index(%(  step "Poetry: check", "bin/rails poetry:check"\n)), :<,
                        ci.index(%(step "Tests: Rails"))
      end
    end

    def test_the_check_test_is_the_apps_once_written_and_an_rspec_app_gets_a_spec
      run_generator %w[--skip-bundle]
      File.write(File.join(destination_root, "test/poetry_check_test.rb"), "# mine now\n")
      run_generator %w[--skip-bundle]

      assert_file "test/poetry_check_test.rb", "# mine now\n"

      prepare_destination
      FileUtils.mkdir_p(File.join(destination_root, "spec"))
      run_generator %w[--skip-bundle]

      assert_file "spec/poetry_check_spec.rb", /RSpec\.describe "poetry check"/
      assert_no_file "test/poetry_check_test.rb"
    end

    # A container build or a CI job says where gems go through BUNDLE_* variables. The bundle step
    # has to install herb there too, or the app's next command cannot find it.
    def test_the_bundle_step_keeps_the_bundler_settings_of_the_shell_it_was_started_from
      generator = Poetry::InstallGenerator.new([], {}, destination_root: destination_root)
      seen = nil
      generator.define_singleton_method(:run) { |*| seen = ENV.to_h.slice("BUNDLE_PATH", "BUNDLE_WITHOUT") }

      with_shell_env("BUNDLE_PATH" => "vendor/bundle", "BUNDLE_WITHOUT" => "production") do
        generator.send(:bundle_install)
      end

      assert_equal({ "BUNDLE_PATH" => "vendor/bundle", "BUNDLE_WITHOUT" => "production" }, seen)
    end

    def test_skip_ci_leaves_tests_ci_and_the_test_group_alone_and_is_remembered
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/ci.rb"), CI_FILE)
      File.write(File.join(destination_root, "Gemfile"), %(source "https://rubygems.org"\ngem "rails"\n))
      with_action_view(herb: false) { run_generator %w[--skip-bundle --skip-ci] }

      assert_no_file "test/poetry_check_test.rb"
      assert_file "config/ci.rb", CI_FILE
      assert_file "Gemfile", /^gem "herb", group: :development$/
      refute manifest.fetch("ci")

      with_action_view(herb: false) { run_generator %w[--skip-bundle] }

      assert_no_file "test/poetry_check_test.rb" # a later run keeps what was said

      with_action_view(herb: false) { run_generator %w[--skip-bundle --no-skip-ci] }

      assert_file "test/poetry_check_test.rb"
      assert manifest.fetch("ci")
    end

    def test_install_wires_no_editor_unless_one_is_named_remembered_or_found
      output = run_generator %w[--skip-bundle]

      assert_includes output, "none (nothing said which, so none)"
      assert_includes output, "no editor wired - `bin/rails g poetry:editor --editor claude`"
      assert_no_file ".mcp.json"
      assert_no_file ".cursor/mcp.json"
      assert_no_file "bin/poetry-check-hook"
      refute manifest.key?("editors"), "a fallback is not a choice, and is not remembered"
      assert_equal({}, manifest["components"])

      Poetry::Generators::EditorChoice.environment = { "CLAUDECODE" => "1" }
      output = run_generator %w[--skip-bundle]

      assert_includes output, "claude (found: claude by CLAUDECODE)", "the editor that turns up later is found"
      assert_file ".mcp.json"
      assert_equal %w[claude], manifest["editors"]
    end

    def test_install_wires_the_editor_it_is_told_and_the_agent_that_runs_it
      run_generator %w[--skip-bundle --editor cursor]

      assert_file ".cursor/mcp.json"
      assert_file ".cursor/hooks.json"
      assert_file "bin/poetry-check-hook"
      assert_no_file ".mcp.json"
      assert_equal %w[cursor], manifest["editors"]

      prepare_destination
      Poetry::Generators::EditorChoice.environment = { "CLAUDECODE" => "1" }
      output = run_generator %w[--skip-bundle]

      assert_includes output, "claude (found: claude by CLAUDECODE)"
      assert_file ".mcp.json"
      assert_file ".claude/settings.json", /poetry-check-hook/
      assert_no_file ".cursor/mcp.json"
    end

    def test_a_pretend_install_writes_nothing_the_editor_files_included
      output = run_generator %w[--skip-bundle --editor cursor --pretend]
      written = Dir.glob("**/*", File::FNM_DOTMATCH, base: destination_root)
                   .select { |entry| File.file?(File.join(destination_root, entry)) }

      assert_includes output, ".cursor/mcp.json", "the run still says what it would write"
      assert_empty written, "a pretend run wrote files"
    end

    # --- the check hook an app already holds ---

    RELEASED_HOOK = File.expand_path("../fixtures/check_hooks/0.2.0.txt", __dir__)
    EDITED_HOOK = "#!/usr/bin/env ruby\n# ours: checks nothing on Fridays\n"

    def held_hook = File.binread(File.join(destination_root, "bin/poetry-check-hook"))

    def hold_hook(text)
      FileUtils.mkdir_p(File.join(destination_root, "bin"))
      File.binwrite(File.join(destination_root, "bin/poetry-check-hook"), text)
    end

    # The answers a run reads when it asks: none where it must not ask.
    # Thor asks through Readline where a Ruby has it, which reads the
    # terminal and never $stdin, so it asks plainly here.
    def answering(text)
      original = $stdin
      readline = Thor::LineEditor::Readline
      available = readline.method(:available?)
      readline.define_singleton_method(:available?) { false }
      $stdin = StringIO.new(text)
      yield
    ensure
      $stdin = original
      readline.define_singleton_method(:available?, available)
    end

    # An app that installed the hook with the released 0.2.0 holds a
    # script this version no longer writes. It was not edited, so the
    # install replaces it and asks nothing.
    def test_an_install_replaces_the_hook_an_earlier_version_wrote_and_asks_nothing
      hold_hook(File.binread(RELEASED_HOOK))
      output = answering("") { run_generator %w[--skip-bundle --editor claude] }

      assert_match(%r{^ +force  bin/poetry-check-hook$}, output)
      refute_match(%r{conflict  bin/poetry-check-hook|Overwrite .*poetry-check-hook}, output)
      assert_equal File.binread(Poetry::Generators::CheckHook::TEMPLATE), held_hook
    end

    def test_a_pretend_install_names_the_hooks_replacement_and_writes_nothing
      hold_hook(File.binread(RELEASED_HOOK))
      output = answering("") { run_generator %w[--skip-bundle --editor claude --pretend] }

      assert_match(%r{^ +force  bin/poetry-check-hook$}, output)
      assert_equal File.binread(RELEASED_HOOK), held_hook
    end

    # What the install is told reaches the editors step, a run of its
    # own: a hook the app edited is asked about, replaced under --force
    # (in a pretend run too, which only says so) and kept under --skip.
    def test_force_and_skip_reach_the_editors_step_over_a_hook_the_app_edited
      hold_hook(EDITED_HOOK)
      asked = answering("n\n" * 20) { run_generator %w[--skip-bundle --editor claude] }

      assert_match(%r{^ +conflict  bin/poetry-check-hook$}, asked)
      assert_equal EDITED_HOOK, held_hook

      skipped = answering("") { run_generator %w[--skip-bundle --editor claude --skip] }

      assert_match(%r{^ +skip  bin/poetry-check-hook$}, skipped)
      refute_match(/Overwrite .*poetry-check-hook/, skipped)
      assert_equal EDITED_HOOK, held_hook

      planned = answering("") { run_generator %w[--skip-bundle --editor claude --pretend --force] }

      assert_match(%r{^ +force  bin/poetry-check-hook$}, planned)
      refute_match(%r{conflict  bin/poetry-check-hook}, planned)
      assert_equal EDITED_HOOK, held_hook, "a pretend run writes nothing"

      forced = answering("") { run_generator %w[--skip-bundle --editor claude --force] }

      assert_match(%r{^ +force  bin/poetry-check-hook$}, forced)
      assert_equal File.binread(Poetry::Generators::CheckHook::TEMPLATE), held_hook
    end

    def test_the_install_ends_on_the_cold_start_prompt_offer
      output = run_generator %w[--skip-bundle]

      assert_includes output, "bin/rails poetry:prompt | pbcopy"
    end

    def test_the_install_ignores_the_audit_folder_once
      File.write(File.join(destination_root, ".gitignore"), "/tmp\n")
      run_generator %w[--skip-bundle]
      run_generator %w[--skip-bundle]

      assert_equal ["/tmp", ".poetry/audit/"], File.read(File.join(destination_root, ".gitignore")).lines.map(&:strip)
    end

    def test_installs_tokens_theme_safelist_initializer_and_manifest
      run_generator

      assert_file "app/assets/tailwind/poetry/tokens.css", /--background: oklch\(1 0 0\)/
      assert_file "app/assets/tailwind/poetry/theme.css", /@theme inline/
      assert_file "app/assets/tailwind/poetry/animate.css", /--animate-in/
      assert_file "app/assets/tailwind/poetry/aliases.css", /--radix-dropdown-menu-content-transform-origin/
      assert_file "app/assets/tailwind/poetry/base.css", /background-color: var\(--background\)/
      # NOTE: the cold-boot half (Style.descendants empty until eager_load!)
      # can't be reproduced here - this suite has already loaded every
      # component. The fresh-app install proof covers it.
      assert_file "app/assets/tailwind/poetry/safelist.txt" do |safelist|
        # The visual utilities live in style-default.css (@apply
        # needs no safelisting); the safelist carries cn names + the
        # structural inline set.
        assert_match(/^cn-button$/, safelist)
        assert_match(/^sr-only$/, safelist, "committed template classes included (no herb needed in a host)")
        assert_match(/^animate-spin$/, safelist)
        assert_operator safelist.lines.size, :>, 100, "the full dictionary, not a stub"
      end
      assert_file "app/assets/tailwind/poetry/style-default.css", /\.cn-button \{/
      assert_file "config/initializers/poetry.rb", /icon_library/
      assert_file "config/poetry_components.yml", /components: \{\}/
    end

    def test_install_adds_herb_to_the_development_group_once
      File.write(File.join(destination_root, "Gemfile"), %(source "https://rubygems.org"\ngem "rails"\n))
      with_action_view(herb: false) do
        run_generator %w[--skip-bundle]
        run_generator %w[--skip-bundle]
      end

      assert_file "Gemfile" do |content|
        assert_equal 1, content.scan(/^gem "herb", group: \[:development, :test\]$/).size
        assert_match(/^# poetry:check parses ERB with herb/, content)
      end
    end

    def test_install_leaves_an_existing_herb_entry_alone
      # Any quoting, inside a group block: present is present.
      File.write(File.join(destination_root, "Gemfile"),
                 %(source "https://rubygems.org"\ngroup :development do\n  gem 'herb'\nend\n))
      run_generator %w[--skip-bundle]

      assert_file "Gemfile" do |content|
        assert_equal 1, content.scan(/gem ["']herb["']/).size
        refute_match(/group: :development/, content)
      end
    end

    def test_install_sees_herb_declared_in_an_eval_gemfile_d_file
      # A shared Gemfile pulled in with eval_gemfile (the docs site's
      # layout): herb declared there is declared - the install once added
      # a second copy to the Gemfile proper.
      File.write(File.join(destination_root, "Gemfile.shared"), %(gem "herb", ">= 0.10.3", require: false\n))
      File.write(File.join(destination_root, "Gemfile"),
                 %(source "https://rubygems.org"\neval_gemfile File.expand_path("Gemfile.shared", __dir__)\n))
      run_generator %w[--skip-bundle]

      assert_file "Gemfile" do |content|
        assert_equal 0, content.scan(/gem ["']herb["']/).size, "herb is already declared in Gemfile.shared"
      end
    end

    # From Rails 8.2 Action View depends on herb, so the bundle resolves
    # it without a line of the app's own: the install adds none and says
    # where the parser comes from.
    def test_install_adds_no_herb_line_when_action_view_ships_it
      File.write(File.join(destination_root, "Gemfile"), %(source "https://rubygems.org"\ngem "rails"\n))

      output = with_action_view(herb: true) { run_generator %w[--skip-bundle] }

      assert_match(/herb comes with Action View/, output)
      assert_file "Gemfile" do |content|
        assert_equal 0, content.scan(/gem ["']herb["']/).size
      end
    end

    # The Rails generation before it: Action View names no herb, and the
    # install adds the line as it always has.
    def test_install_adds_the_herb_line_when_action_view_does_not_ship_it
      File.write(File.join(destination_root, "Gemfile"), %(source "https://rubygems.org"\ngem "rails"\n))

      output = with_action_view(herb: false) { run_generator %w[--skip-bundle] }

      refute_match(/herb comes with Action View/, output)
      assert_file "Gemfile", /^gem "herb", group: \[:development, :test\]$/
    end

    # An app that pins herb itself keeps its line on either generation.
    def test_install_leaves_a_declared_herb_alone_when_action_view_ships_it
      File.write(File.join(destination_root, "Gemfile"),
                 %(source "https://rubygems.org"\ngem "rails"\ngem "herb", "~> 0.11.0"\n))

      output = with_action_view(herb: true) { run_generator %w[--skip-bundle] }

      assert_match(/herb is already in the Gemfile/, output)
      assert_file "Gemfile" do |content|
        assert_equal 1, content.scan(/gem ["']herb["']/).size
      end
    end

    def test_install_without_a_gemfile_skips_the_herb_step
      run_generator %w[--skip-bundle]

      assert_no_file "Gemfile"
    end

    def test_install_writes_the_agents_md_section_idempotently
      run_generator
      run_generator

      assert_file "AGENTS.md" do |content|
        assert_match(/Building UI with Poetry \(\d+ components/, content)
        assert_equal 1, content.scan(Generators::AgentsSection::BEGIN_MARKER).size
      end
    end

    def test_generated_entry_compiles_with_the_real_tailwind_binary
      # The output is EXECUTED, not just inspected: an emitted import path
      # that does not resolve, an order bug between the generated pieces,
      # or a fragment the compiler rejects all pass file-content
      # assertions and detonate on a fresh host's first tailwindcss:build.
      # The re-run first: the idempotent upgrade path must stay compilable.
      run_generator
      run_generator

      compiled = compile_entry

      assert_includes compiled, "--background:", "tokens missing from the compiled host build"
      assert_match(/\.cn-button[\s{,]/, compiled, "safelisted component classes missing from the compiled host build")
      assert_includes compiled, "@media (prefers-reduced-motion: reduce)",
                      "the reduced-motion guard missing from the compiled host build"
    end

    def test_install_writes_both_claude_code_skills
      run_generator

      assert_file ".claude/skills/poetry/SKILL.md" do |content|
        assert_match(/^name: poetry$/, content)
      end
      assert_file ".claude/skills/poetry/references/forms.md"
      assert_file ".claude/skills/poetry-design/SKILL.md" do |content|
        assert_match(/^name: poetry-design$/, content)
      end
      assert_file ".claude/skills/poetry-design/references/audit.md"
      assert_file ".claude/skills/poetry-component/SKILL.md" do |content|
        assert_match(/^name: poetry-component$/, content)
      end
      assert_file ".claude/skills/poetry-component/references/checklist.md"
    end

    def test_tailwind_entry_injection_is_idempotent
      entry = File.join(destination_root, InstallGenerator::TAILWIND_ENTRY)
      FileUtils.mkdir_p(File.dirname(entry))
      File.write(entry, %(@import "tailwindcss";\n))

      run_generator
      run_generator
      content = File.read(entry)

      assert_includes content, %(@import "tailwindcss";), "host content preserved"
      InstallGenerator::ENTRY_LINES.each do |line|
        assert_equal 1, content.scan(line).size, "#{line} appended exactly once"
      end
    end

    def test_poetry_controllers_are_registered_in_the_stimulus_index_once
      index = File.join(destination_root, "app/javascript/controllers/index.js")
      FileUtils.mkdir_p(File.dirname(index))
      File.write(index, <<~JS)
        import { application } from "controllers/application"
        import { eagerLoadControllersFrom } from "@hotwired/stimulus-loading"
        eagerLoadControllersFrom("controllers", application)
      JS

      run_generator
      run_generator
      content = File.read(index)

      # Pins alone register nothing - the browser pass caught the dialog
      # trigger dead in a fresh host without this call.
      assert_equal 1, content.scan("registerPoetryControllers(application)").size
      assert_includes content, %(import { registerPoetryControllers } from "@poetry/controllers")
    end

    def test_active_storage_pin_and_start_land_once_when_the_engine_is_in_the_app
      importmap = File.join(destination_root, "config/importmap.rb")
      entry = File.join(destination_root, "app/javascript/application.js")
      FileUtils.mkdir_p(File.dirname(importmap))
      FileUtils.mkdir_p(File.dirname(entry))
      File.write(importmap, %(pin "application"\n))
      File.write(entry, %(import "@hotwired/turbo-rails"\n))

      with_active_storage_engine do
        run_generator
        run_generator
      end

      assert_equal 1, File.read(importmap).scan(%(pin "@rails/activestorage", to: "activestorage.esm.js")).size
      assert_equal 1, File.read(entry).scan("ActiveStorage.start()").size
      assert_includes File.read(entry), %(import * as ActiveStorage from "@rails/activestorage")
    end

    def test_an_existing_active_storage_pin_is_left_alone_and_nothing_lands_without_the_engine
      importmap = File.join(destination_root, "config/importmap.rb")
      FileUtils.mkdir_p(File.dirname(importmap))
      File.write(importmap, %(pin "@rails/activestorage", to: "activestorage.esm.js", preload: true\n))

      with_active_storage_engine { run_generator }

      assert_equal 1, File.read(importmap).scan("@rails/activestorage").size, "the host's own pin stands"

      File.write(importmap, %(pin "application"\n))
      run_generator

      refute_includes File.read(importmap), "@rails/activestorage", "no pin without Active Storage in the app"
    end

    # The availability probe reads ActiveStorage::Engine; the ui gem's
    # test host loads no Active Storage, so the constant stands in for it.
    def with_active_storage_engine
      defined_here = !defined?(::ActiveStorage::Engine)
      if defined_here
        Object.const_set(:ActiveStorage, Module.new) unless defined?(::ActiveStorage)
        ::ActiveStorage.const_set(:Engine, Class.new)
      end
      yield
    ensure
      if defined_here
        ::ActiveStorage.send(:remove_const, :Engine)
        Object.send(:remove_const, :ActiveStorage) if ::ActiveStorage.constants.empty?
      end
    end

    def test_island_registration_and_the_islands_pin_land_once_when_poetry_island_is_bundled
      index = File.join(destination_root, "app/javascript/controllers/index.js")
      importmap = File.join(destination_root, "config/importmap.rb")
      FileUtils.mkdir_p(File.dirname(index))
      FileUtils.mkdir_p(File.dirname(importmap))
      File.write(index, "import { application } from \"controllers/application\"\n")
      File.write(importmap, %(pin "application"\n))

      with_island_engine do
        run_generator
        run_generator
      end

      content = File.read(index)

      assert_equal 1, content.scan("registerPoetryIslandControllers(application)").size
      assert_includes content, %(import { registerPoetryIslandControllers } from "@poetry/island")
      pins = File.read(importmap)

      assert_equal 1, pins.scan(%(pin_all_from "app/javascript/islands")).size
      assert_includes pins, %(pin_all_from "app/javascript/islands", under: "islands", preload: false\n)
      assert_file "app/javascript/islands/.keep"
      # poetry check reads the line as the islands/ prefix.
      assert_includes Poetry::Core::Check.importmap_pins(destination_root), "islands"
    end

    # 0.2.0 wrote both directories' pins with importmap's default preload,
    # so every page preloaded every island and community module. A re-run
    # rewrites exactly those lines, once; a line the app changed stays.
    def test_a_rerun_rewrites_the_preloading_pins_an_earlier_version_wrote
      importmap = File.join(destination_root, "config/importmap.rb")
      FileUtils.mkdir_p(File.dirname(importmap))
      File.write(importmap, <<~RUBY)
        pin "application"
          pin_all_from "app/javascript/islands", under: "islands"\r
        pin_all_from "app/javascript/community", under: "community"
      RUBY

      with_island_engine do
        run_generator
        run_generator
      end

      assert_equal <<~RUBY, File.read(importmap)
        pin "application"
        pin_all_from "app/javascript/islands", under: "islands", preload: false\r
        pin_all_from "app/javascript/community", under: "community", preload: false
      RUBY
      assert_equal %w[application islands community], Poetry::Core::Check.importmap_pins(destination_root)
      community = Poetry::InstallGenerator::SUPERSEDED_IMPORTMAP_LINES.values.find { |line| line.include?("community") }

      assert_equal Poetry::AddGenerator::COMMUNITY_PIN, community, "the install and poetry:add write the pin alike"

      mine = <<~RUBY
        pin_all_from "app/javascript/islands", under: "islands", preload: true
        pin_all_from "app/javascript/community", under: "community" # preloaded on purpose
      RUBY
      File.write(importmap, mine)
      with_island_engine { run_generator }

      assert_equal mine, File.read(importmap), "the app's own lines are the app's"
    end

    def test_nothing_island_lands_without_the_gem
      index = File.join(destination_root, "app/javascript/controllers/index.js")
      FileUtils.mkdir_p(File.dirname(index))
      File.write(index, "import { application } from \"controllers/application\"\n")

      run_generator

      refute_includes File.read(index), "@poetry/island"
      assert_no_file "app/javascript/islands/.keep"
    end

    # The availability probe reads Poetry::Island::Engine; the ui gem's test
    # host loads no poetry-island, so the constant stands in for it.
    def with_island_engine
      island = Module.new { const_set(:Engine, Class.new) }
      Poetry.const_set(:Island, island)
      yield
    ensure
      Poetry.send(:remove_const, :Island) if Poetry.const_defined?(:Island, false)
    end

    def test_agent_runtime_registers_beside_the_controllers_when_poetry_agent_is_bundled
      index = File.join(destination_root, "app/javascript/controllers/index.js")
      FileUtils.mkdir_p(File.dirname(index))
      File.write(index, %(import { application } from "controllers/application"\n))

      # The gem is not in this test bundle; its engine constant is the
      # availability signal the generator reads.
      Poetry::Agent.const_set(:Engine, Class.new) unless defined?(Poetry::Agent::Engine)
      begin
        run_generator
        run_generator
      ensure
        Poetry::Agent.send(:remove_const, :Engine)
      end
      content = File.read(index)

      assert_equal 1, content.scan("registerPoetryAgent(application)").size
      assert_includes content, %(import { registerPoetryAgent } from "@poetry/agent")
    end

    def test_agent_stylesheet_is_vendored_into_layer_base_when_the_gem_is_bundled
      Dir.mktmpdir do |gem_root|
        FileUtils.mkdir_p(File.join(gem_root, "app/assets/stylesheets"))
        File.write(File.join(gem_root, "app/assets/stylesheets/poetry-agent.css"),
                   ":where(form:tool-form-active) { outline: 2px dashed red; }\n")
        Poetry::Agent.const_set(:Engine, Class.new) unless defined?(Poetry::Agent::Engine)
        Poetry::Agent.define_singleton_method(:root) { Pathname.new(gem_root) }
        run_generator %w[--skip-bundle]
        run_generator %w[--skip-bundle]

        assert_file "app/assets/tailwind/poetry/agent.css", /tool-form-active/
        assert_file "app/assets/tailwind/application.css" do |entry|
          assert_equal 1, entry.scan(InstallGenerator::AGENT_LINE).size, "once, layered"
          lines = entry.lines.map(&:strip)

          assert_operator lines.index(InstallGenerator::AGENT_LINE), :<, lines.index(%(@import "./poetry/base.css";))
        end
      ensure
        Poetry::Agent.singleton_class.remove_method(:root)
        Poetry::Agent.send(:remove_const, :Engine) if defined?(Poetry::Agent::Engine)
      end
    end

    # The A2UI catalogs write their classes in the gem's Ruby. The gem is
    # not in this bundle, so a stand-in answers for it.
    def test_the_safelist_holds_the_a2ui_catalogs_classes_when_the_agent_gem_is_bundled
      Poetry::Agent.const_set(:Engine, Class.new)
      surfaces = Module.new { def self.class_candidates = %w[@2xl:grid-cols-4 flex-col] }
      Poetry::Agent.const_set(:A2UI, surfaces)
      run_generator %w[--skip-bundle]

      assert_file "app/assets/tailwind/poetry/safelist.txt", /^@2xl:grid-cols-4$/
    ensure
      Poetry::Agent.send(:remove_const, :A2UI) if surfaces
      Poetry::Agent.send(:remove_const, :Engine)
    end

    def test_agent_stylesheet_is_not_vendored_without_the_gem
      run_generator %w[--skip-bundle]

      assert_no_file "app/assets/tailwind/poetry/agent.css"
      assert_file "app/assets/tailwind/application.css" do |entry|
        refute_includes entry, "agent.css"
      end
    end

    def test_agent_runtime_is_not_registered_without_the_gem
      index = File.join(destination_root, "app/javascript/controllers/index.js")
      FileUtils.mkdir_p(File.dirname(index))
      File.write(index, %(import { application } from "controllers/application"\n))

      run_generator

      refute_includes File.read(index), "registerPoetryAgent"
    end

    def test_engine_mount_is_added_to_routes_once
      routes = File.join(destination_root, "config/routes.rb")
      FileUtils.mkdir_p(File.dirname(routes))
      File.write(routes, "Rails.application.routes.draw do\nend\n")

      run_generator
      run_generator
      content = File.read(routes)

      assert_equal 1, content.scan("mount Poetry::Ui::Engine").size, "mounted exactly once"
    end

    def test_a_stale_entry_gains_only_the_missing_lines_on_rerun
      entry = File.join(destination_root, InstallGenerator::TAILWIND_ENTRY)
      FileUtils.mkdir_p(File.dirname(entry))
      File.write(entry, %(@import "tailwindcss";\n@import "./poetry/tokens.css";\n@import "./poetry/theme.css";\n))

      run_generator
      content = File.read(entry)

      # The pre-layer tokens line is rewritten in place, not joined by a
      # second import (which would let the old unlayered one win again).
      assert_equal 0, content.scan('@import "./poetry/tokens.css";').size, "superseded line rewritten"
      assert_equal 1, content.scan('@import "./poetry/tokens.css" layer(theme);').size
      assert_equal 1, content.scan('@import "./poetry/theme.css";').size, "pre-existing line not duplicated"
      assert_equal 1, content.scan('@import "./poetry/animate.css";').size, "the upgrade path: new lines appended"
      assert_equal 1, content.lines.index { |line| line.include?("tokens.css") }, "rewritten where it stood"
    end

    def test_tokens_are_defaults_a_host_declaration_beats
      # The two halves of the precedence rule: the tokens import into a
      # cascade layer (a host :root declaration wins from either side of
      # the import) and the theme mapping is @theme default (a host @theme
      # key wins the same way). Without them the appended import took a
      # host's brand colors and its rounded-sm size over.
      run_generator

      assert_file "app/assets/tailwind/application.css", %r{^@import "\./poetry/tokens\.css" layer\(theme\);$}
      assert_file "app/assets/tailwind/poetry/theme.css", /^@theme inline default \{$/
    end

    def test_a_host_that_owns_a_token_name_keeps_it_in_the_compiled_build
      # Executed against the real compiler: the host declares --primary and
      # --radius-sm BEFORE the appended poetry imports, the form that used
      # to lose. The utilities must resolve to the host's values.
      entry = File.join(destination_root, InstallGenerator::TAILWIND_ENTRY)
      FileUtils.mkdir_p(File.dirname(entry))
      File.write(entry, <<~CSS)
        @import "tailwindcss";
        :root { --primary: rgb(255 0 0); }
        @theme { --radius-sm: 1px; --color-brand: rgb(0 0 255); --color-primary: var(--color-brand); }
      CSS
      FileUtils.mkdir_p(File.join(destination_root, "app/views"))
      File.write(File.join(destination_root, "app/views/probe.html"), %(<div class="rounded-sm bg-primary"></div>))
      run_generator

      compiled = compile_entry

      rounded = compiled[/\.rounded-sm\s*\{[^}]*\}/]

      assert rounded, "probe class missing from the build"
      assert_match(/1px|var\(--radius-sm\)/, rounded, "the host's radius must survive: #{rounded}")
      refute_match(/calc\(var\(--radius\)/, rounded, "poetry's default replaced the host's rounded-sm")
      assert_match(/--radius-sm:\s*1px/, compiled) if rounded.include?("var(--radius-sm)")
      bg = compiled[/\.bg-primary\s*\{[^}]*\}/]

      assert bg, "probe class missing from the build"
      assert_match(/var\(--color-primary\)|var\(--color-brand\)|rgb\(0 0 255\)/, bg,
                   "the host's @theme color must survive: #{bg}")
      refute_match(/var\(--primary\)/, bg, "poetry's default replaced the host's --color-primary")
      # The tokens ride the theme layer, so the host's unlayered :root wins the cascade.
      assert_match(/@layer theme\s*\{\s*:root\s*\{[^}]*--background:/m, compiled,
                   "poetry's tokens must sit inside @layer theme")
      assert_includes compiled, "--primary: rgb(255 0 0)", "the host's own :root declaration is kept"
    end

    def test_install_reports_the_host_s_token_collisions_without_blocking
      entry = File.join(destination_root, InstallGenerator::TAILWIND_ENTRY)
      FileUtils.mkdir_p(File.dirname(entry))
      File.write(entry, <<~CSS)
        @import "tailwindcss";
        :root {
          --accent: #ffd400;
          --brand: red;
        }
        @theme { --radius-sm: 1px; }
      CSS

      output = run_generator

      assert_match(/application\.css:3: --accent is yours, so it wins inside poetry's components too/, output)
      assert_match(/--radius-sm is yours/, output)
      refute_match(/--brand/, output, "only poetry's names are reported")
      assert_match(/2 poetry token name\(s\) are already declared/, output)
      assert_file "app/assets/tailwind/poetry/tokens.css", /--background:/
    end

    def test_no_preflight_writes_the_split_entry_and_vendors_the_floor_ahead_of_the_theme
      run_generator %w[--no-preflight --skip-bundle]

      assert_file "app/assets/tailwind/poetry/reset.css", /:where\(button\), :where\(input\)/
      assert_file "app/assets/tailwind/application.css" do |entry|
        assert_includes entry, %(@import "tailwindcss/utilities.css" layer(utilities);)
        refute_match(/^@import "tailwindcss";/, entry, "no preflight on a fresh --no-preflight entry")
        lines = entry.lines.map(&:strip)

        theme_at = lines.index(%(@import "./poetry/style-default.css" layer(base);))

        assert_operator lines.index(InstallGenerator::RESET_LINE), :<, theme_at, "the floor precedes the theme"
        assert_equal :floor, Poetry::Ui::ResetFloor.entry_state(entry)
      end
    end

    def test_a_plain_rerun_keeps_the_floor_once_installed
      run_generator %w[--no-preflight --skip-bundle]
      File.write(File.join(destination_root, InstallGenerator::RESET_FILE), "/* stale */\n")
      run_generator %w[--skip-bundle]

      assert_file "app/assets/tailwind/poetry/reset.css", /:where\(html\)/
      assert_file "app/assets/tailwind/application.css" do |entry|
        assert_equal 1, entry.scan(InstallGenerator::RESET_LINE).size
      end
    end

    def test_a_default_install_vendors_no_floor
      run_generator %w[--skip-bundle]

      assert_no_file "app/assets/tailwind/poetry/reset.css"
      assert_file "app/assets/tailwind/application.css" do |entry|
        assert_match(/^@import "tailwindcss";/, entry)
        refute_includes entry, "reset.css"
      end
    end

    def test_no_preflight_on_an_existing_entry_adds_the_floor_without_touching_the_tailwind_import
      entry = File.join(destination_root, InstallGenerator::TAILWIND_ENTRY)
      FileUtils.mkdir_p(File.dirname(entry))
      File.write(entry, Poetry::Ui::ResetFloor::NO_PREFLIGHT_ENTRY)
      run_generator %w[--no-preflight --skip-bundle]

      assert_file "app/assets/tailwind/application.css" do |content|
        assert content.start_with?(Poetry::Ui::ResetFloor::NO_PREFLIGHT_ENTRY), "the host's own import lines are kept"
        assert_equal 1, content.scan(InstallGenerator::RESET_LINE).size
      end
    end

    def test_install_warns_when_the_entry_has_neither_preflight_nor_the_floor
      entry = File.join(destination_root, InstallGenerator::TAILWIND_ENTRY)
      FileUtils.mkdir_p(File.dirname(entry))
      File.write(entry, Poetry::Ui::ResetFloor::NO_PREFLIGHT_ENTRY)
      output = run_generator %w[--skip-bundle]

      assert_match(/imports Tailwind without preflight and without poetry's reset floor/, output)
      # The warning never installs the floor by itself.
      assert_no_file "app/assets/tailwind/poetry/reset.css"
      refute_match(/without poetry's reset floor/, run_generator(%w[--no-preflight --skip-bundle]))
    end

    def test_a_no_preflight_entry_compiles_with_the_real_tailwind_binary
      run_generator %w[--no-preflight --skip-bundle]
      compiled = compile_entry

      assert_includes compiled, ":where(html)", "the floor is in the build"
      refute_match(/^\s*html, :host \{/, compiled, "preflight is not")
      assert_match(/\.cn-button[\s{,]/, compiled)
    end

    def test_install_stays_quiet_when_the_host_declares_no_poetry_name
      output = run_generator

      refute_match(/is yours, so it wins/, output)
    end

    # -- the --charts flag (cross-repo: poetry-charts) ----------------------
    #
    # poetry-charts is not in this gem's bundle, so the flag is tested
    # against a STUB carrying the two things the generator touches: the
    # Engine constant (the availability probe) and root (the stylesheet
    # source). The real-gem path is the fresh-app install proof's job.

    # Action View of either Rails generation: a specification stands in
    # for the loaded one for the length of the block, with herb among its
    # runtime dependencies (8.2 on) or without it (before). The suite runs
    # on both, so no test here reads the Rails it happens to be loaded on.
    # The shell the install was started from, with these variables set in it.
    def with_shell_env(extra)
      original = Bundler.method(:original_env)
      Bundler.define_singleton_method(:original_env) { original.call.merge(extra) }
      yield
    ensure
      Bundler.define_singleton_method(:original_env, original)
    end

    def with_action_view(herb:)
      real = Gem.loaded_specs.fetch("actionview")
      Gem.loaded_specs["actionview"] = Gem::Specification.new do |spec|
        spec.name = "actionview"
        spec.version = herb ? "8.2.0" : "8.1.0"
        real.runtime_dependencies.each do |dependency|
          spec.add_dependency dependency.name, *dependency.requirement.as_list unless dependency.name == "herb"
        end
        spec.add_dependency "herb", ">= 0.10" if herb
      end
      yield
    ensure
      Gem.loaded_specs["actionview"] = real
    end

    CHARTS_CSS_MARKER = "@keyframes poetry-chart-line-draw"

    def with_charts_stub
      # A folder per process: workers running this at once would otherwise
      # write the stylesheet while another reads it.
      root = Pathname.new(File.expand_path("../tmp/charts-stub/process-#{Process.pid}", __dir__))
      FileUtils.mkdir_p(root.join("app/assets/stylesheets"))
      FileUtils.mkdir_p(root.join("themes"))
      root.join("app/assets/stylesheets/poetry-charts.css")
          .write("#{CHARTS_CSS_MARKER} { to { stroke-dashoffset: 0; } }\n")
      root.join("themes/default.css").write(".cn-chart-tick { @apply fill-muted-foreground; }\n")

      charts = Module.new do
        const_set(:Engine, Class.new)
        define_singleton_method(:root) { root }
      end
      Poetry.const_set(:Charts, charts)
      yield
    ensure
      Poetry.send(:remove_const, :Charts) if Poetry.const_defined?(:Charts, false)
      FileUtils.rm_rf(root) if root
    end

    # The charts and motion stylesheets installed with their gems gone from
    # the bundle: each is noted, and left as it is.
    def test_a_stylesheet_whose_gem_left_the_bundle_is_noted_and_left
      styles = { "charts" => "poetry-charts", "motion" => "poetry-motion" }
      styles.each_key do |name|
        FileUtils.mkdir_p(File.join(destination_root, "app/assets/tailwind/poetry"))
        File.write(File.join(destination_root, "app/assets/tailwind/poetry/#{name}.css"), "/* mine */\n")
      end

      output = run_generator %w[--skip-bundle]

      styles.each do |name, gem|
        assert_match(%r{poetry/#{name}\.css is installed but #{gem} is not in the bundle}, output)
        assert_equal "/* mine */\n", File.read(File.join(destination_root, "app/assets/tailwind/poetry/#{name}.css"))
      end
    end

    def test_charts_flag_copies_the_motion_stylesheet_and_registers_once
      index = File.join(destination_root, "app/javascript/controllers/index.js")
      FileUtils.mkdir_p(File.dirname(index))
      File.write(index, "import { application } from \"controllers/application\"\n")

      with_charts_stub do
        run_generator %w[--charts]
        run_generator %w[--charts]
      end

      assert_file "app/assets/tailwind/poetry/charts.css", /#{Regexp.escape(CHARTS_CSS_MARKER)}/o
      assert_file "app/assets/tailwind/poetry/style-charts.css", /cn-chart-tick/
      entry = File.read(File.join(destination_root, InstallGenerator::TAILWIND_ENTRY))

      assert_equal 1, entry.scan('@import "./poetry/charts.css";').size, "entry line appended exactly once"
      assert_equal 1, entry.scan('@import "./poetry/style-charts.css" layer(base);').size
      content = File.read(index)

      assert_equal 1, content.scan("registerPoetryChartsControllers(application)").size
      assert_includes content, %(import { registerPoetryChartsControllers } from "@poetry/charts")
    end

    def test_charts_are_remembered_by_the_vendored_file_on_a_plain_rerun_and_a_theme_switch
      with_charts_stub do
        run_generator %w[--charts --skip-bundle]
        File.write(File.join(destination_root, "app/assets/tailwind/poetry/charts.css"), "/* stale */\n")
        File.write(File.join(destination_root, "app/assets/tailwind/poetry/style-charts.css"), "/* stale */\n")

        run_generator %w[--skip-bundle]

        assert_file "app/assets/tailwind/poetry/charts.css", /#{Regexp.escape(CHARTS_CSS_MARKER)}/o
        assert_file "app/assets/tailwind/poetry/style-charts.css", /cn-chart-tick/
        Poetry::Charts.root.join("themes/vega.css").write(".cn-chart-tick { @apply fill-primary; }\n")
        begin
          run_generator %w[--theme vega --skip-bundle]

          # (a theme switch swaps the chart fragment too)
          assert_file "app/assets/tailwind/poetry/style-charts.css", /fill-primary/
          assert_file "app/assets/tailwind/poetry/style-default.css", /poetry vega theme/
        ensure
          Poetry::Charts.root.join("themes/vega.css").delete # the stub is shared
        end
      end
    end

    # -- the --motion flag (cross-repo: poetry-motion), stubbed like charts --

    MOTION_CSS_MARKER = "--motion-duration-fast: 150ms;"

    def with_motion_stub
      # A folder per process: workers running this at once would otherwise
      # write the stylesheet while another reads it.
      root = Pathname.new(File.expand_path("../tmp/motion-stub/process-#{Process.pid}", __dir__))
      FileUtils.mkdir_p(root.join("app/assets/stylesheets"))
      root.join("app/assets/stylesheets/poetry-motion.css").write(":root { #{MOTION_CSS_MARKER} }\n")

      motion = Module.new do
        const_set(:Engine, Class.new)
        define_singleton_method(:root) { root }
      end
      Poetry.const_set(:Motion, motion)
      yield
    ensure
      Poetry.send(:remove_const, :Motion) if Poetry.const_defined?(:Motion, false)
      FileUtils.rm_rf(root) if root
    end

    def test_motion_flag_copies_the_tokens_and_registers_once
      index = File.join(destination_root, "app/javascript/controllers/index.js")
      FileUtils.mkdir_p(File.dirname(index))
      File.write(index, "import { application } from \"controllers/application\"\n")

      with_motion_stub do
        run_generator %w[--motion --skip-bundle]
        run_generator %w[--motion --skip-bundle]
      end

      assert_file "app/assets/tailwind/poetry/motion.css", /#{Regexp.escape(MOTION_CSS_MARKER)}/o
      entry = File.read(File.join(destination_root, InstallGenerator::TAILWIND_ENTRY))

      assert_equal 1, entry.scan('@import "./poetry/motion.css";').size, "entry line appended exactly once"
      content = File.read(index)

      assert_equal 1, content.scan("registerPoetryMotionControllers(application)").size
      assert_includes content, %(import { registerPoetryMotionControllers } from "@poetry/motion")
    end

    def test_motion_is_remembered_by_the_vendored_file_on_a_plain_rerun
      with_motion_stub do
        run_generator %w[--motion --skip-bundle]
        File.write(File.join(destination_root, "app/assets/tailwind/poetry/motion.css"), "/* stale */\n")

        run_generator %w[--skip-bundle]
      end

      assert_file "app/assets/tailwind/poetry/motion.css", /#{Regexp.escape(MOTION_CSS_MARKER)}/o
    end

    def test_motion_without_the_gem_fails_before_any_file_lands
      error = assert_raises(Thor::Error) { run_generator %w[--motion --skip-bundle], debug: true }

      assert_includes error.message, %(gem "poetry-motion")
      assert_no_file "app/assets/tailwind/poetry/tokens.css"
    end

    def test_a_superseded_tokens_line_converges_however_it_was_written
      { "crlf" => "@import \"./poetry/tokens.css\";\r\n",
        "comment" => "@import \"./poetry/tokens.css\"; /* poetry tokens */\n",
        "indent" => "  @import \"./poetry/tokens.css\";\n" }.each do |label, line|
        prepare_destination
        entry = File.join(destination_root, InstallGenerator::TAILWIND_ENTRY)
        FileUtils.mkdir_p(File.dirname(entry))
        File.write(entry, "@import \"tailwindcss\";\n#{line}@import \"./poetry/theme.css\";\n")

        run_generator %w[--skip-bundle]
        run_generator %w[--skip-bundle]

        text = File.read(entry)

        assert_equal 1, text.scan(%r{@import "\./poetry/tokens\.css"}).size, "#{label}: one tokens import"
        assert_includes text, %(@import "./poetry/tokens.css" layer(theme);), label
        assert_includes text, "layer(theme);\r\n", "crlf: the line keeps its ending" if label == "crlf"
      end
    end

    def test_skills_refresh_without_a_prompt_and_skip_keeps_a_hand_edit
      run_generator %w[--skip-bundle]
      skill = File.join(destination_root, ".claude/skills/poetry/SKILL.md")
      File.write(skill, "# mine\n")

      output = run_generator %w[--skip-bundle]

      refute_match(/Overwrite/, output, "no interactive question on an upgrade")
      assert_file ".claude/skills/poetry/SKILL.md", /^name: poetry$/
      File.write(skill, "# mine\n")
      run_generator %w[--skip-bundle --skip]

      assert_equal "# mine\n", File.read(skill), "--skip keeps the hand edit"
    end

    def test_install_sees_herb_in_every_eval_gemfile_spelling
      { "join" => %(eval_gemfile File.join(__dir__, "Gemfile.shared")\n),
        "parens" => %(eval_gemfile("Gemfile.shared")\n),
        "interpolated" => %(eval_gemfile "\#{__dir__}/Gemfile.shared"\n) }.each do |label, line|
        prepare_destination
        File.write(File.join(destination_root, "Gemfile"), %(source "https://rubygems.org"\n#{line}))
        File.write(File.join(destination_root, "Gemfile.shared"), %(gem "herb", ">= 0.10.3", require: false\n))

        run_generator %w[--skip-bundle]

        refute_match(/gem "herb", group: :development/, File.read(File.join(destination_root, "Gemfile")), label)
      end
    end

    def test_agents_markers_are_checked_kept_in_their_line_endings_and_never_swallow_host_text
      run_generator %w[--skip-bundle]
      path = File.join(destination_root, "AGENTS.md")
      section = File.read(path)[/#{Regexp.escape(Generators::AgentsSection::BEGIN_MARKER)}.*?#{Regexp.escape(Generators::AgentsSection::END_MARKER)}/mo]

      File.write(path, "# App\n\n#{Generators::AgentsSection::BEGIN_MARKER}\nzz-stale-zz\n")
      stderr = capture(:stderr) { run_generator %w[--skip-bundle] }

      assert_match(/without/, stderr, "a begin marker without its end is an error, not a silent no-op")
      assert_includes File.read(path), "zz-stale-zz", "nothing rewritten"
      File.write(path, "# App\r\n\r\nabove\r\n\r\n#{section.gsub("\n", "\r\n")}\r\n\r\nbelow\r\n")
      output = run_generator %w[--skip-bundle]

      assert_match(/identical\s+AGENTS\.md/, output)
      File.write(path, "# App\r\n\r\n#{Generators::AgentsSection::BEGIN_MARKER}\r\nzz-stale-zz\r\n#{Generators::AgentsSection::END_MARKER}\r\nbelow\r\n")
      run_generator %w[--skip-bundle]
      text = File.read(path)

      refute_includes text, "zz-stale-zz"
      assert_includes text, "## Building UI with Poetry", "refreshed"
      refute_match(/[^\r]\n/, text, "the file keeps its CRLF endings throughout")
      File.write(path, "#{section}\nhost text between\n#{section}\n")
      run_generator %w[--skip-bundle]

      assert_includes File.read(path), "host text between", "the first section is replaced, host text between two stays"
    end

    def test_charts_flag_without_the_gem_fails_fast_before_any_file_lands
      # Thor rescues its own error class inside .start (prints, aborts the
      # command chain), so the observable contract is the stderr hint plus
      # the abort - no install work lands.
      stderr = capture(:stderr) { run_generator %w[--charts] }

      assert_match(/gem "poetry-charts"/, stderr)
      assert_no_file "app/assets/tailwind/poetry/tokens.css" # nothing half-installed
      assert_no_file "app/assets/tailwind/poetry/charts.css"
    end

    def test_without_the_flag_charts_wiring_stays_out
      with_charts_stub { run_generator }

      assert_no_file "app/assets/tailwind/poetry/charts.css"
      entry = File.read(File.join(destination_root, InstallGenerator::TAILWIND_ENTRY))

      refute_includes entry, "charts.css", "charts wiring is opt-in even with the gem present"
    end

    # -- the --theme flag (install-time theme selection) --------------------

    def test_unknown_theme_fails_fast_before_any_file_lands
      stderr = capture(:stderr) { run_generator %w[--theme nope] }

      assert_match(/unknown poetry theme "nope"/, stderr)
      shipped = Dir[Poetry::Ui.root.join("themes/*.css").to_s].map { |path| File.basename(path, ".css") }.sort

      assert_includes stderr, "poetry-ui ships: #{shipped.join(", ")}", "the error names the shipped themes"
      assert_no_file "app/assets/tailwind/poetry/tokens.css" # nothing half-installed
    end

    def test_theme_default_is_the_implicit_choice
      run_generator

      assert_file "app/assets/tailwind/poetry/style-default.css", /poetry default theme/
    end

    def test_theme_vega_fills_the_same_slot_and_switching_back_is_an_explicit_rerun
      stdout = run_generator %w[--theme vega]

      # The name never says which theme fills the slot, so the install does.
      assert_match(%r{"vega" fills app/assets/tailwind/poetry/style-default\.css}, stdout)
      # The SLOT filename never changes - only the content swaps.
      assert_file "app/assets/tailwind/poetry/style-default.css", /poetry vega theme/
      assert_file "app/assets/tailwind/poetry/style-default.css", /rounded-4xl/
      entry = File.read(File.join(destination_root, InstallGenerator::TAILWIND_ENTRY))

      assert_equal 1, entry.scan('@import "./poetry/style-default.css" layer(base);').size

      run_generator %w[--theme default] # switching is EXPLICIT: same slot, overwritten in place

      assert_file "app/assets/tailwind/poetry/style-default.css", /poetry default theme/
      entry = File.read(File.join(destination_root, InstallGenerator::TAILWIND_ENTRY))

      assert_equal 1, entry.scan('@import "./poetry/style-default.css" layer(base);').size,
                   "switching themes never accretes entry lines"
    end

    def test_force_rerun_never_rewrites_host_owned_files_but_refreshes_vendored_ones
      run_generator %w[--skip-bundle]
      manifest = File.join(destination_root, "config/poetry_components.yml")
      File.write(manifest,
                 "components: {}\noverrides:\n  - path: app/assets/tailwind/mine.css\n    " \
                 "reason: declared on purpose\n")
      initializer = File.join(destination_root, "config/initializers/poetry.rb")
      File.write(initializer, "Poetry::Core::Config.current.icon_library = :heroicons\n")
      base = File.join(destination_root, "app/assets/tailwind/poetry/base.css")
      File.write(base, "@layer base { body { color: red; } }\n")
      typeset = File.join(destination_root, "app/assets/tailwind/poetry/typeset.css")
      File.write(typeset, ".typeset { color: red; }\n")
      safelist = File.join(destination_root, "app/assets/tailwind/poetry/safelist.txt")
      File.write(safelist, "stale\n")

      run_generator %w[--skip-bundle --force]

      assert_file "config/poetry_components.yml", /declared on purpose/
      assert_file "config/initializers/poetry.rb", /heroicons/
      assert_file "app/assets/tailwind/poetry/base.css", /color: red/
      assert_file "app/assets/tailwind/poetry/typeset.css", /color: red/
      assert_file "app/assets/tailwind/poetry/safelist.txt" do |text|
        refute_equal "stale\n", text, "a vendored artifact refreshes"
      end
    end

    def test_rerun_without_the_flag_keeps_the_installed_theme
      run_generator %w[--theme vega]

      # The upgrade path: bundle update + plain re-run must refresh
      # the vendored files WITHOUT swapping the app's design.
      stdout = run_generator

      assert_file "app/assets/tailwind/poetry/style-default.css", /poetry vega theme/
      assert_match(/keeping installed theme "vega"/, stdout)
      refute_match(/fills app/, stdout, "a plain re-run reports the kept theme once, not twice")
    end

    def test_unidentifiable_slot_falls_back_to_default_with_a_warning
      run_generator %w[--theme vega]
      File.write(File.join(destination_root, "app/assets/tailwind/poetry/style-default.css"),
                 "/* my hand-rolled theme */\n.cn-button { color: red }\n")

      stdout = run_generator

      assert_match(/could not identify the installed theme/, stdout)
      assert_file "app/assets/tailwind/poetry/style-default.css", /poetry default theme/
    end

    def test_charts_gem_missing_the_requested_theme_fails_fast
      # The stub ships only themes/default.css - poetry-ui has vega, the
      # charts side does not: the install must fail before any file lands.
      stderr = with_charts_stub { capture(:stderr) { run_generator %w[--charts --theme vega] } }

      assert_match(/poetry-charts does not ship theme "vega"/, stderr)
      assert_no_file "app/assets/tailwind/poetry/tokens.css"
      assert_no_file "app/assets/tailwind/poetry/style-charts.css"
    end

    # --- what an install says, and what a rerun leaves alone ---

    # The files of a Rails app the install reads and extends.
    def write_app_files
      {
        "config/routes.rb" => "Rails.application.routes.draw do\nend\n",
        "config/importmap.rb" => %(pin "application"\n),
        "app/javascript/application.js" => %(import "@hotwired/turbo-rails"\n),
        "app/javascript/controllers/index.js" => %(import { application } from "controllers/application"\n),
        ".gitignore" => "/tmp\n",
        "config/ci.rb" => CI_FILE
      }.each do |relative, content|
        path = File.join(destination_root, relative)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, content)
      end
    end

    # poetry-agent stood in for: its engine constant and a root holding its
    # stylesheet.
    def with_agent_stub
      Dir.mktmpdir do |gem_root|
        FileUtils.mkdir_p(File.join(gem_root, "app/assets/stylesheets"))
        File.write(File.join(gem_root, "app/assets/stylesheets/poetry-agent.css"), ":where(form:tool-form-active) {}\n")
        Poetry::Agent.const_set(:Engine, Class.new)
        Poetry::Agent.define_singleton_method(:root) { Pathname.new(gem_root) }
        yield
      ensure
        Poetry::Agent.singleton_class.remove_method(:root) if Poetry::Agent.singleton_class.method_defined?(:root)
        Poetry::Agent.send(:remove_const, :Engine) if Poetry::Agent.const_defined?(:Engine, false)
      end
    end

    # poetry-charts, poetry-motion and poetry-agent bundled, as stubs.
    def with_every_optional_gem(&)
      with_charts_stub { with_motion_stub { with_agent_stub(&) } }
    end

    # Installed a second time over an app with every file it extends, the
    # install adds nothing and says nothing of a line it would have added
    # (Thor's own guard against a second copy prints "unchanged").
    def test_a_second_install_adds_nothing_and_says_nothing_of_it
      write_app_files
      second = with_active_storage_engine do
        with_island_engine do
          run_generator %w[--no-preflight --skip-bundle]
          run_generator %w[--skip-bundle]
        end
      end

      refute_match(/^\s*(unchanged|gsub|route|conflict)\s/, second)
      assert_match(%r{skip\s+config/ci\.rb already runs poetry:check}, second)
    end

    # The files the install vendors are poetry's: a rerun puts back every
    # one the app edited, says so, and asks nothing.
    def test_a_rerun_puts_back_every_vendored_file_without_asking
      vendored = %w[tokens theme animate utilities aliases style-default reset charts style-charts motion agent]
                 .map { |name| "app/assets/tailwind/poetry/#{name}.css" } << "app/assets/tailwind/poetry/safelist.txt"
      with_every_optional_gem do
        run_generator %w[--charts --motion --no-preflight --skip-bundle]
        installed = vendored.to_h { |relative| [relative, File.read(File.join(destination_root, relative))] }
        vendored.each { |relative| File.write(File.join(destination_root, relative), "/* edited */\n") }
        output = Timeout.timeout(60) { run_generator %w[--skip-bundle] }

        refute_match(/conflict/, output)
        vendored.each do |relative|
          assert_match(/force\s+#{Regexp.escape(relative)}/, output)
          assert_equal installed[relative], File.read(File.join(destination_root, relative)), relative
        end
      end
    end

    # The CI answer is written when it is said and differs from the one on
    # record, and without a word; a run that says nothing writes none, and
    # a manifest already holding the answer is left as the app wrote it.
    def test_the_ci_answer_is_written_only_when_said_and_changed_and_silently
      run_generator %w[--skip-bundle]

      refute manifest.key?("ci"), "nothing said, nothing written"

      output = Timeout.timeout(60) { run_generator %w[--skip-ci --skip-bundle] }

      assert_same false, manifest["ci"]
      refute_match(%r{(force|conflict)\s+config/poetry_components\.yml}, output)
      refute_match(/Overwrite/, output)

      # A write would put the key's line down again, without its comment.
      ours = "# ours\ncomponents: {}\nci: false # said in March\n"
      File.write(File.join(destination_root, "config/poetry_components.yml"), ours)
      run_generator %w[--skip-ci --skip-bundle]

      assert_equal ours, File.read(File.join(destination_root, "config/poetry_components.yml"))
    end

    # An answer that differs from the one on record goes where that one
    # stood, and the editors go after the last line: every other line of a
    # manifest with comments stays as the app wrote it.
    def test_the_ci_answer_and_the_editors_are_written_into_a_manifest_with_comments_and_the_rest_is_kept
      ours = "# ours\nci: true\n\n# nothing copied in yet\ncomponents: {} # so far\n"
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/poetry_components.yml"), ours)
      output = Timeout.timeout(60) { run_generator %w[--skip-ci --skip-bundle --editor none] }

      assert_equal "# ours\nci: false\n\n# nothing copied in yet\ncomponents: {} # so far\neditors: []\n",
                   File.read(File.join(destination_root, "config/poetry_components.yml"))
      refute_match(/Overwrite/, output)
    end

    # Where the app has no controllers index or importmap, each gem's
    # wiring says what to do by hand, and the install ends on its notes.
    def test_an_app_without_a_controllers_index_or_importmap_is_told_what_to_wire
      output = with_every_optional_gem do
        with_active_storage_engine { with_island_engine { run_generator %w[--charts --motion --skip-bundle] } }
      end

      ["no app/javascript/controllers/index.js - register poetry's controllers yourself",
       "no app/javascript/controllers/index.js - register the chart controllers yourself",
       "no app/javascript/controllers/index.js - register the motion controllers yourself",
       "no app/javascript/controllers/index.js - register the island controller yourself",
       "no config/importmap.rb - serve @rails/activestorage from your bundler",
       "no config/importmap.rb - serve your islands from your bundler",
       "dark mode: render <%= poetry_color_scheme_script %> in your layout <head>",
       "optimistic forms: call <%= turbo_refreshes_with(method: :morph, scroll: :preserve) %>"].each do |note|
        assert_includes output, note
      end
    end

    # A stylesheet installed with a gem whose module is there without a
    # root (a partial or stubbed gem) is noted and left.
    def test_a_gem_module_without_a_root_is_noted_and_its_stylesheet_left
      %w[charts motion].each do |name|
        FileUtils.mkdir_p(File.join(destination_root, "app/assets/tailwind/poetry"))
        File.write(File.join(destination_root, "app/assets/tailwind/poetry/#{name}.css"), "/* mine */\n")
      end
      Poetry.const_set(:Charts, Module.new)
      Poetry.const_set(:Motion, Module.new { const_set(:Engine, Class.new) })
      output = run_generator %w[--skip-bundle]

      assert_includes output, "poetry/charts.css is installed but poetry-charts is not in the bundle"
      assert_includes output, "poetry/motion.css is installed but poetry-motion is not in the bundle"
    ensure
      Poetry.send(:remove_const, :Charts) if Poetry.const_defined?(:Charts, false)
      Poetry.send(:remove_const, :Motion) if Poetry.const_defined?(:Motion, false)
    end

    # Over an entry that keeps preflight, with no poetry token name of the
    # app's and no motion, the install warns of nothing.
    def test_an_install_over_an_entry_with_preflight_warns_of_nothing
      entry = File.join(destination_root, "app/assets/tailwind/application.css")
      FileUtils.mkdir_p(File.dirname(entry))
      File.write(entry, %(@import "tailwindcss";\n))
      output = run_generator %w[--skip-bundle]

      refute_match(/without poetry's reset floor/, output)
      refute_includes output, "none of your stylesheets declare a poetry token name"
      refute_match(/motion\.css is installed/, output)
    end

    # The theme is named when an install chooses it: the first, and one
    # that switches; a plain rerun keeping the default names none.
    def test_the_theme_is_named_when_it_is_chosen_and_not_when_it_is_kept
      first = run_generator %w[--skip-bundle]

      assert_match(%r{theme\s+"default" fills app/assets/tailwind/poetry/style-default\.css}, first)
      refute_match(/^\s*theme\s/, run_generator(%w[--skip-bundle]))
      assert_match(/theme\s+"vega" fills/, run_generator(%w[--theme vega --skip-bundle]))
    end

    # Without --charts, a charts gem that ships no such theme is no reason
    # to refuse it.
    def test_a_theme_the_charts_gem_lacks_is_fine_without_the_charts_flag
      stderr = with_charts_stub { capture(:stderr) { run_generator %w[--theme vega --skip-bundle] } }

      refute_match(/does not ship theme/, stderr)
      assert_file "app/assets/tailwind/poetry/style-default.css", /vega/
    end

    # With no Action View among the loaded gems, herb is not taken to come
    # with it.
    def test_herb_is_added_where_action_view_is_not_among_the_loaded_gems
      File.write(File.join(destination_root, "Gemfile"), %(gem "rails"\n))
      real = Gem.loaded_specs.delete("actionview")
      output = run_generator %w[--skip-bundle]

      refute_match(/herb comes with Action View/, output)
      assert_match(/gem "herb"/, File.read(File.join(destination_root, "Gemfile")))
    ensure
      Gem.loaded_specs["actionview"] = real
    end

    # The herb check reads past eval_gemfile lines it cannot follow (a path
    # held in a variable, a file that is not there) and reads the default
    # an environment variable's name comes before.
    def test_the_herb_check_reads_past_eval_gemfile_lines_it_cannot_follow
      File.write(File.join(destination_root, "Gemfile.shared"), %(gem "herb"\n))
      File.write(File.join(destination_root, "Gemfile"),
                 %(gem "rails"\neval_gemfile shared\neval_gemfile "Gemfile.gone"\n) +
                 %(eval_gemfile ENV.fetch("SHARED_GEMFILE", "Gemfile.shared")\n))
      output = with_action_view(herb: false) { run_generator %w[--skip-bundle] }

      assert_includes output, "herb is already in the Gemfile"
    end

    # Herb is fetched by a bundle install, unless the run skips it, and
    # then the run says what is left to do. (Rails' run_generator skips the
    # bundle unless a test says --no-skip-bundle; a pretend run prints the
    # command without running it.)
    def test_herb_is_fetched_by_a_bundle_install_unless_the_run_skips_it
      gemfile = File.join(destination_root, "Gemfile")
      with_action_view(herb: false) do
        File.write(gemfile, %(gem "rails"\n))

        assert_includes run_generator(%w[--skip-bundle]),
                        "run `bundle install` to fetch herb before `bin/rails poetry:check`"

        prepare_destination
        File.write(gemfile, %(gem "rails"\n))

        assert_match(/run\s+bundle install/, run_generator(%w[--no-skip-bundle --pretend]))
      end
    end

    def test_an_app_with_both_spec_and_test_folders_gets_the_check_as_a_test
      %w[spec test].each { |folder| FileUtils.mkdir_p(File.join(destination_root, folder)) }
      run_generator %w[--skip-bundle]

      assert_file "test/poetry_check_test.rb"
      assert_no_file "spec/poetry_check_spec.rb"
    end

    def test_a_ci_file_without_a_rails_tests_step_is_told_where_the_check_goes
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/ci.rb"), %(CI.run do\n  step "Setup", "bin/setup"\nend\n))
      output = run_generator %w[--skip-bundle]

      assert_includes output,
                      %(add `#{InstallGenerator::CI_STEP}` to config/ci.rb (no "Tests: Rails" step to place it by))
    end

    # poetry-agent's root without its engine is not the gem in the bundle.
    def test_the_agent_stylesheet_waits_for_the_engine_not_a_root
      Dir.mktmpdir do |gem_root|
        FileUtils.mkdir_p(File.join(gem_root, "app/assets/stylesheets"))
        File.write(File.join(gem_root, "app/assets/stylesheets/poetry-agent.css"), ":where(form:tool-form-active) {}\n")
        Poetry::Agent.define_singleton_method(:root) { Pathname.new(gem_root) }
        run_generator %w[--skip-bundle]

        assert_no_file "app/assets/tailwind/poetry/agent.css"
      ensure
        Poetry::Agent.singleton_class.remove_method(:root)
      end
    end

    # A pretend install never writes the Tailwind entry, so the reset
    # floor's line goes before an anchor in a file that is not there.
    def test_a_pretend_install_with_the_reset_floor_over_a_new_app_writes_nothing
      output = run_generator %w[--no-preflight --pretend]

      assert_match(%r{create\s+app/assets/tailwind/poetry/reset\.css}, output)
      assert_no_file "app/assets/tailwind/application.css"
      assert_no_file "app/assets/tailwind/poetry/reset.css"
    end

    # The islands folder's keep file is the app's once there.
    def test_an_islands_keep_file_the_app_wrote_is_left_as_it_is
      keep = File.join(destination_root, "app/javascript/islands/.keep")
      FileUtils.mkdir_p(File.dirname(keep))
      File.write(keep, "mine\n")
      Timeout.timeout(60) { with_island_engine { run_generator %w[--skip-bundle] } }

      assert_equal "mine\n", File.read(keep)
    end

    private

    # Runs the real Tailwind binary over the generated entry and returns
    # the build (an entry that fails to compile fails the test).
    def compile_entry
      require "open3"
      require "tailwindcss/ruby"

      Dir.chdir(destination_root) do
        FileUtils.mkdir_p("tmp")
        _out, err, status = Open3.capture3(
          Tailwindcss::Ruby.executable,
          "-i", "app/assets/tailwind/application.css", "-o", "tmp/compiled.css"
        )

        assert_predicate status, :success?, "the generated Tailwind entry failed to compile:\n#{err}"
        File.read("tmp/compiled.css")
      end
    end
  end
end
