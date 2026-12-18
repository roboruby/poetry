# frozen_string_literal: true

require "json"
require "open3"
require "prism"
require "timeout"
require "generators/poetry/check_hook"
require "generators/poetry/launcher"
require "generators/poetry/agents_section"
require "generators/poetry/skills_section"

module Poetry
  module Ui
    # `bin/poetry doctor`: the health of an install, read and never
    # written. One finding for each thing checked, with the line that fixes
    # it. Each check is a thing that has gone wrong in an app: gems of two
    # versions in one bundle, a committed registry behind the components, a
    # hook script from an earlier version, a hook in a bundle that has no
    # check for it to run, agents' text the gem has since rewritten, a
    # Content Security Policy that blanks the components, an MCP App whose
    # scripts a host's sandbox refuses.
    #
    # The app is not booted. What only a booted app knows (its component
    # classes as loaded) is left to `bin/rails poetry:verify`, and a
    # finding says so where it stops short.
    #
    # @example
    #   Poetry::Ui::Doctor.new(root: Dir.pwd).run.reject { |finding| finding.status == :ok }
    #
    # @api private
    class Doctor
      # One thing checked.
      #
      # @!attribute check
      #   What was checked, in a word.
      #   @return [String]
      # @!attribute status
      #   How it stands: :ok, :warn, :fail, or :skip where there was nothing to check.
      #   @return [Symbol]
      # @!attribute detail
      #   What was found.
      #   @return [String]
      # @!attribute fix
      #   The line that fixes it, where there is one.
      #   @return [String, nil]
      Finding = Struct.new(:check, :status, :detail, :fix, keyword_init: true) do
        # The finding as a hash with its nil fields dropped.
        #
        # @return [Hash{String => String}]
        def to_h
          { "check" => check, "status" => status.to_s, "detail" => detail, "fix" => fix }.compact
        end
      end

      # Reads the directives set inside a `content_security_policy` block.
      class PolicyReader < Prism::Visitor
        # The directives by name, each the symbols it was given; nil until a policy block is met.
        #
        # @return [Hash{String => Array<Symbol>}, nil]
        attr_reader :directives

        # Notes a policy block's directives, then reads on.
        #
        # @param node [Prism::CallNode]
        # @return [void]
        def visit_call_node(node)
          if node.name == :content_security_policy && node.block.is_a?(Prism::BlockNode)
            @directives ||= {}
            @inside = true
            super
            @inside = false
          else
            note(node) if @inside
            super
          end
        end

        private

        # A directive call on the policy: its name and its symbol arguments.
        def note(node)
          return unless node.receiver && node.name.to_s.match?(/\A[a-z_]+_src(?:_attr|_elem)?\z/)

          symbols = Array(node.arguments&.arguments).grep(Prism::SymbolNode).map { |symbol| symbol.unescaped.to_sym }
          (@directives[node.name.to_s] ||= []).concat(symbols)
        end
      end

      # Reads the MCP App documents a file builds.
      class DocumentReader < Prism::Visitor
        # One entry for each `Apps::Document.new` met: true where the call
        # writes its assets into the page (`assets: :inline`).
        #
        # @return [Array<Boolean>]
        def inline
          @inline ||= []
        end

        # Notes a document's call, then reads on.
        #
        # @param node [Prism::CallNode]
        # @return [void]
        def visit_call_node(node)
          inline << inline?(node) if node.name == :new && node.receiver&.slice.to_s.match?(DOCUMENT_CLASS)
          super
        end

        private

        # Whether the call names the inline strategy in so many words.
        def inline?(node)
          pairs = Array(node.arguments&.arguments).grep(Prism::KeywordHashNode).flat_map(&:elements)
          pairs.any? { |pair| pair.slice.match?(INLINE_ASSETS) }
        end
      end

      # The request the server check sends.
      TOOLS_LIST = { "jsonrpc" => "2.0", "id" => 1, "method" => "tools/list" }.freeze
      # What `bundle exec` hands a child and an editor does not: the bundle
      # to load. Left in, a server started from under another bundle would
      # answer for that one, and Bundler would write that bundle's lock again.
      HANDED_DOWN = { "BUNDLE_GEMFILE" => nil, "BUNDLE_LOCKFILE" => nil, "RUBYOPT" => nil }.freeze
      # How long the server is given to answer, in seconds.
      SERVER_WAIT = 30
      # The helper that marks an app as using optimistic forms.
      OPTIMISTIC_FORM = /\bpoetry_optimistic_form\b/
      # A layout that turns morphing refreshes on, by Rails' helper or by the tag it renders.
      MORPHING = /turbo_refreshes_with\b[^%]*\bmorph\b|name=["']turbo-refresh-method["'][^>]*content=["']morph["']/m
      # The class an MCP App's document is built from, however far its name is written out.
      DOCUMENT_CLASS = /(?:\A|::)Apps::Document\z/
      # The argument that writes a document's assets into the page, where nothing is loaded from the app.
      INLINE_ASSETS = /\A(?:assets:|:assets\s*=>)\s*:inline\z/
      # A rack-cors rule whose resource takes in the app's assets.
      CORS_RULE = %r{Rack::Cors.*\bresource\s*\(?\s*["'](?:\*|/\*|/assets\b[^"']*)["']}m
      # The header itself, set on the files the app serves from public/.
      CORS_HEADER = /public_file_server\.headers.*access-control-allow-origin/mi
      # Assets served from another host, whose headers are that host's.
      ASSET_HOST = /\basset_host\s*=/
      # A line that is a comment and nothing else, which a new app's config is full of.
      COMMENT_LINE = /^\s*#.*$/
      # The skills an install writes, by folder name.
      SKILLS = %w[poetry poetry-design poetry-component].freeze
      # Where skills are written, from the app's root.
      SKILL_HOMES = %w[.claude/skills .agents/skills].freeze

      # How a status is printed.
      MARKS = { ok: "ok", warn: "warn", fail: "FAIL", skip: "skip" }.freeze

      # The findings as the command prints them: a line each (the fix
      # under it where there is something to fix), the count, and the same
      # as fields.
      #
      # @param findings [Array<Finding>]
      # @return [Hash] `:text`, `:data` and `:ok` (false when anything fails)
      def self.report(findings)
        counts = findings.map(&:status).tally
        lines = findings.map do |finding|
          fix = finding.fix && finding.status != :ok ? "\n      fix: #{finding.fix}" : ""
          format("%-5<mark>s %-12<check>s %<detail>s%<fix>s", mark: MARKS.fetch(finding.status),
                                                              check: finding.check, detail: finding.detail, fix: fix)
        end
        verdict = "#{counts.fetch(:fail, 0)} failing, #{counts.fetch(:warn, 0)} to look at, #{counts.fetch(:ok, 0)} ok"
        { text: (lines + ["", verdict]).join("\n"), ok: counts.fetch(:fail, 0).zero?,
          data: { "failures" => counts.fetch(:fail, 0), "warnings" => counts.fetch(:warn, 0),
                  "checks" => findings.map(&:to_h) } }
      end

      # A doctor for one app.
      #
      # @param root [String, Pathname] the app root
      # @param specs [Array<Gem::Specification>] the bundle's gems
      # @param server [Array<String>, nil] the command that starts the MCP
      #   server; the app's launcher when left out, and nil where the
      #   bundle has no poetry-agent
      def initialize(root:, specs: Gem.loaded_specs.values, server: :launcher)
        @root = Pathname.new(root).expand_path
        @specs = specs
        @server = server
      end

      # Every finding, in the order checked.
      #
      # @return [Array<Finding>]
      def run
        [versions, launcher, registry, manifest, mcp_server, hook, agents_text, skills,
         content_security_policy, morphing, app_assets].flatten
      end

      private

      # One finding.
      def finding(check, status, detail, fix = nil)
        Finding.new(check: check, status: status, detail: detail, fix: fix)
      end

      # The family is released together and tested together: two versions
      # in one bundle is a mix nothing was run against.
      def versions
        family = @specs.select { |spec| spec.name.match?(/\Apoetry(?:-|\z)/) }
        by_version = family.group_by { |spec| spec.version.to_s }
        return finding("gems", :skip, "no poetry gem in the bundle") if family.empty?
        return finding("gems", :ok, "#{family.size} gems at #{by_version.keys.first}") if by_version.size == 1

        mix = by_version.sort.map { |version, specs| "#{version}: #{specs.map(&:name).sort.join(", ")}" }.join("; ")
        finding("gems", :fail, "the poetry gems are at #{by_version.size} versions (#{mix})",
                "bundle update #{family.map(&:name).sort.join(" ")}")
      end

      # The command line's own launcher.
      def launcher
        path = @root.join(Generators::Launcher::LAUNCHER_PATH)
        if path.executable?
          return finding("launcher", :ok,
                         "#{Generators::Launcher::LAUNCHER_PATH} runs the bundle's poetry")
        end

        detail = path.file? ? "is not executable" : "is missing"
        finding("launcher", :warn, "#{Generators::Launcher::LAUNCHER_PATH} #{detail}", "bin/rails g poetry:install")
      end

      # The app's committed registry against its component files. Names
      # are compared here; the contracts need the classes loaded.
      def registry
        file = Poetry::Core::Registry::RELATIVE_PATH
        declared = Poetry::Core::HostComponents.declared_helpers(root: @root)
        if Poetry::Core::Registry.invalid_at?(@root)
          return finding("registry", :fail, "#{file} is not a registry file", "bin/rails poetry:registry")
        end

        unless Poetry::Core::Registry.published_at?(@root)
          return finding("registry", :ok, "the app has no components of its own to commit") if declared.empty?

          return finding("registry", :warn, "#{declared.size} of the app's components declare a helper and no " \
                                            "registry is committed, so the MCP server and bin/poetry check know " \
                                            "their names and not their options", "bin/rails poetry:registry")
        end

        entries = Poetry::Core::Registry.committed(@root).entries
        known = entries.filter_map { |path, entry| Poetry::Core::Registry.helper_for(path, entry) }
        missing = declared - known
        if missing.empty?
          return finding("registry", :ok, "#{file} names every helper app/components declares (#{entries.size} " \
                                          "components; bin/rails poetry:verify compares their contracts)")
        end

        finding("registry", :fail, "#{file} is behind app/components: #{missing.join(", ")} not in it",
                "bin/rails poetry:registry")
      end

      # The app's controllers manifest against its controller files.
      def manifest
        file = Poetry::Core::Stimulus::HostManifest::RELATIVE_PATH
        case Poetry::Core::Stimulus::HostManifest.state(root: @root)
        when :stale
          finding("controllers", :fail, "#{file} is behind app/javascript/controllers",
                  "bin/rails poetry:stimulus:manifest")
        when :fresh then finding("controllers", :ok, "#{file} matches app/javascript/controllers")
        else finding("controllers", :ok, "the app commits no controllers manifest")
        end
      end

      # The MCP server, started as an editor starts it and asked for its
      # tools. Which tools is not read here: a server of another version is
      # the gems check's finding.
      def mcp_server
        command = server_command
        return finding("mcp", :skip, "poetry-agent is not in the bundle") if command.nil?

        out, err, status = Timeout.timeout(SERVER_WAIT) do
          Open3.capture3(HANDED_DOWN, *command, stdin_data: "#{JSON.generate(TOOLS_LIST)}\n", chdir: @root.to_s)
        end
        tools = JSON.parse(out.lines.first.to_s).dig("result", "tools")
        raise JSON::ParserError, "no tools in the answer" unless tools.is_a?(Array) && tools.any?

        finding("mcp", :ok, "`#{command.join(" ")}` starts and lists #{tools.size} tools")
      rescue JSON::ParserError, SystemCallError
        why = err.to_s.lines.last.to_s.strip
        finding("mcp", :fail, "`#{command.join(" ")}` did not answer with its tools" \
                              "#{" (exit #{status.exitstatus})" if status}" \
                              "#{": #{why}" unless why.empty?}", "bundle exec poetry-agent")
      rescue Timeout::Error
        finding("mcp", :fail, "`#{command.join(" ")}` did not answer in #{SERVER_WAIT} s", "bundle exec poetry-agent")
      end

      # The command that starts the server: the one handed in, else the
      # app's launcher, else Bundler; nil without poetry-agent.
      def server_command
        return @server unless @server == :launcher
        return nil unless agent?

        @root.join("bin/poetry").executable? ? %w[bin/poetry mcp] : %w[bundle exec poetry-agent]
      end

      # Whether poetry-agent is in the bundle: the MCP server comes with
      # it, and so does `bin/poetry check`.
      def agent?
        @specs.any? { |spec| spec.name == "poetry-agent" }
      end

      # The check hook: the script against the one this version writes,
      # each editor's registration of it, and the check it runs.
      def hook
        names = Generators::CheckHook
        script = @root.join(names::SCRIPT)
        homes = names::HOMES.select do |_editor, (file, *)|
          @root.join(file).file? && @root.join(file).read.include?(File.basename(names::SCRIPT))
        end
        if homes.empty? && !script.file?
          return finding("hook", :skip, "no editor has the check hook",
                         "bin/rails g poetry:editor")
        end

        findings = [hook_script(script, names), *homes.map { |editor, (file, *)| hook_registration(editor, file) }]
        homes.empty? || agent? ? findings : findings + [hook_without_check]
      end

      # A hook an editor calls in a bundle without poetry-agent. The script
      # runs `bin/poetry check`, which is the gem's command: without it the
      # script is called after every edit and checks nothing, and nothing
      # an agent reads says so.
      def hook_without_check
        finding("hook", :fail, "the hook runs bin/poetry check, which comes with poetry-agent, and poetry-agent " \
                               "is not in the bundle: nothing is checked", "bundle add poetry-agent")
      end

      # The script in the app against the one this version writes. One
      # that is not this version's is told apart by the scripts earlier
      # versions wrote (Generators::CheckHook::EARLIER): an earlier
      # version's, not edited since, which the fix replaces with no
      # question, or one edited in the app, which the fix asks about.
      def hook_script(script, names)
        fix = "bin/rails g poetry:editor"
        case names.state(script)
        when :missing then finding("hook", :fail, "#{names::SCRIPT} is registered and missing", fix)
        when :current then finding("hook", :ok, "#{names::SCRIPT} is this version's script")
        when :earlier
          finding("hook", :fail, "#{names::SCRIPT} is the script of #{names.written_by(script)}, not edited " \
                                 "since: the fix replaces it with this version's and asks nothing", fix)
        else
          finding("hook", :fail, "#{names::SCRIPT} was edited here (no version wrote it as it is): the fix asks " \
                                 "before it overwrites it, and `bin/poetry editor --force` replaces it", fix)
        end
      end

      # One editor's registration: the edit event names its editor (an
      # install from before the hook took the name does not), and the
      # finish has its check unless it was left out on purpose.
      def hook_registration(editor, file)
        commands = hook_commands(@root.join(file))
        fix = "bin/rails g poetry:editor"
        return finding("hook", :warn, "#{file} is not plain JSON, so its hook was not read", fix) if commands.nil?

        named = commands.any? { |command| command.match?(/poetry-check-hook"?\s+#{editor}\z/) }
        stops = commands.any? { |command| command.match?(/poetry-check-hook"?\s+#{editor}\s+stop\z/) }
        unless named
          return finding("hook", :fail, "#{file} runs the hook without its editor's name (an earlier install)", fix)
        end
        return finding("hook", :ok, "#{file} runs it after an edit and at the finish") if stops

        finding("hook", :warn, "#{file} has no check at the agent's finish (left out by --no-stop-gate)", fix)
      end

      # Every command a hooks file runs that names the script, or nil for
      # a file that is not JSON.
      def hook_commands(path)
        found = []
        walk = lambda do |node|
          case node
          when Hash then node.each do |key, value|
            key == "command" && value.is_a?(String) ? found << value : walk.call(value)
          end
          when Array then node.each(&walk)
          end
        end
        walk.call(JSON.parse(path.read))
        found.select { |command| command.include?(File.basename(Generators::CheckHook::SCRIPT)) }
      rescue JSON::ParserError
        nil
      end

      # The section `poetry:agents` writes into AGENTS.md against the one
      # this version would write.
      def agents_text
        path = @root.join("AGENTS.md")
        section = Generators::AgentsSection
        fix = "bin/rails g poetry:agents"
        text = path.file? ? path.read.gsub("\r\n", "\n") : ""
        installed = text[/#{Regexp.escape(section::BEGIN_MARKER)}.*?#{Regexp.escape(section::END_MARKER)}/mo]
        return finding("agents", :warn, "AGENTS.md has no Poetry section", fix) if installed.nil?

        current = Dir.chdir(@root) { Object.new.extend(section).agents_section.chomp }
        return finding("agents", :ok, "AGENTS.md's Poetry section is this version's") if installed == current

        finding("agents", :fail, "AGENTS.md's Poetry section is not the one this version writes", fix)
      end

      # The skills an install writes against this version's, wherever the
      # app keeps them: every file this version writes, and no file an
      # earlier one left in a family's folder.
      def skills
        homes = SKILL_HOMES.select { |home| SKILLS.any? { |skill| @root.join(home, skill).directory? } }
        return finding("skills", :warn, "no Poetry skill is installed", "bin/rails g poetry:skill") if homes.empty?

        homes.flat_map do |home|
          found = [skills_behind(home), skills_left_behind(home)].compact
          found.empty? ? [finding("skills", :ok, "#{home} holds this version's skills")] : found
        end
      end

      # The finding for a home that lacks a file this version writes, or
      # holds another text of one; nil where every file is this version's.
      def skills_behind(home)
        behind = expected_skills.flat_map do |skill, files|
          files.filter_map do |relative, content|
            path = @root.join(home, skill, relative)
            "#{skill}/#{relative}" unless path.file? && path.read == content
          end
        end
        return if behind.empty?

        finding("skills", :fail, "#{home} is behind this version in #{behind.size} file(s): #{first_three(behind)}",
                "bin/rails g poetry:skill")
      end

      # The finding for a home with a file an earlier version left in a
      # family's folder (a component renamed or dropped since): an agent
      # told to open `references/<family>/<name>.md` would read a contract
      # that no longer holds. The generator's next run removes it, and
      # reads the folders with the same method; nil where there is none.
      def skills_left_behind(home)
        reader = Object.new.extend(Generators::SkillsSection)
        left = expected_skills.flat_map do |skill, files|
          reader.skill_files_left_behind(@root.join(home, skill).to_s, files.keys)
                .map { |relative| "#{skill}/#{relative}" }
        end
        return if left.empty?

        finding("skills", :fail, "#{home} holds #{left.size} file(s) this version no longer writes: " \
                                 "#{first_three(left)}", "bin/rails g poetry:skill")
      end

      # Up to three of the paths by name, and that there are more.
      def first_three(paths) = "#{paths.first(3).join(", ")}#{", ..." if paths.size > 3}"

      # This version's skills, by folder. The usage skill is left out for
      # an app whose own components are not committed: its copy is written
      # from the loaded classes, which are not read here.
      def expected_skills
        @expected_skills ||= begin
          static = Object.new.extend(Generators::SkillsSection)
          sets = { "poetry-design" => static.design_skill_files, "poetry-component" => static.component_skill_files }
          uncommitted = !Poetry::Core::Registry.published_at?(@root) &&
                        Poetry::Core::HostComponents.declared_helpers(root: @root).any?
          uncommitted ? sets : sets.merge("poetry" => Poetry::Ui.runtime_skill_files(app_root: @root.to_s))
        end
      end

      # A policy that restricts styles refuses the style attributes the
      # components write, and nothing is raised: a bar draws empty.
      def content_security_policy
        directives = policy_directives
        return finding("csp", :skip, "the app sends no Content Security Policy") if directives.nil?

        attributes = directives["style_src_attr"]
        styles = directives["style_src"]
        allowed = attributes ? attributes.include?(:unsafe_inline) : styles&.include?(:unsafe_inline)
        restricted = attributes || styles || directives["default_src"]
        return finding("csp", :ok, "the policy allows style attributes") if allowed || !restricted

        finding("csp", :fail, "the Content Security Policy refuses style attributes, which Poetry's components " \
                              "write (a Progress bar's width, a Sidebar's)", "policy.style_src_attr :unsafe_inline")
      end

      # The directives the app's policy block sets, each with its symbol
      # arguments; nil where no policy block is written.
      def policy_directives
        reader = PolicyReader.new
        Dir.glob("config/**/*.rb", base: @root.to_s).each do |file|
          result = Prism.parse(@root.join(file).read)
          result.value.accept(reader) if result.success?
        end
        reader.directives
      end

      # Optimistic forms settle a failure through a refresh, which has to
      # morph: a setting of the layout's.
      def morphing
        templates = Dir.glob("app/{views,components}/**/*.erb", base: @root.to_s)
        users = templates.select { |file| @root.join(file).read.match?(OPTIMISTIC_FORM) }
        return finding("morphing", :skip, "the app uses no optimistic form") if users.empty?

        layouts = Dir.glob("app/views/layouts/**/*.erb", base: @root.to_s)
        if layouts.any? { |file| @root.join(file).read.match?(MORPHING) }
          return finding("morphing", :ok, "a layout turns morphing refreshes on for #{users.size} optimistic form(s)")
        end

        finding("morphing", :fail, "#{users.first} uses poetry_optimistic_form and no layout turns morphing " \
                                   "refreshes on", "<%= turbo_refreshes_with(method: :morph, scroll: :preserve) %>")
      end

      # An MCP App whose document links the app's own assets is drawn in a
      # host's sandbox, which is another origin: the page's module scripts
      # are refused there unless /assets/* answers with CORS headers, and
      # nothing is raised. The app draws and its buttons do nothing. Read
      # from config/ alone, so headers a proxy adds are not seen: a
      # warning, never a failure.
      def app_assets
        app = app_from_assets
        return finding("apps", :skip, "the app serves no MCP App from its own assets") if app.nil?

        config = config_code
        headers = config.find { |_file, code| code.match?(CORS_RULE) || code.match?(CORS_HEADER) }
        return finding("apps", :ok, "#{headers.first} sets CORS headers on the assets #{app} links") if headers

        host = config.find { |_file, code| code.match?(ASSET_HOST) }
        if host
          return finding("apps", :skip, "#{host.first} names an asset host, whose CORS headers are not read " \
                                        "here (#{app} links assets a host's sandbox loads from another origin)")
        end

        finding("apps", :warn, "#{app} links the app's own assets and nothing in config/ answers /assets/* " \
                               "with CORS headers, so a host's sandbox refuses the app's scripts",
                'gem "rack-cors", allowing any origin on resource "/assets/*"')
      end

      # What serves an MCP App from the app's assets: the first of the
      # app's files to build a document without writing its assets into
      # the page, else the docs site in the bundle (its plans app); nil
      # where neither does.
      def app_from_assets
        file = Dir.glob("{app,config,lib}/**/*.rb", base: @root.to_s).find do |path|
          reader = DocumentReader.new
          Prism.parse(@root.join(path).read).value.accept(reader)
          reader.inline.include?(false)
        end
        return "the MCP App in #{file}" if file

        "the docs site's plans app (poetry-docs)" if @specs.any? { |spec| spec.name == "poetry-docs" }
      end

      # The app's config files in order, each with its name and its code without the comment lines.
      def config_code
        Dir.glob("config/**/*.rb", base: @root.to_s).map do |file|
          [file, @root.join(file).read.gsub(COMMENT_LINE, "")]
        end
      end
    end
  end
end
