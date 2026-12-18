# frozen_string_literal: true

require "test_helper"
require "poetry/ui/doctor"
require "poetry/core/cli"
require "poetry/ui/cli"
require "json"
require "stringio"
require "tmpdir"

module Poetry
  module Ui
    # `bin/poetry doctor`: each thing checked has an app that fails it and
    # an app that passes it, made for the test.
    class DoctorTest < Minitest::Test
      Spec = Struct.new(:name, :version)
      FAMILY = [Spec.new("poetry-core", "0.2.0"), Spec.new("poetry-ui", "0.2.0"), Spec.new("rails", "8.1.4")].freeze

      def setup
        @root = Pathname(Dir.mktmpdir("doctor")).realpath
      end

      def teardown
        FileUtils.remove_entry(@root)
      end

      def write(name, text, mode: nil)
        path = @root.join(name)
        path.dirname.mkpath
        path.write(text)
        path.chmod(mode) if mode
        path
      end

      def doctor(specs: FAMILY, server: nil) = Doctor.new(root: @root, specs: specs, server: server)

      # The findings of one check, each as [status, detail, fix].
      def found(check, **)
        doctor(**).run.select { |finding| finding.check == check }.map { |one| [one.status, one.detail, one.fix] }
      end

      def status(check, **) = found(check, **).map(&:first)

      # --- the gems ---

      def test_gems_of_one_version_pass_and_two_versions_fail_with_the_line_that_updates_them
        mixed = FAMILY + [Spec.new("poetry-agent", "0.1.13"), Spec.new("poetry", "0.2.0")]

        assert_equal [[:ok, "2 gems at 0.2.0", nil]], found("gems")
        result, detail, fix = found("gems", specs: mixed).first

        assert_equal :fail, result
        assert_includes detail, "0.1.13: poetry-agent; 0.2.0: poetry, poetry-core, poetry-ui"
        assert_equal "bundle update poetry poetry-agent poetry-core poetry-ui", fix
        assert_equal [:skip], status("gems", specs: [Spec.new("rails", "8.1.4")])
      end

      # --- the launcher ---

      def test_the_launcher_is_looked_for_and_has_to_run
        assert_equal [[:warn, "bin/poetry is missing", "bin/rails g poetry:install"]], found("launcher")
        write("bin/poetry", "#!/usr/bin/env ruby\n")

        assert_equal [:warn], status("launcher"), "a file that cannot be run"
        write("bin/poetry", "#!/usr/bin/env ruby\n", mode: 0o755)

        assert_equal [:ok], status("launcher")
      end

      # --- the app's own registry ---

      def test_an_app_with_no_components_of_its_own_has_nothing_to_commit
        assert_equal [:ok], status("registry")
      end

      def test_a_declared_helper_with_no_registry_committed_is_something_to_look_at
        write("app/components/pill_component.rb", "class PillComponent\n  helper :status_pill\nend\n")
        result, detail, fix = found("registry").first

        assert_equal [:warn, "bin/rails poetry:registry"], [result, fix]
        assert_includes detail, "1 of the app's components declare a helper and no registry is committed"
      end

      def test_a_registry_behind_the_components_fails_and_one_that_names_them_passes
        write("app/components/pill_component.rb", "class PillComponent\n  helper :status_pill\nend\n")
        write("config/component_registry.yml", "components:\n  demo/chip:\n    helper: chip\n")
        result, detail, fix = found("registry").first

        assert_equal [:fail, "bin/rails poetry:registry"], [result, fix]
        assert_includes detail, "is behind app/components: status_pill not in it"
        write("config/component_registry.yml", "components:\n  demo/pill:\n    helper: status_pill\n")

        assert_equal [:ok], status("registry")
        write("config/component_registry.yml", "not a registry\n")

        assert_equal [:fail], status("registry")
      end

      # --- the controllers manifest ---

      def test_a_controllers_manifest_behind_the_controllers_fails
        controller = "import { Controller } from \"@hotwired/stimulus\"\n" \
                     "export default class extends Controller {\n  static targets = [\"panel\"]\n}\n"
        write("app/javascript/controllers/drawer_controller.js", controller)

        assert_equal [:ok], status("controllers"), "no manifest committed"
        Poetry::Core::Stimulus::HostManifest.generate!(root: @root)

        assert_equal [[:ok, "config/controllers_manifest.json matches app/javascript/controllers", nil]],
                     found("controllers")
        write("app/javascript/controllers/drawer_controller.js",
              controller.sub("[\"panel\"]", "[\"panel\", \"handle\"]"))

        assert_equal [[:fail, "config/controllers_manifest.json is behind app/javascript/controllers",
                       "bin/rails poetry:stimulus:manifest"]], found("controllers")
      end

      # --- the MCP server ---

      def answering(tools)
        answer = JSON.generate("jsonrpc" => "2.0", "id" => 1, "result" => { "tools" => Array.new(tools) { {} } })
        ["ruby", "-e", "$stdin.read; puts #{answer.inspect}"]
      end

      def test_the_server_is_started_and_asked_for_its_tools
        assert_equal [[:skip, "poetry-agent is not in the bundle", nil]], found("mcp")
        result, detail, = found("mcp", server: answering(13)).first

        assert_equal :ok, result
        assert_match(/starts and lists 13 tools\z/, detail)
      end

      def test_a_server_that_does_not_answer_or_lists_no_tools_fails
        silent = ["ruby", "-e", "warn 'no such gem'; exit 3"]
        result, detail, fix = found("mcp", server: silent).first

        assert_equal [:fail, "bundle exec poetry-agent"], [result, fix]
        assert_includes detail, "did not answer with its tools (exit 3): no such gem"
        assert_equal [:fail], status("mcp", server: answering(0))
      end

      # --- the check hook ---

      HOOK = Generators::CheckHook
      # A bundle that holds poetry-agent, whose `bin/poetry check` the hook runs.
      WITH_AGENT = (FAMILY + [Spec.new("poetry-agent", "0.2.0")]).freeze

      def register(commands)
        hooks = { "PostToolUse" => [{ "matcher" => "Edit|Write",
                                      "hooks" => [{ "type" => "command", "command" => commands.first }] }] }
        hooks["Stop"] = [{ "hooks" => [{ "type" => "command", "command" => commands.last }] }] if commands.size > 1
        write(".claude/settings.json", JSON.pretty_generate("hooks" => hooks))
      end

      def test_an_app_with_no_hook_is_told_how_to_get_one
        assert_equal [[:skip, "no editor has the check hook", "bin/rails g poetry:editor"]], found("hook")
      end

      def test_this_versions_script_registered_with_its_editors_name_passes
        write(HOOK::SCRIPT, File.read(HOOK::TEMPLATE), mode: 0o755)
        register(["bin/poetry-check-hook claude", "bin/poetry-check-hook claude stop"])

        assert_equal [[:ok, "bin/poetry-check-hook is this version's script", nil],
                      [:ok, ".claude/settings.json runs it after an edit and at the finish", nil]],
                     found("hook", specs: WITH_AGENT)
      end

      # The hook runs `bin/poetry check`, a command that comes with
      # poetry-agent: in a bundle without the gem every editor still calls
      # the script, and nothing is checked.
      def test_a_registered_hook_fails_in_a_bundle_without_poetry_agent_with_the_line_that_adds_it
        write(HOOK::SCRIPT, File.read(HOOK::TEMPLATE), mode: 0o755)
        register(["bin/poetry-check-hook claude", "bin/poetry-check-hook claude stop"])

        assert_equal [[:ok, "bin/poetry-check-hook is this version's script", nil],
                      [:ok, ".claude/settings.json runs it after an edit and at the finish", nil],
                      [:fail, "the hook runs bin/poetry check, which comes with poetry-agent, and poetry-agent " \
                              "is not in the bundle: nothing is checked", "bundle add poetry-agent"]], found("hook")
      end

      EARLIER_HOOKS = File.expand_path("../../fixtures/check_hooks", __dir__)

      # The script of an earlier version, as that version wrote it: the
      # fix replaces it and asks nothing, and the finding says so and
      # names the version. The registration here is that install's too.
      def test_an_earlier_versions_script_fails_and_is_named_and_so_does_a_registration_without_its_editors_name
        write(HOOK::SCRIPT, File.read(File.join(EARLIER_HOOKS, "0.2.0.txt")), mode: 0o755)
        register(["bin/poetry-check-hook"])
        script, registration = found("hook", specs: WITH_AGENT)

        assert_equal [:fail, "bin/poetry-check-hook is the script of 0.2.0, not edited since: the fix replaces " \
                             "it with this version's and asks nothing", "bin/rails g poetry:editor"], script
        assert_equal :fail, registration.first
        assert_includes registration[1], "runs the hook without its editor's name"
        write(HOOK::SCRIPT, File.read(File.join(EARLIER_HOOKS, "0.0.2-to-0.1.13.txt")), mode: 0o755)

        assert_includes found("hook", specs: WITH_AGENT).first[1], "is the script of 0.0.2 to 0.1.13, not edited"
      end

      # A script no version wrote was edited in the app: the fix asks
      # before it overwrites it, and the finding says what replaces it.
      def test_a_script_edited_in_the_app_fails_and_is_told_apart_from_an_earlier_versions
        write(HOOK::SCRIPT, "#{File.read(File.join(EARLIER_HOOKS, "0.2.0.txt"))}# ours\n", mode: 0o755)
        register(["bin/poetry-check-hook claude", "bin/poetry-check-hook claude stop"])

        assert_equal [:fail, "bin/poetry-check-hook was edited here (no version wrote it as it is): the fix asks " \
                             "before it overwrites it, and `bin/poetry editor --force` replaces it",
                      "bin/rails g poetry:editor"], found("hook", specs: WITH_AGENT).first
      end

      def test_a_registration_with_no_check_at_the_finish_is_something_to_look_at
        write(HOOK::SCRIPT, File.read(HOOK::TEMPLATE), mode: 0o755)
        register(["bin/poetry-check-hook claude"])

        assert_equal %i[ok warn], status("hook", specs: WITH_AGENT)
        write(".claude/settings.json", "// comments\n{ \"hooks\": \"bin/poetry-check-hook claude\" }\n")

        assert_equal %i[ok warn], status("hook", specs: WITH_AGENT),
                     "a file that is not plain JSON is said, never guessed at"
      end

      def test_a_hook_registered_and_missing_fails
        register(["bin/poetry-check-hook claude", "bin/poetry-check-hook claude stop"])

        assert_equal [:fail, "bin/poetry-check-hook is registered and missing"], found("hook").first.first(2)
      end

      def test_codex_and_gemini_name_the_script_by_a_longer_path
        write(HOOK::SCRIPT, File.read(HOOK::TEMPLATE), mode: 0o755)
        codex = %("$(git rev-parse --show-toplevel)/bin/poetry-check-hook")
        running = ->(command) { [{ "hooks" => [{ "command" => command }] }] }
        write(".codex/hooks.json", JSON.generate("hooks" => { "PostToolUse" => running.call("#{codex} codex"),
                                                              "Stop" => running.call("#{codex} codex stop") }))
        gemini = %("$GEMINI_PROJECT_DIR"/bin/poetry-check-hook)
        write(".gemini/settings.json", JSON.generate("hooks" => { "AfterTool" => running.call("#{gemini} gemini") }))

        assert_equal %i[ok ok warn], status("hook", specs: WITH_AGENT)
        assert_equal [:ok, ".codex/hooks.json runs it after an edit and at the finish"], found("hook")[1].first(2)
        assert_equal :warn, found("hook")[2].first
      end

      # --- the agents' text ---

      def section = Dir.chdir(@root) { Object.new.extend(Generators::AgentsSection).agents_section }

      def test_the_agents_section_is_held_to_the_one_this_version_writes
        assert_equal [[:warn, "AGENTS.md has no Poetry section", "bin/rails g poetry:agents"]], found("agents")
        write("AGENTS.md", "# Our app\n\n#{section}\nNotes of our own.\n")

        assert_equal [:ok], status("agents")
        write("AGENTS.md", "# Our app\r\n\r\n#{section.gsub("\n", "\r\n")}")

        assert_equal [:ok], status("agents"), "the file's own line endings"
        write("AGENTS.md", section.sub("Check comes LAST", "Check comes first"))

        assert_equal [[:fail, "AGENTS.md's Poetry section is not the one this version writes",
                       "bin/rails g poetry:agents"]], found("agents")
      end

      # --- the skills ---

      def install_skills(home)
        static = Object.new.extend(Generators::SkillsSection)
        { "poetry" => Poetry::Ui.runtime_skill_files(app_root: @root.to_s),
          "poetry-design" => static.design_skill_files,
          "poetry-component" => static.component_skill_files }.each do |skill, files|
          files.each { |relative, content| write(File.join(home, skill, relative), content) }
        end
      end

      def test_the_skills_are_held_to_this_versions_wherever_the_app_keeps_them
        assert_equal [[:warn, "no Poetry skill is installed", "bin/rails g poetry:skill"]], found("skills")
        install_skills(".claude/skills")
        install_skills(".agents/skills")

        assert_equal %i[ok ok], status("skills")
        write(".agents/skills/poetry/SKILL.md", "an earlier skill\n")
        @root.join(".agents/skills/poetry-design/SKILL.md").delete
        kept, behind = found("skills")

        assert_equal :ok, kept.first
        assert_equal [:fail, "bin/rails g poetry:skill"], behind.values_at(0, 2)
        assert_includes behind[1], ".agents/skills is behind this version in 2 file(s): "
        assert_includes behind[1], "poetry/SKILL.md"
      end

      # An app whose own components are not committed has a usage skill
      # written from its loaded classes: that copy is not judged here.
      def test_the_usage_skill_of_an_app_with_uncommitted_components_is_left_alone
        install_skills(".claude/skills")
        write("app/components/pill_component.rb", "class PillComponent\n  helper :status_pill\nend\n")
        write(".claude/skills/poetry/SKILL.md", "a skill that lists the app's own pill\n")

        assert_equal [:ok], status("skills")
        write(".claude/skills/poetry-design/SKILL.md", "an earlier skill\n")

        assert_equal [:fail], status("skills")
      end

      # A component renamed or dropped leaves its file in its family's
      # folder, where an agent told the path rule would open a contract
      # that no longer holds: the doctor fails on it and names the file.
      def test_a_file_left_behind_in_a_familys_folder_fails_and_is_named
        install_skills(".claude/skills")
        write(".claude/skills/poetry/references/forms/old_name.md", "an earlier contract\n")

        assert_equal [[:fail, ".claude/skills holds 1 file(s) this version no longer writes: " \
                              "poetry/references/forms/old_name.md", "bin/rails g poetry:skill"]], found("skills")
      end

      def test_what_an_app_keeps_beside_the_skills_files_is_not_left_behind
        install_skills(".claude/skills")
        %w[old.md references/notes.md references/ours/guide.md references/forms/house/rules.md
           references/forms/notes.txt].each { |relative| write(".claude/skills/poetry/#{relative}", "the app's\n") }
        write(".claude/skills/poetry-design/references/ours.md", "the app's\n")

        assert_equal [[:ok, ".claude/skills holds this version's skills", nil]], found("skills")
      end

      def test_a_home_behind_with_files_left_behind_gets_both_findings_and_past_three_they_are_counted
        install_skills(".claude/skills")
        install_skills(".agents/skills")
        write(".agents/skills/poetry/SKILL.md", "an earlier skill\n")
        %w[forms/old_c forms/old_b data/old_a blocks/old-block].each do |name|
          write(".agents/skills/poetry/references/#{name}.md", "an earlier contract\n")
        end

        assert_equal [[:ok, ".claude/skills holds this version's skills", nil],
                      [:fail, ".agents/skills is behind this version in 1 file(s): poetry/SKILL.md",
                       "bin/rails g poetry:skill"],
                      [:fail, ".agents/skills holds 4 file(s) this version no longer writes: " \
                              "poetry/references/blocks/old-block.md, poetry/references/data/old_a.md, " \
                              "poetry/references/forms/old_b.md, ...", "bin/rails g poetry:skill"]], found("skills")
      end

      # The usage skill of an app whose own components are not committed
      # is not judged, so neither is a file in its folders.
      def test_a_file_left_in_the_usage_skill_of_an_app_with_uncommitted_components_is_not_judged
        install_skills(".claude/skills")
        write("app/components/pill_component.rb", "class PillComponent\n  helper :status_pill\nend\n")
        write(".claude/skills/poetry/references/forms/old_name.md", "an earlier contract\n")

        assert_equal [:ok], status("skills")
      end

      # --- the Content Security Policy ---

      def policy(lines)
        write("config/initializers/content_security_policy.rb", <<~RUBY)
          Rails.application.configure do
            config.content_security_policy do |policy|
          #{lines.map { |line| "    #{line}" }.join("\n")}
            end
          end
        RUBY
      end

      def test_an_app_that_sends_no_policy_has_nothing_to_check
        write("config/initializers/content_security_policy.rb", <<~RUBY)
          # Rails.application.configure do
          #   config.content_security_policy do |policy|
          #     policy.style_src :self
          #   end
          # end
        RUBY

        assert_equal [[:skip, "the app sends no Content Security Policy", nil]], found("csp")
      end

      def test_a_policy_that_refuses_style_attributes_fails_and_the_one_line_passes_it
        policy(["policy.default_src :self, :https", "policy.style_src :self, :https"])
        result, detail, fix = found("csp").first

        assert_equal [:fail, "policy.style_src_attr :unsafe_inline"], [result, fix]
        assert_includes detail, "refuses style attributes"
        policy(["policy.default_src :self", "policy.style_src :self", "policy.style_src_attr :unsafe_inline"])

        assert_equal [:ok], status("csp")
        policy(["policy.style_src :self, :unsafe_inline"])

        assert_equal [:ok], status("csp")
        policy(["policy.default_src :self"])

        assert_equal [:fail], status("csp"), "a default that covers styles"
        policy(["policy.script_src :self"])

        assert_equal [:ok], status("csp"), "a policy that says nothing of styles"
        policy(["policy.style_src :self, :unsafe_inline", "policy.style_src_attr :none"])

        assert_equal [:fail], status("csp"), "the attribute's own directive is the one that counts"
      end

      # --- morphing refreshes ---

      def test_optimistic_forms_need_a_layout_that_morphs
        write("app/views/layouts/application.html.erb", "<html><head><%= yield :head %></head></html>\n")

        assert_equal [[:skip, "the app uses no optimistic form", nil]], found("morphing")
        write("app/views/photos/_favorite.html.erb", "<%= poetry_optimistic_form(model: photo) do |form| %><% end %>\n")
        result, detail, fix = found("morphing").first

        assert_equal [:fail, "<%= turbo_refreshes_with(method: :morph, scroll: :preserve) %>"], [result, fix]
        assert_includes detail, "app/views/photos/_favorite.html.erb uses poetry_optimistic_form"
        write("app/views/layouts/application.html.erb",
              "<head><%= turbo_refreshes_with(method: :morph, scroll: :preserve) %></head>\n")

        assert_equal [:ok], status("morphing")
        write("app/views/layouts/application.html.erb",
              %(<head><meta name="turbo-refresh-method" content="morph"></head>\n))

        assert_equal [:ok], status("morphing")
      end

      # --- an MCP App's assets ---

      DOCUMENT = %(Poetry::Agent::Apps::Document.new(uri: "ui://shop/plans", name: "plans", template: "apps/plans"))
      CORS = <<~RUBY
        Rails.application.config.middleware.insert_before 0, Rack::Cors do
          allow do
            origins "*"
            resource "/assets/*", headers: :any, methods: %i[get head options]
          end
        end
      RUBY
      NO_HEADERS = "links the app's own assets and nothing in config/ answers /assets/* with CORS headers, " \
                   "so a host's sandbox refuses the app's scripts"

      def test_an_mcp_app_that_links_the_apps_assets_needs_cors_headers_on_them
        assert_equal [[:skip, "the app serves no MCP App from its own assets", nil]], found("apps")
        write("app/lib/shop/plans.rb", "PLANS = #{DOCUMENT}\n")

        assert_equal [[:warn, "the MCP App in app/lib/shop/plans.rb #{NO_HEADERS}",
                       'gem "rack-cors", allowing any origin on resource "/assets/*"']], found("apps")
        write("config/initializers/cors.rb", CORS)

        assert_equal [[:ok, "config/initializers/cors.rb sets CORS headers on the assets the MCP App in " \
                            "app/lib/shop/plans.rb links", nil]], found("apps")
      end

      def test_a_document_is_found_in_the_apps_code_its_config_or_its_lib_and_the_first_is_named
        write("lib/shop/plans.rb", "module Shop\n  PLANS = Apps::Document.new\nend\n")

        assert_includes found("apps").first[1], "the MCP App in lib/shop/plans.rb links"
        write("config/initializers/mcp.rb", "Rails.application.config.to_prepare do\n  serve(#{DOCUMENT})\nend\n")

        assert_includes found("apps").first[1], "the MCP App in config/initializers/mcp.rb links"
        write("app/models/plan.rb", "class Plan\n  SCREEN = #{DOCUMENT}\nend\n")

        assert_includes found("apps").first[1], "the MCP App in app/models/plan.rb links"
      end

      def test_a_document_whose_assets_are_written_into_the_page_asks_nothing_of_the_app
        inline = DOCUMENT.sub(/\)\z/, ", assets: :inline, stylesheets: %w[application])")
        write("app/lib/shop/plans.rb", "PLANS = #{inline}\n")

        assert_equal [:skip], status("apps")
        write("app/lib/shop/plans.rb", %(PLANS = Apps::Document.new("ui://shop/plans", :assets => :inline)\n))

        assert_equal [:skip], status("apps")
        write("app/lib/shop/plans.rb", "PLANS = #{DOCUMENT.sub(/\)\z/, ", assets: :absolute)")}\n")

        assert_equal [:warn], status("apps")
        write("app/lib/shop/plans.rb", "PLANS = #{inline}\nSEATS = #{DOCUMENT}\n")

        assert_equal [:warn], status("apps")
      end

      def test_only_a_new_document_of_the_apps_class_is_one
        write("app/lib/shop/plans.rb", <<~RUBY)
          class Plans
            def self.build = new(1)
            PDF = Prawn::Document.new(page_size: "A4")
            PAGE = Document.new("plans")
            GUIDE = MyApps::Document.new("plans")
            LATER = Poetry::Agent::Apps::Document.allocate
          end
        RUBY

        assert_equal [:skip], status("apps")
      end

      def test_a_rule_for_the_assets_is_read_and_one_for_other_paths_or_in_a_comment_is_not
        write("app/lib/shop/plans.rb", "PLANS = #{DOCUMENT}\n")
        write("config/initializers/cors.rb", CORS.sub("/assets/*", "/api/*"))

        assert_equal [:warn], status("apps")
        write("config/initializers/cors.rb", CORS.gsub(/^/, "# "))

        assert_equal [:warn], status("apps")
        %w[* /* /assets/*.js].each do |resource|
          write("config/initializers/cors.rb", CORS.sub("/assets/*", resource))

          assert_equal [:ok], status("apps"), resource
        end
      end

      def test_the_header_on_the_public_files_is_enough_and_an_asset_host_is_not_read
        write("app/lib/shop/plans.rb", "PLANS = #{DOCUMENT}\n")
        write("config/environments/production.rb",
              %(Rails.application.configure do\n  # config.asset_host = "http://assets.example.com"\nend\n))

        assert_equal [:warn], status("apps")
        write("config/environments/production.rb",
              %(Rails.application.configure do\n  config.asset_host = "https://assets.example.com"\nend\n))

        assert_equal [[:skip, "config/environments/production.rb names an asset host, whose CORS headers are " \
                              "not read here (the MCP App in app/lib/shop/plans.rb links assets a host's sandbox " \
                              "loads from another origin)", nil]], found("apps")
        write("config/application.rb", <<~RUBY)
          module Shop
            class Application < Rails::Application
              config.public_file_server.headers = { "Access-Control-Allow-Origin" => "*" }
            end
          end
        RUBY

        assert_equal [[:ok, "config/application.rb sets CORS headers on the assets the MCP App in " \
                            "app/lib/shop/plans.rb links", nil]], found("apps")
      end

      def test_the_docs_site_in_the_bundle_serves_an_app_of_its_own
        with_docs = FAMILY + [Spec.new("poetry-docs", "0.2.0")]

        assert_equal [[:warn, "the docs site's plans app (poetry-docs) #{NO_HEADERS}",
                       'gem "rack-cors", allowing any origin on resource "/assets/*"']], found("apps", specs: with_docs)
        write("app/lib/shop/plans.rb", "PLANS = #{DOCUMENT}\n")

        assert_includes found("apps", specs: with_docs).first[1], "the MCP App in app/lib/shop/plans.rb links"
      end

      # --- the command ---

      def run_doctor(*words)
        original = ENV.fetch("BUNDLE_GEMFILE", nil)
        write("Gemfile", "")
        ENV["BUNDLE_GEMFILE"] = @root.join("Gemfile").to_s
        out = StringIO.new
        [Poetry::Core::CLI.run(["doctor", *words], out: out, err: StringIO.new), out.string]
      ensure
        ENV["BUNDLE_GEMFILE"] = original
      end

      def test_the_command_prints_a_line_for_each_check_and_fails_only_on_a_failure
        write("AGENTS.md", section)
        status, text = run_doctor

        assert_equal 0, status, text
        assert_match(/^ok    agents       AGENTS.md's Poetry section is this version's$/, text)
        assert_match(%r{^warn  launcher     bin/poetry is missing\n      fix: bin/rails g poetry:install$}, text)
        assert_match(/^0 failing, \d+ to look at, \d+ ok\z/, text.chomp)
        write("AGENTS.md", section.sub("Check comes LAST", "Check comes first"))
        failed, answer = run_doctor("--json")
        data = JSON.parse(answer)

        assert_equal 1, failed
        assert_equal ["doctor", false, 1], [data["type"], data.dig("meta", "ok"), data.dig("data", "failures")]
        assert_includes data.dig("data", "checks"),
                        { "check" => "agents", "status" => "fail", "fix" => "bin/rails g poetry:agents",
                          "detail" => "AGENTS.md's Poetry section is not the one this version writes" }
      end

      def test_the_words_other_tools_use_name_the_command
        out = StringIO.new
        status = Poetry::Core::CLI.run(%w[health --json], out: out, err: StringIO.new)

        assert_equal 1, status
        assert_equal "bin/poetry doctor", JSON.parse(out.string).dig("suggestions", 0, "run")
      end

      # --- the policy, read as Ruby ---

      # The directives a policy written as Ruby holds, as the doctor reads them.
      def directives(ruby)
        reader = Doctor::PolicyReader.new
        Prism.parse(ruby).value.accept(reader)
        reader.directives
      end

      def test_only_the_policys_own_block_is_read_for_directives
        two_blocks = <<~RUBY
          Rails.application.configure do
            config.content_security_policy do |policy|
              policy.style_src :self, :unsafe_inline
            end
            config.another_policy do |other|
              other.style_src_attr :none
            end
          end
        RUBY

        assert_equal({ "style_src" => %i[self unsafe_inline] }, directives(two_blocks))
        assert_nil directives("Rails.application.config.content_security_policy\nthing.style_src :none\n")
      end

      def test_a_directive_is_a_call_on_the_policy_that_ends_in_src_and_holds_its_symbols
        ruby = <<~RUBY
          config.content_security_policy do |policy|
            policy.style_src :self, "https://cdn.example.com"
            policy.font_src
            policy.report_uri "/csp"
            style_src_elem :none
          end
        RUBY

        assert_equal({ "style_src" => [:self], "font_src" => [] }, directives(ruby))
      end

      # --- the report's lines ---

      def test_the_fix_is_printed_under_a_finding_that_has_one_and_is_not_ok
        findings = [Doctor::Finding.new(check: "a", status: :ok, detail: "fine", fix: "never said"),
                    Doctor::Finding.new(check: "b", status: :warn, detail: "look"),
                    Doctor::Finding.new(check: "c", status: :fail, detail: "broken", fix: "mend it")]
        line = ->(mark, check, detail) { "#{mark.ljust(5)} #{check.ljust(12)} #{detail}" }

        said = [line.call("ok", "a", "fine"), line.call("warn", "b", "look"), line.call("FAIL", "c", "broken"),
                "      fix: mend it", "", "1 failing, 1 to look at, 1 ok"]

        assert_equal said.join("\n"), Doctor.report(findings)[:text]
      end

      # --- the launcher and the server, at their edges ---

      def test_a_launcher_that_cannot_be_run_is_told_apart_from_one_that_is_missing
        write("bin/poetry", "#!/usr/bin/env ruby\n")

        assert_equal [[:warn, "bin/poetry is not executable", "bin/rails g poetry:install"]], found("launcher")
      end

      def test_the_servers_first_line_is_its_answer_and_its_last_line_on_stderr_is_why
        chatty = answering(2).tap { |command| command[-1] += "; puts 'bye'" }
        failing = ["ruby", "-e", "warn 'warming up'; warn 'no such gem'; exit 3"]

        assert_equal [:ok], status("mcp", server: chatty)
        assert_match(/\(exit 3\): no such gem\z/, found("mcp", server: failing).first[1])
      end

      def test_an_answer_that_holds_no_list_of_tools_fails
        assert_equal [:fail], status("mcp", server: ["ruby", "-e", "$stdin.read; puts '{\"result\":{}}'"])
      end

      def test_a_server_that_cannot_be_started_fails_with_no_exit_to_report
        result, detail, = found("mcp", server: ["/nonexistent/poetry-agent"]).first

        assert_equal [:fail, "`/nonexistent/poetry-agent` did not answer with its tools"], [result, detail]
      end

      def test_a_server_that_takes_too_long_fails_at_the_limit
        limit = Doctor::SERVER_WAIT
        Doctor.send(:remove_const, :SERVER_WAIT)
        Doctor.const_set(:SERVER_WAIT, 1)

        late = nil
        capture_io { late = found("mcp", server: ["ruby", "-e", "sleep 3"]) }

        assert_equal [[:fail, "`ruby -e sleep 3` did not answer in 1 s", "bundle exec poetry-agent"]], late
      ensure
        Doctor.send(:remove_const, :SERVER_WAIT)
        Doctor.const_set(:SERVER_WAIT, limit)
      end

      # A script that answers as the server does, with that many tools.
      def stand_in(tools)
        answer = JSON.generate("jsonrpc" => "2.0", "id" => 1, "result" => { "tools" => Array.new(tools) { {} } })
        "#!/usr/bin/env ruby\n$stdin.read\nputs #{answer.inspect}\n"
      end

      # Bundler itself is never started here: a stand-in named bundle is
      # first on the path, so no run of this test loads or writes a bundle.
      def test_with_the_agent_in_the_bundle_the_server_is_the_launcher_or_bundlers_own
        agent = FAMILY + [Spec.new("poetry-agent", "0.2.0")]
        path = ENV.fetch("PATH")
        write("stand-ins/bundle", stand_in(2), mode: 0o755)
        ENV["PATH"] = "#{@root.join("stand-ins")}:#{path}"

        assert_equal [:skip], status("mcp", server: :launcher)
        assert_equal [[:ok, "`bundle exec poetry-agent` starts and lists 2 tools", nil]],
                     found("mcp", specs: agent, server: :launcher)
        write("bin/poetry", stand_in(3), mode: 0o755)

        assert_equal [[:ok, "`bin/poetry mcp` starts and lists 3 tools", nil]],
                     found("mcp", specs: agent, server: :launcher)
      ensure
        ENV["PATH"] = path
      end

      # An editor starts the server from the app's root with no bundle
      # handed down, and so does the doctor, whatever bundle it runs under.
      def test_the_server_is_not_handed_the_bundle_the_doctor_runs_under
        handed = %w[BUNDLE_GEMFILE BUNDLE_LOCKFILE]
        before = handed.to_h { |name| [name, ENV.fetch(name, nil)] }
        handed.each { |name| ENV[name] ||= "/nowhere/#{name}" }
        seen = "puts((ENV.keys & #{handed.inspect}).empty? ? #{answering(1).last[/puts (.*)\z/m, 1]} : '{}')"

        assert_equal [:ok], status("mcp", server: ["ruby", "-e", "$stdin.read; #{seen}"])
      ensure
        before.each { |name, value| ENV[name] = value }
      end

      # --- the hook, at its edges ---

      def settings(entry)
        write(".claude/settings.json", JSON.generate("hooks" => { "PostToolUse" => [{ "hooks" => [entry] }] }))
      end

      def test_a_settings_file_that_names_no_hook_script_is_no_registration
        settings("type" => "command", "command" => "bin/lint")

        assert_equal [:skip], status("hook")
      end

      def test_a_script_no_editor_registers_is_still_held_to_this_versions
        write(HOOK::SCRIPT, File.read(HOOK::TEMPLATE), mode: 0o755)

        assert_equal [[:ok, "bin/poetry-check-hook is this version's script", nil]], found("hook")
      end

      def test_a_command_is_a_text_under_a_command_key_however_deep_and_nothing_else
        write(HOOK::SCRIPT, File.read(HOOK::TEMPLATE), mode: 0o755)
        settings("type" => "command", "command" => "bin/poetry-check-hook",
                 "note" => "was bin/poetry-check-hook claude")

        assert_equal %i[ok fail], status("hook", specs: WITH_AGENT), "a note that names the editor is no command"
        settings("command" => { "command" => "bin/poetry-check-hook claude" })

        assert_equal %i[ok warn], status("hook", specs: WITH_AGENT), "a command inside a command is read"
      end

      # --- the skills, at their edges ---

      def test_one_skill_of_the_three_makes_its_folder_a_home_and_it_is_behind
        write(".claude/skills/poetry/SKILL.md", "an earlier skill\n")
        result, detail, = found("skills").first

        assert_equal :fail, result
        assert_match(%r{\A\.claude/skills is behind this version in \d+ file\(s\): .+, \.\.\.\z}, detail)
      end

      def test_up_to_three_files_behind_are_named_and_more_are_only_counted
        install_skills(".claude/skills")
        files = Object.new.extend(Generators::SkillsSection).design_skill_files.keys.first(4)
        named = files.first(3).map { |relative| "poetry-design/#{relative}" }.join(", ")
        files.first(3).each { |relative| write(".claude/skills/poetry-design/#{relative}", "earlier\n") }

        assert_equal ".claude/skills is behind this version in 3 file(s): #{named}", found("skills").first[1]
        write(".claude/skills/poetry-design/#{files.last}", "earlier\n")

        assert_equal ".claude/skills is behind this version in 4 file(s): #{named}, ...", found("skills").first[1]
      end

      def test_the_usage_skill_of_an_app_with_its_components_committed_is_held_to_this_versions
        badge = YAML.safe_load_file(Poetry::Ui.root.join(Poetry::Core::Registry::RELATIVE_PATH)).fetch("components")
                    .fetch("poetry/ui/badge")
        write("app/components/pill_component.rb", "class PillComponent\n  helper :status_pill\nend\n")
        write(Poetry::Core::Registry::RELATIVE_PATH,
              YAML.dump("components" => { "demo/pill" => badge.merge("helper" => "status_pill") }))
        install_skills(".claude/skills")

        assert_equal [:ok], status("skills")
        write(".claude/skills/poetry/SKILL.md", "an earlier skill\n")

        assert_equal [:fail], status("skills")
      end

      # --- the policy and the layouts, at their edges ---

      def test_styles_named_alone_or_their_attributes_named_alone_are_read_for_what_they_allow
        policy(["policy.style_src :self"])

        assert_equal [:fail], status("csp")
        policy(["policy.style_src_attr :none"])

        assert_equal [:fail], status("csp")
      end

      def test_a_config_file_that_does_not_parse_is_not_read_for_a_policy
        write("config/initializers/half_written.rb",
              "Rails.application.config.content_security_policy do |policy|\n  policy.style_src :self\n")

        assert_equal [:skip], status("csp")
      end

      def test_one_layout_that_morphs_is_enough_and_the_first_form_is_the_one_named
        form = "<%= poetry_optimistic_form(model: photo) do |form| %><% end %>\n"
        write("app/views/photos/_favorite.html.erb", form)
        write("app/views/albums/_star.html.erb", form)
        write("app/views/layouts/mailer.html.erb", "<html></html>\n")

        assert_includes found("morphing").first[1], "app/views/albums/_star.html.erb uses poetry_optimistic_form"
        write("app/views/layouts/application.html.erb",
              "<head><%= turbo_refreshes_with(method: :morph, scroll: :preserve) %></head>\n")

        assert_equal [[:ok, "a layout turns morphing refreshes on for 2 optimistic form(s)", nil]], found("morphing")
      end
    end
  end
end
