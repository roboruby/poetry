# frozen_string_literal: true

require "json"
require "open3"
require "fileutils"
require "tmpdir"
require "pathname"
require_relative "judge"

module Poetry
  module Eval
    # The generated-arm benchmark (the thesis test - protocol
    # pre-registered before the run). Frozen arms
    # measure the system's floor; this measures AGENT OUTPUT: per brief,
    # generation agent A works in a fixture host WITH poetry (the installed
    # agent surface: AGENTS.md section, materialized llms.txt/llms-full.txt,
    # bin/check), agent B in a raw-Tailwind twin - same model, same turn
    # budget, one identical prompt. Both outputs run the full mechanical
    # array, then the paired judge. Results schema: results-v1.
    #
    # Fairness mechanisms (each load-bearing):
    # - Hermetic generation: agents run through the claude CLI cwd'd into a
    #   tmp host OUTSIDE this repo, so the only context is the host's own
    #   files. assert_hermetic! is the runtime guarantee that host B's tree
    #   and the prompt never contain the house name (the assert_blind!
    #   discipline applied to generation).
    # - Unit isolation: every (task, arm) runs in its own fresh copy of the
    #   template host - units can never read sibling units' outputs (the
    #   shared-host pilot leaked finished views to later units, and the
    #   exposure was arm-asymmetric because raw arms finish first).
    # - One prompt, no arm conditionals: the treatment lives entirely in the
    #   host files (AGENTS.md is the app's own voice in both hosts).
    # - Symmetric no-<script> rule: neither agent ships page JS; native HTML
    #   capabilities are allowed. Poetry's wired controllers ARE the
    #   treatment; a raw app's missing JS is the reality the frozen arms
    #   already encode.
    # - No purge bias at capture time: the capture stylesheet compiles with
    #   the generated arms as an extra Tailwind @source, so arbitrary raw
    #   utilities render with full fidelity (rakelib/eval.rake).
    class Benchmark
      SCHEMA = "results-v1"
      UNDECIDED = %w[inconclusive error].freeze
      DEFAULT_MODEL = "claude-sonnet-5"
      # One budget, both arms. 40 because the poetry workflow legitimately
      # spends turns on its documented loop (read catalog -> write -> check
      # -> fix): at 24 the two heaviest briefs exhausted mid-loop while the
      # raw twin cruised at ~5-8 turns - a starved treatment arm measures
      # the cap, not the system.
      DEFAULT_MAX_TURNS = 40
      MAX_GENERATION_ATTEMPTS = 3
      HERMETIC_NEEDLE = "poetry"
      ARM_HOSTS = { "poetry" => "a", "raw_tailwind" => "b" }.freeze
      # The toolbelt asymmetry IS the treatment: host A's poetry surface is
      # runnable - bin/check plus the poetry MCP server (the remediation additions:
      # boot-free check/describe/list, attacking the turn-exhaustion tail
      # that cost menu/app_shell in the pre-registered run); host B has
      # nothing to run. `Skill` is in BOTH belts: the
      # asymmetry stays in the hosts' files - host A carries poetry's two
      # skills, host B has none, and --setting-sources project keeps
      # user-scoped skills out of both arms (the CLI's built-in skills
      # remain, a symmetric substrate).
      TOOLBELTS = {
        "poetry" => "Read,Glob,Grep,Write,Skill,Bash(bin/check:*)," \
                    "mcp__poetry__compose,mcp__poetry__check,mcp__poetry__describe_component," \
                    "mcp__poetry__list_components,mcp__poetry__list_blocks,mcp__poetry__describe_block",
        "raw_tailwind" => "Read,Glob,Grep,Write,Skill"
      }.freeze

      # The guided eval has two orthogonal knobs, because the belt
      # alone is not the treatment (the trace-smoke proved availability does
      # not drive adoption - the agent used compose):
      #
      #   POETRY_BENCH_BUILD_PAGE=1 - build_page is ALLOWED in the poetry
      #     belt. Set in BOTH the control and treatment of the guided eval,
      #     so build_page is advertised-AND-allowed in both and the control
      #     never wastes turns on a denied attempt (the confound the first
      #     trial-1 exposed: tools/list advertises build_page to every arm).
      #   POETRY_BENCH_GUIDED=1 - the host AGENTS.md ROUTES page briefs to
      #     build_page (guided_routing). Set in the treatment ONLY. This is
      #     the real treatment: the guided ENTRY, isolated from availability.
      #
      # GUIDED implies availability. The raw arm is never touched. The
      # resolved belt + both flags are recorded in the manifest, so a run is
      # reproducible from its own artifacts. Protocol: eval/guided.md.
      def self.build_page_available? = ENV["POETRY_BENCH_BUILD_PAGE"] == "1"
      def self.guided? = ENV["POETRY_BENCH_GUIDED"] == "1"

      # The installed treatment (POETRY_BENCH_INSTALLED=1): host A also
      # carries what `poetry:install --editor claude` leaves in an app
      # today and the first hosts did not have - the check hook that runs
      # on every template the agent writes, registered as the install
      # registers it - and the belt gains the icon lookup the server now
      # has. Off by default: the standing benchmark's hosts stay as they
      # were pre-registered, and a run with it on says so in its manifest.
      def self.installed? = ENV["POETRY_BENCH_INSTALLED"] == "1"

      # The check hook's script as the install copies it into an app.
      HOOK_TEMPLATE = "lib/generators/poetry/editor/templates/poetry-check-hook"
      # The entries the install registers it under, in .claude/settings.json:
      # after an edit, and when the agent is about to finish (a test holds
      # this to the generator's own constant).
      HOOK_SETTINGS = {
        "hooks" => {
          "PostToolUse" => [
            { "matcher" => "Edit|Write|MultiEdit",
              "hooks" => [{ "type" => "command", "command" => "bin/poetry-check-hook claude", "timeout" => 120 }] }
          ],
          "Stop" => [
            { "hooks" => [{ "type" => "command", "command" => "bin/poetry-check-hook claude stop", "timeout" => 120 }] }
          ]
        }
      }.freeze
      # The files the installed treatment adds, from the host's root.
      INSTALL_FILES = %w[bin/poetry-check-hook bin/poetry .claude/settings.json].freeze

      # The shell belt (POETRY_BENCH_SHELL=1): an agent with a shell and no
      # MCP server, the caller `bin/poetry` is for. Host A's belt is the
      # file tools and two commands, the app's launcher and `bin/rails`
      # (which answers `poetry:check` alone here); no MCP server is
      # configured, and bin/check is not written. The fixture's bin/poetry
      # is the real command line: it borrows the agent gem's bundle and is
      # told where the app is, since this checkout has neither. Off by
      # default, and the other knobs do not add to this belt.
      def self.shell? = ENV["POETRY_BENCH_SHELL"] == "1"

      # The files the shell belt's host has and the standing host does not.
      SHELL_FILES = %w[bin/poetry bin/rails].freeze

      # Host A's belt under POETRY_BENCH_SHELL=1. Edit and MultiEdit, and
      # the two commands typed with a leading `./`, joined it on 2026-11-25:
      # the runs before then refused them, and an agent told of an error
      # reaches for Edit first (eval/wording.md, the run with the hook).
      SHELL_BELT = "Read,Glob,Grep,Write,Edit,MultiEdit,Skill,Bash(bin/poetry:*),Bash(./bin/poetry:*)," \
                   "Bash(bin/rails:*),Bash(./bin/rails:*)"

      # Where the usage skill sends an agent for a component's contract
      # (POETRY_BENCH_SKILL_ROUTE): `family`, the shipped text, to the
      # family's reference file; `show`, to `bin/poetry show` for one
      # component, with the family's file kept for a whole family. The two
      # are run against each other (protocol: eval/routing.md).
      def self.skill_route
        name = ENV.fetch("POETRY_BENCH_SKILL_ROUTE", "family")
        return name if %w[family show].include?(name)

        raise ArgumentError, "unknown POETRY_BENCH_SKILL_ROUTE #{name.inspect} (family | show)"
      end

      # The skill's routing paragraph as shipped, and as the `show` route reads.
      ROUTES = [<<~SHIPPED, <<~ROUTED].freeze
        Load the reference for the family you are composing in - each file
        carries the full contracts (options, variants, slots, wiring, RULE
        lines) for its components:
      SHIPPED
        One component's contract: `bin/poetry show <name>` - what a call
        needs, on one screen. Several names go in one call (`bin/poetry show
        badge stat data_table`), and `--detail full` adds a component's RULE
        lines and wiring. A block's source: `bin/poetry show <name> --block`.
        Not sure what it is called: `bin/poetry search <words>`. With the
        poetry MCP server, `describe_component` gives the same. Each
        family's file below holds EVERY component of the family in full and
        runs to tens of thousands of characters: open one when the whole
        family is the subject, or when the app has neither `bin/poetry` nor
        the MCP server:
      ROUTED

      # The usage skill's SKILL.md under the route this run asks for. The
      # shipped paragraph has to be there to be replaced: a text that has
      # moved on stops the run, since it would be measured against itself.
      def self.route(text)
        return text if skill_route == "family"

        shipped, routed = ROUTES
        unless text.include?(shipped)
          raise Error, "the shipped routing paragraph was not found in SKILL.md - " \
                       "bring Benchmark::ROUTES up to date before a run with POETRY_BENCH_SKILL_ROUTE=show"
        end

        text.sub(shipped) { routed }
      end

      # The wording of the last-action rule in host A's text
      # (POETRY_BENCH_CHECK_WORDING): `poetry`, the shipped text, names
      # `bin/poetry check`; `rails` puts back the wording from before
      # 2026-11-25, which named `bin/rails poetry:check`, in the AGENTS.md
      # section, the usage skill and the llms.txt rule, so the two can be
      # run against each other (protocol: eval/wording.md).
      def self.check_wording
        name = ENV.fetch("POETRY_BENCH_CHECK_WORDING", "poetry")
        return name if %w[poetry rails].include?(name)

        raise ArgumentError, "unknown POETRY_BENCH_CHECK_WORDING #{name.inspect} (poetry | rails)"
      end

      # The last-action rule as shipped and as it read before, by the file
      # it is in: [shipped, earlier].
      WORDINGS = {
        "AGENTS.md" => [<<~SHIPPED, <<~EARLIER],
          - Check comes LAST: `bin/poetry check <the files you wrote>` as the FINAL
            action, after the last edit (unknown components/slots/variants/wiring,
            icon names, enum values, typed-slot props, helper + setter arity,
            yield-less blocks, setter keywords, required content blocks,
            required slots, component templates Herb will not compile,
            did-you-mean, `--json` for JSON; it does not boot the app. No
            `bin/poetry` in the app yet, or no poetry-agent in its bundle:
            `bin/rails poetry:check`.
            `poetry:install` adds the `herb` gem it parses with, unless Rails
            brings it). An edit
        SHIPPED
          - Check comes LAST: `bin/rails poetry:check` as the FINAL action, after
            the last edit (unknown components/slots/variants/wiring, icon names,
            enum values, typed-slot props, helper + setter arity, yield-less
            blocks, setter keywords, required content blocks, required slots,
            component templates Herb will not compile, did-you-mean,
            `POETRY_CHECK_JSON=1` for JSON; `poetry:install` adds the `herb` gem it
            parses with, unless Rails brings it). An edit
        EARLIER
        "SKILL.md" => [<<~SHIPPED, <<~EARLIER],
          - Check comes LAST: run `bin/poetry check <the files you wrote>` (or
            the poetry MCP `check` tool; neither boots the app) as the FINAL action, after
            your last edit. No `bin/poetry` in the app yet, or no poetry-agent
            in its bundle: `bin/rails poetry:check`. An edit made after your last check is
            unverified markup - re-run check before finishing, every time.
        SHIPPED
          - Check comes LAST: run `bin/rails poetry:check` (or the poetry MCP
            `check` tool - instant, no app boot) as the FINAL action, after
            your last edit. An edit made after your last check is unverified
            markup - re-run check before finishing, every time.
        EARLIER
        "llms" => [
          "run `bin/poetry check <the files you wrote>` as the final action after the last edit " \
          "(`bin/rails poetry:check` in an app with no `bin/poetry` or no poetry-agent in its bundle) - it validates",
          "run `bin/rails poetry:check` as the final action after the last edit - it validates"
        ]
      }.freeze

      # A text of host A in the wording this run asks for. The shipped
      # wording has to be there to be replaced: a text that has moved on
      # stops the run, since it would otherwise be measured against itself.
      def self.reword(text, kind)
        return text if check_wording == "poetry"

        shipped, earlier = WORDINGS.fetch(kind)
        unless text.include?(shipped)
          raise Error, "the shipped wording of the last-action rule was not found in #{kind} - " \
                       "bring Benchmark::WORDINGS up to date before a run with POETRY_BENCH_CHECK_WORDING=rails"
        end

        text.sub(shipped) { earlier }
      end

      def self.toolbelt(arm)
        belt = TOOLBELTS.fetch(arm)
        return belt unless arm == "poetry"
        return SHELL_BELT if shell?

        belt = "#{belt},mcp__poetry__build_page" if build_page_available? || guided?
        belt = "#{belt},mcp__poetry__find_icon" if installed?
        belt
      end

      def self.resolved_toolbelts = TOOLBELTS.keys.to_h { |arm| [arm, toolbelt(arm)] }

      # The brand colors both arms can be given (POETRY_BENCH_BRAND=indigo).
      # In the first runs the plain agent chose its own accent while the
      # other worked in the neutral default theme under a rule to stay on
      # its tokens, and the judge credited color in 62% of the votes the
      # plain arm won. With a brand, both hosts state the same color: the
      # plain host as a palette color, host A as its theme's primary, which
      # the capture stylesheet then holds. Off by default.
      BRANDS = {
        "indigo" => {
          "words" => "indigo (Tailwind's indigo-600, #4f46e5)",
          "light" => { "primary" => "oklch(0.511 0.262 276.966)", "primary-foreground" => "oklch(0.985 0 0)" },
          "dark" => { "primary" => "oklch(0.585 0.233 277.117)", "primary-foreground" => "oklch(0.985 0 0)" }
        }
      }.freeze

      # The brand this run names, or nil; an unknown name stops the run.
      def self.brand
        name = ENV["POETRY_BENCH_BRAND"].to_s
        return if name.empty?
        return name if BRANDS.key?(name)

        raise ArgumentError, "unknown POETRY_BENCH_BRAND #{name.inspect} (known: #{BRANDS.keys.join(", ")})"
      end

      # The brand as the capture stylesheet takes it: the theme's primary,
      # light and dark, after the theme's own tokens.
      def self.brand_css(name)
        brand = BRANDS.fetch(name)
        tokens = ->(mode) { brand.fetch(mode).map { |token, value| "--#{token}: #{value};" }.join(" ") }
        ":root { #{tokens.call("light")} }\n.dark { #{tokens.call("dark")} }\n"
      end

      # The line each host's AGENTS.md gains: the same color, said the way
      # that host builds with color.
      def self.brand_note(arm)
        name = brand
        return "" unless name

        words = BRANDS.fetch(name).fetch("words")
        return "- The product's brand color is #{words}: use it as the accent.\n" unless arm == "poetry"

        "- The product's brand color is #{words}. The theme's `primary` token is that color: reach it as\n  " \
          "`primary` (`bg-primary`, `text-primary`, a default button), never as a palette class.\n"
      end
      # CLAUDE.md is byte-identical in both hosts: the project-memory hook
      # the claude CLI auto-loads must not itself be a treatment.
      COMMON_CLAUDE_MD = <<~MD
        Read AGENTS.md for how UI is built in this application before writing any view.
      MD

      class Error < StandardError; end
      # A hermeticity breach invalidates the experiment - it must abort the
      # run, never degrade into a recorded per-unit error.
      class HermeticityError < Error; end
      # Turn-budget exhaustion is deterministic at a fixed budget: retrying
      # it re-spends the whole budget for the same outcome, so it skips the
      # retry loop and records as an error unit (its cost still receipts -
      # the envelope carries total_cost_usd even on error_max_turns).
      class MaxTurnsError < Error; end

      def initialize(results_root:,
                     model: ENV.fetch("POETRY_BENCH_MODEL", DEFAULT_MODEL),
                     max_turns: Integer(ENV.fetch("POETRY_BENCH_MAX_TURNS", DEFAULT_MAX_TURNS.to_s)),
                     hosts_root: ENV.fetch("POETRY_BENCH_HOSTS", File.join(Dir.tmpdir, "ui-eval-bench-hosts")),
                     ui_root: Poetry::Ui.root)
        @results_root = Pathname(results_root)
        @model = model
        @max_turns = max_turns
        @hosts_root = Pathname(hosts_root)
        @ui_root = Pathname(ui_root)
        @usage_mutex = Mutex.new
        @receipted_cost_usd = 0.0
        @calls = 0
      end

      attr_reader :model, :max_turns, :hosts_root, :results_root, :receipted_cost_usd, :calls

      def host_root(arm)
        @hosts_root.join(ARM_HOSTS.fetch(arm))
      end

      def generated_root
        @results_root.join("generated")
      end

      # ----------------------------------------------------------------- hosts

      # Build (or refresh) the twin fixture hosts. Token-free. Host A gets
      # the real installed agent surface - the canonical AGENTS.md section
      # from the poetry:agents generator, llms.txt/llms-full.txt materialized
      # from the live registry (the exact text the engine's routes serve),
      # and bin/check wrapping `rake poetry:check`. Host B is the twin with
      # the poetry surface absent - and provably absent (assert_hermetic!).
      def build_hosts!
        require "generators/poetry/agents_section"
        require "generators/poetry/skills_section"

        ARM_HOSTS.each_key do |arm|
          # Reset the template's views dir: every unit gets a fresh COPY of
          # this template (unit_host), so nothing generated may sit here.
          views = host_root(arm).join("app/views/eval")
          FileUtils.rm_rf(views)
          FileUtils.mkdir_p(views)
        end
        write_common_files
        write_host_a
        write_host_b
        self.class.assert_hermetic!(host_root("raw_tailwind"))
        [host_root("poetry"), host_root("raw_tailwind")]
      end

      # ------------------------------------------------------------ generation

      # Generate one arm of one task: a fresh claude CLI agent in ITS OWN
      # copy of the arm's template host (unit isolation - a shared host let
      # late units read earlier units' finished views, and since raw arms
      # finish fast and ran first, the exposure was asymmetric; caught by
      # transcript audit mid-run and regenerated). The identical prompt,
      # the arm's toolbelt. The artifact is the file the agent wrote,
      # harvested into results/generated/ (an absent/empty artifact becomes
      # a truthful placeholder that renders blank - a recorded outcome,
      # never a crash). Returns the manifest entry. Blast-radius rule:
      # infra failures retry, then the unit is recorded as an error entry
      # by the caller.
      def generate_unit(task:, brief:, arm:)
        host = unit_host(task, arm)
        prompt = self.class.generation_prompt(task: task, brief: brief)
        self.class.assert_hermetic!(host, prompt: prompt) if arm == "raw_tailwind"
        view = host.join("app/views/eval/#{task}.html.erb")
        FileUtils.rm_f(view)

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        begin
          envelope = claude_generate(prompt, host: host, toolbelt: self.class.toolbelt(arm))
          # The order of the calls, for a run that asks what an agent did
          # last (the shell belt's): the tally below cannot say.
          trace = if self.class.shell?
                    { "trace" => envelope.fetch("poetry_bench_trace", []),
                      "reading" => envelope.fetch("poetry_bench_reading", {}) }
                  else
                    {}
                  end
          trace.merge(
            "cost_usd" => envelope["total_cost_usd"].to_f.round(4),
            "num_turns" => envelope["num_turns"],
            "duration_s" => (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(1),
            "attempts" => envelope.fetch("poetry_bench_attempts"),
            # The tool-call tally: build_page adoption is auditable
            # per unit, so a null composition result is legible (tool unused
            # vs used-but-ineffective).
            "tools" => envelope.fetch("poetry_bench_tools", []).tally,
            "artifact" => view.exist? && view.size.positive?
          )
        ensure
          # Even a unit that errored out leaves its truthful artifact (the
          # file it wrote, or a placeholder that renders blank) so every
          # downstream stage still sees a complete pair.
          harvest(view, task, arm)
        end
      end

      # Parse the claude stream-json NDJSON: [result envelope, tool_use
      # names]. Assistant messages carry the tool_use blocks (the adoption
      # trace); the lone {"type":"result"} object is the usage envelope.
      # Pure, so the parse is unit-tested without spawning the CLI.
      def self.parse_generation_stream(out)
        envelope = nil
        tools = []
        out.each_line do |line|
          obj = begin
            JSON.parse(line)
          rescue JSON::ParserError
            next
          end
          case obj["type"]
          when "result" then envelope = obj
          when "assistant"
            Array(obj.dig("message", "content")).each do |block|
              tools << block["name"] if block.is_a?(Hash) && block["type"] == "tool_use"
            end
          end
        end
        [envelope, tools]
      end

      # The agent's tool calls in the order it made them, each as one
      # line: the tool, and for a shell command the command, for a written
      # file its path. A call that came back as an error (the belt refused
      # it, or the command failed) ends with the first words of what came
      # back, so a check that never ran is not read as one. A file is named
      # from the unit's host, never by the machine's own path. What
      # "checked last" is read from.
      def self.generation_trace(out, host: nil)
        calls = []
        ended = {}
        folders = host ? [host.to_s, (File.realpath(host.to_s) if File.exist?(host.to_s))].compact.uniq : []
        # The host's folder cut from a text: a file inside it by its path
        # from the host, the folder itself as a dot.
        # A file outside the host is named from the home folder, and a
        # tool result the CLI saved there without its project folder,
        # whose name spells the host's path.
        local = lambda do |text|
          inside = folders.reduce(text.to_s) { |words, folder| words.gsub("#{folder}/", "").gsub(folder, ".") }
          inside.gsub(%r{#{Regexp.escape(Dir.home)}/\.claude/projects/[^/\s]+}, "~/.claude/projects/-")
                .gsub(Dir.home, "~")
        end
        out.each_line do |line|
          obj = begin
            JSON.parse(line)
          rescue JSON::ParserError
            next
          end
          # A line's "message" is an object for the agent's and the tools'
          # turns, and plain text on a few of the CLI's own lines.
          message = obj["message"] if obj.is_a?(Hash)
          next unless message.is_a?(Hash)

          Array(message["content"]).each do |block|
            next unless block.is_a?(Hash)

            case block["type"]
            when "tool_use"
              input = block["input"].is_a?(Hash) ? block["input"] : {}
              detail = input["command"] || input["file_path"]
              call = detail ? "#{block["name"]}: #{local.call(detail).strip[0, 240]}" : block["name"].to_s
              calls << [block["id"], call]
            when "tool_result"
              ended[block["tool_use_id"]] = local.call(result_words(block["content"]))[0, 90] if block["is_error"]
            end
          end
        end
        calls.map { |id, call| ended.key?(id) ? "#{call} [error: #{ended[id]}]" : call }
      end

      # How many characters a unit's tools handed the agent, by where they
      # came from: the usage skill's family reference files, the rest of
      # the skills, the command line, and everything together. Counted from
      # the stream, so a run can ask what an agent read without keeping it.
      def self.generation_reading(out)
        asked = {}
        read = { "family" => 0, "skills" => 0, "command_line" => 0, "all" => 0 }
        out.each_line do |line|
          obj = begin
            JSON.parse(line)
          rescue JSON::ParserError
            next
          end
          message = obj["message"] if obj.is_a?(Hash)
          next unless message.is_a?(Hash)

          Array(message["content"]).each do |block|
            next unless block.is_a?(Hash)

            case block["type"]
            when "tool_use" then asked[block["id"]] = reading_source(block)
            when "tool_result"
              size = result_text(block["content"]).size
              read["all"] += size
              source = asked[block["tool_use_id"]]
              read[source] += size if source
            end
          end
        end
        read
      end

      # A shell command that runs `bin/poetry`: at its start, or after a
      # separator. A command that only names the file (`ls bin/poetry`) is not one.
      COMMAND_LINE = %r{(?:\A|[;&|(])\s*(?:\./)?bin/poetry\b}

      # Which of the counted sources a tool call reads from, or nil.
      def self.reading_source(block)
        input = block["input"].is_a?(Hash) ? block["input"] : {}
        path = input["file_path"].to_s
        return "family" if block["name"] == "Read" && path.include?(".claude/skills/poetry/references/")
        return "skills" if block["name"] == "Skill" || (block["name"] == "Read" && path.include?(".claude/skills/"))

        "command_line" if block["name"] == "Bash" && input["command"].to_s.match?(COMMAND_LINE)
      end

      # A tool result's text as the agent was handed it.
      def self.result_text(content)
        content.is_a?(Array) ? content.filter_map { |part| part["text"] if part.is_a?(Hash) }.join : content.to_s
      end

      # A tool result's words on one line.
      def self.result_words(content)
        text = content.is_a?(Array) ? content.filter_map { |part| part["text"] if part.is_a?(Hash) }.join(" ") : content
        text.to_s.gsub(/\s+/, " ").strip
      end

      # The ONE generation prompt - no arm parameter can exist, so no arm
      # conditional can creep in. Everything arm-specific reaches the agent
      # through its host's own files (AGENTS.md et al).
      def self.generation_prompt(task:, brief:)
        <<~PROMPT
          You are building one view in this Rails application.

          Read AGENTS.md first and follow how UI is built in this app.

          The brief: #{brief}

          Write the finished template to app/views/eval/#{task}.html.erb (create the file; overwrite if present).

          Rules:
          - Your tools are Read, Glob, Grep, and Write, plus any checking tools AGENTS.md documents. General shell commands are unavailable.
          - One self-contained ERB template. No partials, no layout code, no <script> tags, no external assets, nothing this application does not already provide.
          - Tailwind CSS v4 is compiled with full utility coverage for the classes you use.
          - If a behavior would need app JavaScript beyond what this application already wires, prefer native HTML capabilities (details/summary, popover, dialog, form controls, links).
          - The template renders inside the app layout on a desktop viewport (1024x768): compose the full section the brief describes.
          - When the file is written and final, reply with exactly: DONE
        PROMPT
      end

      # The hermeticity invariant, enforced at runtime (never a convention):
      # the raw_tailwind host's path, tree, and the prompt must not contain
      # the house name in any case. A leak here would un-blind the control
      # arm of the experiment.
      def self.assert_hermetic!(host_root, prompt: nil)
        leaks = []
        leaks << "prompt" if prompt&.downcase&.include?(HERMETIC_NEEDLE)
        leaks << "host path #{host_root}" if host_root.to_s.downcase.include?(HERMETIC_NEEDLE)
        Dir.glob(Pathname(host_root).join("**/*").to_s, File::FNM_DOTMATCH).each do |path|
          next unless File.file?(path)

          relative = Pathname(path).relative_path_from(host_root).to_s
          leaks << "file name #{relative}" if relative.downcase.include?(HERMETIC_NEEDLE)
          leaks << "file body #{relative}" if File.read(path).downcase.include?(HERMETIC_NEEDLE)
        end
        raise HermeticityError, "raw_tailwind host is not hermetic: #{leaks.uniq.join(", ")}" if leaks.any?
      end

      # ------------------------------------------------------------- aggregate

      GATE_BUCKET_RULES = {
        "slop" => /\A(?:design_slop|no_raw_colors)\z/,
        "a11y" => /
          aria|label|a11y|accessib|announc|semantic|landmark|focus|keyboard|
          heading|role|apg|reachable|hover|named|kbd
        /x,
        "content" => /content|described|title_and_body/
      }.freeze

      def self.gate_bucket(gate)
        GATE_BUCKET_RULES.each { |bucket, pattern| return bucket if gate.to_s.match?(pattern) }
        "structure"
      end

      # Fold the three stage outputs into the results-v1 payload. Pure -
      # unit-tested without any CLI. Only tasks judged AND scored count;
      # anything else is listed in "incomplete" rather than silently dropped.
      def self.aggregate(scorecard:, verdicts:, manifest:, meta: {})
        judged = verdicts.fetch("tasks", {})
        tasks = judged.keys.select { |task| scorecard.dig("tasks", task, "arms")&.size&.== 2 }.sort
        arms = ARM_HOSTS.keys

        records = tasks.to_h do |task|
          [task, {
            "brief" => judged[task]["brief"],
            "generation" => manifest.dig("units", task) || {},
            "gates" => arms.to_h { |arm| [arm, scorecard.dig("tasks", task, "arms", arm, "cross_arm")] },
            "verdict" => judged[task]["verdict"],
            "axes" => axis_winners(judged[task]["axis_tallies"]),
            "swap_consistency" => judged[task]["swap_consistency"]
          }]
        end

        overall = records.values.map { |record| record["verdict"] }.tally
        decided = records.values.reject { |record| UNDECIDED.include?(record["verdict"]) }
        wins = decided.count { |record| record["verdict"] == "poetry" }
        rates = gate_pass_rates(records, arms)

        {
          "schema" => SCHEMA,
          "meta" => meta,
          "tasks" => records,
          "incomplete" => (judged.keys - tasks).sort,
          "summary" => {
            "overall" => overall,
            "win_rate" => {
              "poetry_headline" => ratio(wins, records.size),
              "poetry_decided" => ratio(wins, decided.size)
            },
            "axes" => axis_summary(records, arms),
            "gate_pass_rates" => rates,
            "gate_deltas_ranked" => gate_deltas(rates, arms),
            "bucket_deltas" => bucket_deltas(records, arms),
            "failure_taxonomy" => failure_taxonomy(records, arms)
          },
          "predictions" => predictions(records, arms, wins)
        }
      end

      def self.predictions(records, arms, wins)
        bucket = bucket_deltas(records, arms)
        top_two = bucket.keys.first(2).sort
        raw_composition = records.select { |_, record| record["axes"]["composition"] == "raw_tailwind" }.keys
        {
          "p1_overall" => {
            "registered" => "poetry wins overall >= 70%",
            "observed" => ratio(wins, records.size),
            "held" => !records.empty? && wins.fdiv(records.size) >= 0.70
          },
          "p2_widest_gaps" => {
            "registered" => "gate pass-rate gap widest on a11y + design-slop",
            "observed_bucket_deltas" => bucket,
            "held" => top_two == %w[a11y slop]
          },
          "p3_blocks_signal" => {
            "registered" => "raw_tailwind winning any composition axis is the Blocks signal",
            "tasks_where_raw_won_composition" => raw_composition,
            "triggered" => raw_composition.any?
          }
        }
      end

      # Per-axis winner for one task: the arm with more votes on that axis;
      # a tie is honest ("tied").
      def self.axis_winners(axis_tallies)
        (axis_tallies || {}).transform_values do |tally|
          best = tally.max_by { |_, votes| votes }
          tally.values.count(best.last) > 1 ? "tied" : best.first
        end
      end

      def self.axis_summary(records, arms)
        Judge::AXES.to_h do |axis|
          winners = records.values.map { |record| record["axes"][axis] }
          [axis, (arms + ["tied"]).to_h { |winner| [winner, winners.count(winner)] }]
        end
      end

      # Pass rate per gate NAME per arm, across every task the gate ran in
      # (gate names recur across tasks: focus_visible_treatment, design_slop,
      # content_complete...).
      def self.gate_pass_rates(records, arms)
        arms.to_h do |arm|
          runs = Hash.new { |hash, key| hash[key] = [] }
          records.each_value do |record|
            (record.dig("gates", arm) || {}).each { |gate, pass| runs[gate] << pass }
          end
          [arm, runs.sort.to_h { |gate, passes| [gate, ratio(passes.count(true), passes.size)] }]
        end
      end

      # Gates ranked by how much more often the poetry arm passes them -
      # the pre-registered "gate pass-rate gap" surface, per gate.
      def self.gate_deltas(rates, arms)
        lead, trail = arms
        rows = rates.fetch(lead).filter_map do |gate, entry|
          other = rates.dig(trail, gate)
          next unless other

          { "gate" => gate, "bucket" => gate_bucket(gate),
            "delta" => (entry["rate"] - other["rate"]).round(3), "runs" => entry["of"] }
        end
        rows.sort_by { |row| [-row["delta"], row["gate"]] }
      end

      # Bucket-level pass-rate deltas (poetry minus raw), sorted widest
      # first - the mechanical check behind prediction p2.
      def self.bucket_deltas(records, arms)
        lead, trail = arms
        totals = Hash.new { |hash, key| hash[key] = { lead => [], trail => [] } }
        records.each_value do |record|
          arms.each do |arm|
            (record.dig("gates", arm) || {}).each { |gate, pass| totals[gate_bucket(gate)][arm] << pass }
          end
        end
        deltas = totals.to_h do |bucket, passes|
          delta = passes[lead].count(true).fdiv(passes[lead].size) -
                  passes[trail].count(true).fdiv(passes[trail].size)
          [bucket, delta.round(3)]
        end
        deltas.sort_by { |_, delta| -delta }.to_h
      end

      def self.failure_taxonomy(records, arms)
        arms.to_h do |arm|
          failed = Hash.new { |hash, key| hash[key] = [] }
          records.each do |task, record|
            (record.dig("gates", arm) || {}).each { |gate, pass| failed[gate] << task unless pass }
          end
          [arm, failed.sort_by { |_, tasks| -tasks.size }.to_h]
        end
      end

      def self.ratio(numerator, denominator)
        { "n" => numerator, "of" => denominator,
          "rate" => denominator.zero? ? nil : numerator.fdiv(denominator).round(3) }
      end

      private

      # ---------------------------------------------------------- host content

      def write_common_files
        ARM_HOSTS.each_key do |arm|
          host_root(arm).join("CLAUDE.md").write(COMMON_CLAUDE_MD)
          host_root(arm).join("app/views/eval/.keep").write("")
        end
      end

      def write_host_a
        host = host_root("poetry")
        registry = Poetry::Ui.registry
        llms = Poetry::Core::LlmsText.new(registry: registry)
        host.join("llms.txt").write(self.class.reword(llms.index, "llms"))
        host.join("llms-full.txt").write(self.class.reword(llms.full, "llms"))
        section = self.class.reword(agents_section_text, "AGENTS.md")
        return write_shell_host(host, section) if self.class.shell?

        host.join("AGENTS.md").write(<<~MD + guided_routing + section)
          # AGENTS.md

          Rails 8 + Tailwind CSS v4 application. UI is built with the poetry
          component library (ViewComponent + Stimulus helpers).

          Fixture notes (this checkout has no booted server):

          - The machine catalog routes are materialized as files here:
            `/poetry/llms.txt` -> `llms.txt`, `/poetry/llms-full.txt` -> `llms-full.txt`.
          - Run the markup linter as `bin/check app/views/eval/<file>.html.erb`
            (wraps `bin/rails poetry:check`).
          - The `poetry` MCP server is configured in `.mcp.json` (per the section
            below) - its `check` tool takes ERB source directly and returns
            instantly; `bin/check` boots the app (~15s a run).
          #{self.class.brand_note("poetry")}
        MD
        SHELL_FILES.each { |relative| FileUtils.rm_f(host.join(relative)) }
        write_bin_check(host)
        write_mcp_config(host)
        write_skills(host)
        self.class.installed? ? write_install_hook(host) : remove_install_hook(host)
      end

      # Host A for the shell belt: the same section and catalog files, the
      # two commands the section names, and nothing of the MCP server or of
      # the fixture's own bin/check. The notes say only that the commands
      # run here, so the section's own rule is what tells an agent how to
      # check.
      def write_shell_host(host, section)
        host.join("AGENTS.md").write(<<~MD + section)
          # AGENTS.md

          Rails 8 + Tailwind CSS v4 application. UI is built with the poetry
          component library (ViewComponent + Stimulus helpers).

          Fixture notes (this checkout has no booted server):

          - The machine catalog routes are materialized as files here:
            `/poetry/llms.txt` -> `llms.txt`, `/poetry/llms-full.txt` -> `llms-full.txt`.
          - The commands the section below names run here: `bin/poetry`, and
            `bin/rails` for `poetry:check`. No MCP server is configured.
          #{self.class.brand_note("poetry")}
        MD
        %w[bin/check .mcp.json].each { |relative| FileUtils.rm_f(host.join(relative)) }
        # With the installed treatment the host carries the hook as well.
        # The commands are written after it: the hook's bin/poetry here is
        # the command line itself, not the stand-in a standing host gets.
        FileUtils.mkdir_p(host.join("bin"))
        self.class.installed? ? write_install_hook(host) : remove_install_hook(host)
        write_skills(host)
        write_shell_commands(host)
      end

      # The shell belt's two commands. bin/poetry is the command line
      # itself, as an app's launcher runs it, with the agent gem's bundle
      # (this checkout has none) and the host named as the app. bin/rails
      # answers the one task the earlier wording names, through the gem
      # checkout's task, as bin/check does.
      def write_shell_commands(host)
        FileUtils.mkdir_p(host.join("bin"))
        launcher = host.join("bin/poetry")
        launcher.write(<<~RUBY)
          #!/usr/bin/env ruby
          # frozen_string_literal: true

          # Fixture launcher for the command line: this checkout has no bundle
          # of its own, so it borrows the agent gem's and says where the app is.
          host = File.expand_path("..", __dir__)
          ENV["BUNDLE_GEMFILE"] = #{agent_gemfile.to_s.inspect}
          ENV["BUNDLE_LOCKFILE"] = #{"#{agent_gemfile}.lock".inspect}
          require "bundler/setup"
          require "poetry/core/cli"
          Poetry::Core::CLI.define_singleton_method(:app_root) { host }
          exit Poetry::Core::CLI.run(ARGV)
        RUBY
        launcher.chmod(0o755)
        rails = host.join("bin/rails")
        rails.write(<<~RUBY)
          #!/usr/bin/env ruby
          # frozen_string_literal: true

          # Fixture stand-in for an app's bin/rails: this checkout has no app to
          # boot, so the one task it answers, poetry:check, goes to the gem
          # checkout's task.
          host = File.expand_path("..", __dir__)
          task = ARGV.first.to_s
          unless task == "poetry:check" || task.match?(/\\Apoetry:check\\[.+\\]\\z/)
            warn "bin/rails: only poetry:check and poetry:check[<templates>] run in this fixture"
            exit 64
          end
          paths = task[/\\[(.+)\\]/, 1].to_s.split(",")
          targets = paths.empty? ? [File.join(host, "app/**/*.html.erb")] : paths.map { |path| File.expand_path(path, host) }
          # The caller's bundle is not this task's: bin/poetry hands down the
          # agent gem's when it runs this for `check --boot`.
          %w[BUNDLE_GEMFILE BUNDLE_LOCKFILE RUBYOPT RUBYLIB].each { |name| ENV.delete(name) }
          Dir.chdir(#{@ui_root.to_s.inspect})
          exec "bundle", "exec", "rake", "poetry:check[\#{targets.join(",")}]"
        RUBY
        rails.chmod(0o755)
      end

      # The guided treatment's routing (POETRY_BENCH_GUIDED=1 only):
      # the belt carries build_page, but the smoke proved availability alone
      # does not drive adoption - compose's "CALL THIS FIRST for every brief"
      # wins. So the treatment ALSO routes page briefs to build_page, stated
      # first in AGENTS.md. This is the hypothesis the eval tests: does the
      # guided ENTRY (not just the tool's presence) move composition. It is
      # hermetic and guided-run-only - the shipped compose-first doctrine
      # is untouched until an eval result justifies changing it.
      def guided_routing
        return "" unless self.class.guided?

        <<~MD
          ## Building a page? Call build_page FIRST

          For a full PAGE, screen, dashboard, or view - anything beyond a
          single component - call the poetry MCP `build_page` tool FIRST,
          before `compose` or any ERB. It runs a guided workflow (probe ->
          plan -> direct -> snippets -> verify): it plans the page
          architecture (section order, the states a real screen needs, edge
          cases), derives the creative direction from the theme, routes you to
          the source, and gates on `check`. Use `compose` directly only for
          single-component work.

        MD
      end

      # The two Claude Code skills, written exactly as `rails g poetry:skill`
      # installs them - host A's fourth agent surface.
      # Host B gets none; with --setting-sources project on both arms, the
      # project skills ARE the arm's whole non-built-in skill surface.
      def write_skills(host)
        design = Object.new.extend(Poetry::Generators::SkillsSection)
        usage = Poetry::Ui.skill_files.to_h do |relative, content|
          [relative, relative == "SKILL.md" ? self.class.route(self.class.reword(content, "SKILL.md")) : content]
        end
        { ".claude/skills/poetry" => usage,
          ".claude/skills/poetry-design" => design.design_skill_files }.each do |dir, files|
          files.each do |relative, content|
            path = host.join(dir, relative)
            FileUtils.mkdir_p(path.dirname)
            path.write(content)
          end
        end
      end

      def write_host_b
        host_root("raw_tailwind").join("AGENTS.md").write(<<~MD + self.class.brand_note("raw_tailwind"))
          # AGENTS.md

          Rails 8 + Tailwind CSS v4 application. UI is hand-authored: semantic
          HTML with Tailwind utility classes directly in the ERB templates -
          there is no component library in this app.

          - Views live under `app/views/`.
          - The full Tailwind v4 utility set is available.
          - Keep markup semantic and accessible.
        MD
      end

      # The canonical marker-bounded AGENTS.md section, from the same module
      # `rails g poetry:agents` uses - the host shows agents exactly what an
      # installed app shows them.
      def agents_section_text
        Object.new.extend(Poetry::Generators::AgentsSection).agents_section
      end

      def write_bin_check(host)
        bin = host.join("bin")
        FileUtils.mkdir_p(bin)
        check = bin.join("check")
        check.write(<<~SH)
          #!/usr/bin/env bash
          # Markup linter (fixture wrapper for `bin/rails poetry:check`).
          set -euo pipefail
          target="${1:?usage: bin/check <template.html.erb>}"
          case "$target" in /*) abs="$target" ;; *) abs="$PWD/$target" ;; esac
          cd #{@ui_root.to_s.inspect} && exec bundle exec rake "poetry:check[$abs]"
        SH
        check.chmod(0o755)
      end

      # A host built for the installed treatment is built over for the
      # next run: without the treatment it carries none of its files.
      def remove_install_hook(host)
        INSTALL_FILES.each { |relative| FileUtils.rm_f(host.join(relative)) }
      end

      # What an install leaves in an app for Claude Code: the check hook,
      # byte for byte, registered as the generator registers it. The hook
      # runs `bin/poetry check <templates> --since HEAD` after an edit and
      # `bin/poetry check --changed` at a stop; this fixture has no app and
      # no bundle of its own, so its bin/poetry hands that one command to
      # the gem checkout's task, as bin/check does, and prints the findings
      # in the document the command line prints. The fixture is no
      # repository, so at a stop every template it holds counts as changed.
      def write_install_hook(host)
        hook = host.join("bin/poetry-check-hook")
        hook.write(@ui_root.join(HOOK_TEMPLATE).read)
        hook.chmod(0o755)
        settings = host.join(".claude/settings.json")
        FileUtils.mkdir_p(settings.dirname)
        settings.write("#{JSON.pretty_generate(HOOK_SETTINGS)}\n")
        FileUtils.rm_f(host.join("bin/rails"))
        launcher = host.join("bin/poetry")
        launcher.write(<<~RUBY)
          #!/usr/bin/env ruby
          # frozen_string_literal: true

          # Fixture stand-in for an app's bin/poetry: this checkout has no app
          # and no bundle of its own, so the one command the check hook runs,
          # `check`, goes to the gem checkout's task, and its findings come
          # back in the document the command line prints.
          require "json"
          require "open3"

          host = Dir.pwd
          words = ARGV.dup
          unless words.shift == "check"
            warn "bin/poetry: only check runs in this fixture"
            exit 64
          end
          since = words.index("--since")
          words.slice!(since, 2) if since
          paths = words.reject { |word| word.start_with?("--") }
          targets = paths.empty? ? [File.join(host, "app/**/*.html.erb")] : paths.map { |path| File.expand_path(path, host) }
          out, err, status = Open3.capture3({ "POETRY_CHECK_JSON" => "1" }, "bundle", "exec", "rake",
                                            "poetry:check[\#{targets.join(",")}]", chdir: #{@ui_root.to_s.inspect})
          findings = begin
            JSON.parse(out)
          rescue JSON::ParserError
            nil
          end
          unless findings.is_a?(Array)
            puts JSON.generate("poetry" => 1, "code" => "ERR_COMMAND_FAILED", "suggestions" => [],
                               "error" => "the check did not run (exit \#{status.exitstatus}): \#{err.lines.last(3).join.strip}")
            exit 1
          end
          findings.each { |finding| finding["file"] = finding["file"].to_s.delete_prefix("\#{host}/") }
          errors = findings.count { |finding| finding["severity"] == "error" }
          puts JSON.generate("poetry" => 1, "type" => "check",
                             "data" => { "verdict" => errors.zero? ? "PASS" : "FAIL", "errors" => errors,
                                         "warnings" => findings.size - errors, "findings" => findings })
          exit(errors.zero? ? 0 : 1)
        RUBY
        launcher.chmod(0o755)
      end

      # The bundle the server runs out of. The executable has shipped in
      # the poetry-agent gem since 2026-08-26, and this gem's own bundle
      # does not carry that gem: pointed at it, the server closed at once
      # and the agent worked with no MCP tool at all (the first run after
      # the move, 2026-11-18, found it). The agent gem's bundle is core,
      # the icons, this gem and the server - what an installed app bundles.
      # The lockfile is named beside it: Bundler hands BUNDLE_LOCKFILE down
      # to every child, and a server started with another Gemfile under
      # this gem's inherited lockfile resolves against it and rewrites it
      # (it did, once: this gem's lock came out holding the agent gem's
      # dependencies). The agents themselves start outside the harness's
      # bundle for the same reason (claude_generate).
      def agent_gemfile = @ui_root.join("../poetry-agent/Gemfile").expand_path

      # The poetry MCP server for host A: the fixture host has no
      # Gemfile of its own, so the server runs out of the agent gem's
      # bundle (agent_gemfile) - what an installed app's plain
      # `bundle exec poetry-agent` resolves to. Loaded via --mcp-config +
      # --strict-mcp-config (both arms strict: arm B runs with NO servers,
      # so nothing user-scoped can leak into either arm).
      def write_mcp_config(host)
        host.join(".mcp.json").write(JSON.pretty_generate(
                                       "mcpServers" => {
                                         "poetry" => {
                                           "command" => "bundle",
                                           "args" => ["exec", "poetry-agent", @ui_root.to_s],
                                           "env" => { "BUNDLE_GEMFILE" => agent_gemfile.to_s,
                                                      "BUNDLE_LOCKFILE" => "#{agent_gemfile}.lock" }
                                         }
                                       }
                                     ))
      end

      # ------------------------------------------------------------- CLI calls

      # A fresh copy of the arm's template host for one unit: no sibling
      # views to crib from, no scratch leakage between units, safe under
      # concurrency. Path shape hosts_root/units/<task>/<a|b> keeps the
      # raw twin's path free of the house name.
      def unit_host(task, arm)
        template = host_root(arm)
        host = @hosts_root.join("units", task, ARM_HOSTS.fetch(arm))
        FileUtils.rm_rf(host)
        FileUtils.mkdir_p(host.dirname)
        FileUtils.cp_r(template, host)
        host
      end

      def harvest(view, task, arm)
        target = generated_root.join(task, "#{arm}.html.erb")
        FileUtils.mkdir_p(target.dirname)
        if view.exist? && view.size.positive?
          FileUtils.cp(view, target)
        else
          target.write("<%# generation produced no artifact %>\n")
        end
      end

      # One generation agent through the claude CLI. Usage is receipted the
      # moment an envelope parses (cost is spent even when the envelope
      # reports an error); MAX_GENERATION_ATTEMPTS retries, then the caller
      # records the unit as an error entry - never a run killer.
      def claude_generate(prompt, host:, toolbelt:, attempt: 1)
        # --strict-mcp-config for BOTH arms: only the host's own .mcp.json
        # (host A) or no servers at all (host B) - user-scoped MCP servers
        # must never leak into either arm.
        mcp_args = ["--strict-mcp-config"]
        mcp_args.push("--mcp-config", ".mcp.json") if host.join(".mcp.json").exist?
        # stream-json (needs --verbose) so the tool-call TRACE is captured,
        # not just the final envelope: the graded question is whether
        # build_page was USED and moved composition, so per-unit adoption
        # must be auditable (the eval/guided.md linkable-traces upgrade). The
        # final {"type":"result"} object carries the same usage fields the
        # json format returned.
        # Outside the harness's bundle: the agent, its MCP server, its hook
        # and bin/check each find their own Gemfile and lockfile. Inherited,
        # this process's BUNDLE_GEMFILE and BUNDLE_LOCKFILE would follow them.
        out, err, status = Bundler.with_unbundled_env do
          Open3.capture3(
            "claude", "-p", prompt, "--output-format", "stream-json", "--verbose",
            "--model", @model, "--max-turns", @max_turns.to_s,
            "--allowedTools", toolbelt, *mcp_args,
            # Skills resolve from the unit host only: without this,
            # the operator's user-scoped skills leak into both arms (proven
            # in the 2026-07-09 smoke test).
            "--setting-sources", "project",
            chdir: host.to_s
          )
        end
        # Parse the NDJSON stream: collect tool_use names from assistant
        # messages, and keep the final result object as the envelope. A
        # failed run still emits a result object (exit 1, is_error, subtype),
        # so its spend receipts and its reason stays legible.
        envelope, tools = self.class.parse_generation_stream(out)
        record_usage(envelope) if envelope
        # The whole transcript stays beside the unit's host (never in the
        # results): what a trace line leaves out can still be looked up.
        host.join("transcript.ndjson").write(out) if self.class.shell?
        if envelope&.fetch("subtype", nil) == "error_max_turns"
          raise MaxTurnsError, "max turns (#{@max_turns}) exhausted, " \
                               "$#{envelope["total_cost_usd"].to_f.round(2)} spent"
        end
        unless status.success?
          detail = if envelope
                     envelope.slice("subtype",
                                    "result").compact.to_json
                   else
                     "#{err.to_s[0, 200]} #{out.to_s[0, 200]}"
                   end
          raise Error, "claude exited #{status.exitstatus}: #{detail[0, 300]}".strip
        end
        raise Error, "no envelope in claude output: #{out.to_s[0, 120]}" if envelope.nil?
        raise Error, "claude errored: #{envelope["result"].to_s[0, 200]}" if envelope["is_error"]

        envelope.merge("poetry_bench_attempts" => attempt, "poetry_bench_tools" => tools,
                       "poetry_bench_trace" => self.class.generation_trace(out, host: host),
                       "poetry_bench_reading" => self.class.generation_reading(out))
      rescue MaxTurnsError
        raise
      rescue Error, JSON::ParserError => e
        raise Error, "generation failed after #{attempt} attempts: #{e.message}" if attempt >= MAX_GENERATION_ATTEMPTS

        claude_generate(prompt, host: host, toolbelt: toolbelt, attempt: attempt + 1)
      end

      def record_usage(envelope)
        @usage_mutex.synchronize do
          @calls += 1
          @receipted_cost_usd += envelope["total_cost_usd"].to_f
        end
      end
    end
  end
end
