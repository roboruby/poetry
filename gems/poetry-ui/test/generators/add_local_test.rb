# frozen_string_literal: true

require "timeout"
require "test_helper"
require "rails/generators/test_case"
require "generators/poetry/add/add_generator"

module Poetry
  # bin/rails g poetry:add for what the gems ship: the components with
  # their dependencies, the blocks and the recipes, and the record of each.
  class AddLocalTest < Rails::Generators::TestCase
    tests Poetry::AddGenerator
    destination File.expand_path("../tmp/add-local-dest", __dir__)
    setup :prepare_destination

    def manifest
      YAML.safe_load_file(File.join(destination_root, "config/poetry_components.yml"))
    end

    # A dependency two components share is copied once and the record
    # written once, and the run says what a copy asks of a running server.
    def test_a_shared_dependency_is_copied_once
      output = run_generator %w[dialog]

      assert_file "app/components/poetry/ui/icon/component.rb"
      refute_match(/identical/, output)
      assert_equal 1, output.scan("config/poetry_components.yml").size
      assert_match(/note\s+restart your server so the local copies take precedence over the gem$/, output)
    end

    # A component on record keeps its record when it is added again: the
    # record names the version its files were copied from. The run
    # rewrites its own record without asking.
    def test_a_component_on_record_keeps_its_record
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/poetry_components.yml"),
                 YAML.dump("components" => { "icon" => { "version" => "0.1.0" } }))

      output = run_generator %w[button]

      assert_equal({ "version" => "0.1.0" }, manifest.dig("components", "icon"))
      assert_equal Poetry::Ui::VERSION, manifest.dig("components", "button", "version")
      refute_match(/conflict/, output)
    end

    # A block and a recipe copy no component: none on record, no word of a
    # restart, and no routes named for a recipe that needs none.
    def test_a_block_and_a_recipe_copy_no_component
      output = run_generator %w[app-shell agent-embed]

      assert_file "app/views/blocks/_app_shell.html.erb"
      assert_file "app/javascript/controllers/agent_demo_controller.js"
      refute manifest.key?("components"), "no component is on record"
      refute_match(/restart your server/, output)
      refute_match(/^ *note *$/, output, "a recipe without routes names none")
    end

    # Unknown names stop the run before anything lands; the hint names the
    # first of them.
    def test_unknown_names_stop_the_run_and_the_hint_names_the_first
      error = assert_raises(ArgumentError) { run_generator %w[sparkles glitter] }

      assert_equal "unknown component(s): sparkles, glitter - for a community item, add it as @poetry/sparkles",
                   error.message
      assert_no_file "config/poetry_components.yml"
    end

    def test_add_recipe_installs_files_blocks_and_manifest_entry
      run_generator ["screen-settings"]

      assert_file "app/controllers/settings_controller.rb", /class SettingsController/
      assert_file "app/views/settings/show.html.erb", %r{render "blocks/page_header"}
      assert_file "test/integration/settings_show_test.rb", /Usage-based billing/
      # registryDependencies pull the composed blocks through the block path
      assert_file "app/views/blocks/_page_header.html.erb"
      assert_file "app/views/blocks/_section_card.html.erb"
      assert_file "app/views/blocks/_destructive_panel.html.erb"
      assert_file "config/poetry_components.yml" do |manifest|
        assert_includes YAML.safe_load(manifest)["recipes"].keys, "screen-settings"
      end
    end

    # The chat slice: the controller, its views and both tests land, the
    # block comes with its locals intact (the screen passes them), and the
    # routes the slice needs are named at the end of the run.
    def test_add_screen_chat_installs_the_slice_its_block_and_names_the_routes
      output = run_generator ["screen-chat"]

      assert_file "app/controllers/chats_controller.rb", /class ChatsController/
      assert_file "app/views/chats/show.html.erb", %r{render "blocks/chat", url: chat_path, stop_url: stop_chat_path}
      assert_file "app/views/chats/_message.html.erb", /poetry_message_scroller_item/
      assert_file "test/controllers/chats_controller_test.rb", /post chat_path/
      assert_no_file "test/system/chat_test.rb"
      assert_file "app/views/blocks/_chat.html.erb" do |block|
        assert_match(/locals: \(url: "#", stop_url: nil, status: :idle, rows: nil, new_chat_url: "\?new"\)/, block)
        assert_match(/poetry_composer\(id: "chat", url: url, status: status, stop_url: stop_url/, block)
      end
      assert_match(/Add `resource :chat, only: %i\[show create\] do post :stop end` to routes/, output)
    end

    # The RubyLLM slice: every file lands where Rails looks for it, the
    # block comes with it, and the run ends on the routes to add.
    def test_add_screen_chat_ruby_llm_installs_the_slice_and_names_the_routes
      output = run_generator ["screen-chat-ruby-llm"]

      assert_file "app/controllers/chats_controller.rb", /chat\.begin_turn!/
      assert_file "app/controllers/messages_controller.rb", /head\(:conflict\) if @chat\.responding\?/
      assert_file "app/jobs/chat_response_job.rb", /rescue RubyLLM::CancelledError/
      assert_file "app/models/concerns/chat_turn.rb", /module ChatTurn/
      assert_file "app/models/chat_stream.rb", /class ChatStream/
      assert_file "app/models/concerns/chat_turn.rb", /g migration AddRespondingSinceToChats responding_since:datetime/
      assert_no_directory "db/migrate"
      assert_file "app/views/chats/show.html.erb", /turbo_stream_from @chat/
      assert_file "app/views/chats/new.html.erb", /rows: nil/
      assert_file "app/views/messages/_message.html.erb" do |row|
        assert_match(/poetry_markdown\(text: written, streaming: true, heading_level: 3\)/, row)
        assert_match(/poetry_markdown\(text: marked, sources: sources, heading_level: 3\)/, row)
        assert_match(/g migration AddNoteAndFeedbackToMessages note:string feedback:string/, row)
      end
      assert_file "app/views/messages/_feedback.html.erb", /poetry_toggle\(pressed: chosen/
      assert_no_file "app/views/messages/_note.html.erb"
      assert_file "app/views/blocks/_chat.html.erb", /local_assigns\.key\?\(:rows\)/
      assert_file "test/controllers/chats_controller_test.rb"
      assert_file "test/jobs/chat_response_job_test.rb", /class ScriptedProvider < RubyLLM::Provider/
      assert_includes output, "Add `resources :chats, only: %i[new create show] do post :stop, on: :member; " \
                              "resources :messages, only: %i[create update] end` to routes"
    end

    # The overrides ledger writes `created:` as a bare YAML date; a later
    # add still reads the manifest and keeps the ledger.
    def test_add_keeps_a_dated_overrides_ledger
      manifest = File.join(destination_root, "config/poetry_components.yml")
      FileUtils.mkdir_p(File.dirname(manifest))
      File.write(manifest,
                 "components: {}\noverrides:\n  - cn: cn-button\n    files: [app/assets/tailwind/brand.css]\n    " \
                 "reason: brand\n    created: 2026-09-24\n")

      run_generator %w[Icon]

      assert_file "config/poetry_components.yml" do |text|
        config = YAML.safe_load(text, permitted_classes: [Date])

        assert_includes config["components"].keys, "icon"
        assert_equal "cn-button", config.dig("overrides", 0, "cn")
      end
    end

    def test_add_recipe_skill_bundle_writes_skill_files_and_skips_existing
      FileUtils.mkdir_p(File.join(destination_root, ".claude/skills/poetry"))
      File.write(File.join(destination_root, ".claude/skills/poetry/SKILL.md"), "mine\n")

      run_generator ["skill-poetry"]

      assert_file ".claude/skills/poetry/SKILL.md", "mine\n"
      assert_file ".claude/skills/poetry/references/deciding.md"
    end

    def test_add_button_copies_the_component_and_its_icon_dependency
      run_generator %w[Button]

      assert_file "app/components/poetry/ui/button/component.rb", /class Component < Poetry::Core::Component/
      assert_file "app/components/poetry/ui/button/style.rb"
      assert_file "app/components/poetry/ui/button/component.html.erb"
      assert_file "app/components/poetry/ui/icon/component.rb" # the dependency
      assert_file "config/poetry_components.yml" do |manifest|
        parsed = YAML.safe_load(manifest)

        assert_equal Poetry::Ui::VERSION, parsed["components"]["button"]["version"]
        assert parsed["components"]["icon"]
      end
    end

    def test_local_edits_are_never_clobbered
      run_generator %w[Button]
      local = File.join(destination_root, "app/components/poetry/ui/button/component.rb")
      File.write(local, "# my customized button\n")

      run_generator %w[Button]

      assert_equal "# my customized button\n", File.read(local),
                   "the copy-in model: local edits win, re-add never overwrites"
    end

    # -- a destroy, and the run's flags ---------------------------------------

    # A destroy takes out the components it copied and their records, and
    # keeps the rest of the manifest: the registries, the choices, every
    # other record. It rewrites the manifest without asking; the bound
    # stops a run that asks.
    def test_a_destroy_takes_out_the_components_and_keeps_the_rest_of_the_manifest
      kept = { "registries" => { "@acme" => "https://acme.test/r/{name}.json" }, "editors" => ["claude"],
               "ci" => true, "components" => { "badge" => { "version" => "0.1.9" } } }
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/poetry_components.yml"), YAML.dump(kept))
      run_generator %w[dialog]

      output = Timeout.timeout(30) { run_generator %w[dialog], behavior: :revoke }

      assert_no_file "app/components/poetry/ui/dialog/component.rb"
      assert_no_file "app/components/poetry/ui/icon/component.rb"
      assert_equal kept, manifest
      refute_match(/restart your server|conflict/, output)
    end

    # A destroy of what was never added writes no manifest.
    def test_a_destroy_of_what_was_never_added_writes_no_manifest
      run_generator %w[dialog], behavior: :revoke

      assert_no_file "config/poetry_components.yml"
    end

    # A recipe's destroy takes out its files, its blocks and its record, and
    # names neither its routes nor a render call.
    def test_a_recipes_destroy_takes_out_its_files_blocks_and_record
      run_generator ["screen-settings"]

      output = run_generator ["screen-settings"], behavior: :revoke

      assert_no_file "app/controllers/settings_controller.rb"
      assert_no_file "app/views/blocks/_page_header.html.erb"
      assert_equal({ "recipes" => {} }, manifest)
      refute_match(/^\s*(note|render)\s/, output)
    end

    # A recipe that builds on another installs it, its blocks included, and
    # its destroy leaves that one in place.
    def test_a_recipe_installs_the_recipe_it_builds_on_and_leaves_it_on_destroy
      output = run_generator ["screen-workspace-ruby-llm"]

      assert_file "app/controllers/workspaces_controller.rb"
      assert_file "app/controllers/chats_controller.rb"
      assert_file "app/views/blocks/_chat.html.erb"
      assert_equal %w[screen-chat-ruby-llm screen-workspace-ruby-llm], manifest["recipes"].keys.sort
      assert_match(/resources :workspaces/, output)
      assert_match(/resources :chats/, output)

      run_generator ["screen-workspace-ruby-llm"], behavior: :revoke

      assert_no_file "app/controllers/workspaces_controller.rb"
      assert_file "app/controllers/chats_controller.rb"
      assert_file "app/views/blocks/_chat.html.erb"
      assert_equal ["screen-chat-ruby-llm"], manifest["recipes"].keys
    end

    # A dry run writes nothing, the blocks' files among it.
    def test_a_dry_run_writes_no_block
      run_generator %w[app-shell screen-settings --pretend]

      assert_empty Dir.glob("**/*", base: destination_root)
    end

    BLOCK = "app/views/blocks/_app_shell.html.erb"

    # A block the app changed, before a run with one of the flags that
    # answer for a changed file. The bound stops a run that waits for an
    # answer.
    def run_over_a_changed_block(flag)
      run_generator %w[app-shell]
      File.write(File.join(destination_root, BLOCK), "mine\n")
      Timeout.timeout(30) { run_generator ["app-shell", flag] }
    end

    # The run's own flags hold for the blocks it installs.
    def test_skip_keeps_a_block_the_app_changed
      output = run_over_a_changed_block("--skip")

      assert_file BLOCK, "mine\n"
      assert_match(%r{skip\s+app/views/blocks/_app_shell\.html\.erb}, output)
    end

    def test_force_writes_the_block_again
      run_over_a_changed_block("--force")

      assert_file BLOCK, /this file is yours/
    end

    def test_quiet_says_nothing
      assert_empty run_generator(%w[app-shell --quiet])
    end
  end
end
