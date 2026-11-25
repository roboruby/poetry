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
                      [:ok, ".claude/settings.json runs it after an edit and at the finish", nil]], found("hook")
      end

      def test_an_earlier_script_fails_and_so_does_a_registration_without_its_editors_name
        write(HOOK::SCRIPT, "#!/usr/bin/env ruby\n# an earlier script\n", mode: 0o755)
        register(["bin/poetry-check-hook"])
        script, registration = found("hook")

        assert_equal [:fail, "bin/rails g poetry:editor"], script.values_at(0, 2)
        assert_includes script[1], "is not the script this version writes"
        assert_equal :fail, registration.first
        assert_includes registration[1], "runs the hook without its editor's name"
      end

      def test_a_registration_with_no_check_at_the_finish_is_something_to_look_at
        write(HOOK::SCRIPT, File.read(HOOK::TEMPLATE), mode: 0o755)
        register(["bin/poetry-check-hook claude"])

        assert_equal %i[ok warn], status("hook")
        write(".claude/settings.json", "// comments\n{ \"hooks\": \"bin/poetry-check-hook claude\" }\n")

        assert_equal %i[ok warn], status("hook"), "a file that is not plain JSON is said, never guessed at"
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
    end
  end
end
