# frozen_string_literal: true

require "rails/generators"
require "yaml"
require "date"
require_relative "../agents_section"
require_relative "../launcher"
require_relative "../skills_section"
require_relative "../editor_choice"

module Poetry
  # `rails g poetry:install` - wires poetry into a host app:
  #
  #   app/assets/tailwind/poetry/tokens.css   the design tokens (:root + .dark),
  #                                           imported into layer(theme)
  #   app/assets/tailwind/poetry/theme.css    the Tailwind v4 @theme mapping
  #   app/assets/tailwind/poetry/animate.css  the vendored animation
  #                                           utility layer (Rails hosts
  #                                           have no npm)
  #   app/assets/tailwind/poetry/safelist.txt every dictionary + template class
  #                                           (so the host build never purges
  #                                           classes resolved in Ruby)
  #   config/initializers/poetry.rb           commented configuration
  #   config/poetry_components.yml            the copy-in manifest (empty)
  #
  # plus idempotent @import/@source injection into the host's Tailwind entry
  # (append-unless-present - re-running install is always safe; a line an
  # earlier version wrote in a superseded form is rewritten in place).
  #
  # Poetry's token names are the widely-distributed v4 names, and a host may
  # already own some of them. The install never takes a name over: the
  # tokens import into a cascade layer and the theme mapping is `@theme
  # default`, so a host declaration wins from either side of the import,
  # inside poetry's components too. The first step reports every such
  # name, so the share is a visible decision, not a surprise.
  #
  # `--charts` additionally wires poetry-charts (the gem must already be in
  # the bundle - its engine merges the @poetry/charts importmap pins and the
  # safelist pass picks the chart dictionaries up on its own; what a host
  # still needs by hand is the motion stylesheet in the Tailwind entry and
  # the Stimulus registration, and that is exactly what the flag does).
  # `--motion` does the same for poetry-motion: its tokens stylesheet and
  # the controller registration, which installs the motion policy.
  #
  # @example
  #   bin/rails g poetry:install --theme vega
  class InstallGenerator < Rails::Generators::Base
    include Generators::AgentsSection
    include Generators::Launcher
    include Generators::SkillsSection
    include Generators::EditorChoice

    # The host's Tailwind entry stylesheet (import/@source injection).
    TAILWIND_ENTRY = "app/assets/tailwind/application.css"
    # poetry-agent's stylesheet, vendored when the gem is bundled.
    AGENT_LINE = %(@import "./poetry/agent.css" layer(base);)
    # The reset floor, vendored only for hosts that opted out of preflight.
    RESET_FILE = "app/assets/tailwind/poetry/reset.css"
    # The entry line that imports the floor, beside the theme in layer(base).
    RESET_LINE = %(@import "./poetry/reset.css" layer(base);)
    # The theme slot: --theme swaps its CONTENT, the filename stays put.
    STYLE_SLOT = "app/assets/tailwind/poetry/style-default.css"
    # Every shipped fragment opens with `/* poetry <name> theme` - the sniff
    # reads the slot's first line back so a plain re-run keeps the theme.
    THEME_HEADER = %r{\A/\* poetry ([a-z0-9-]+) theme\b}

    class_option :charts, type: :boolean, default: false,
                          desc: %(Also wire poetry-charts (requires gem "poetry-charts" in the bundle))
    class_option :motion, type: :boolean, default: false,
                          desc: %(Also wire poetry-motion (requires gem "poetry-motion" in the bundle))
    # --skip-ci: leave the app's tests and its CI as they are. Without it
    # the install writes one test that holds the suite to `poetry:check`
    # and, where the app has config/ci.rb, one step that runs it. Said
    # once and remembered (`ci:` in the manifest), like the theme.
    class_option :skip_ci, type: :boolean, default: nil,
                           desc: "Skip the test that holds the suite to poetry:check, and its config/ci.rb step"
    # --editor: the editors to wire the MCP server and the check-on-edit
    # hook into. Never assumed: see Generators::EditorChoice.
    class_option :agents_skills, type: :boolean, default: false,
                                 desc: "Also write the skills to .agents/skills/, where agents other than Claude " \
                                       "Code read them (done on every run once the app has an .agents folder)"
    class_option :editor, type: :array, default: nil,
                          desc: "Editors to wire (claude, cursor, vscode, codex, gemini, opencode, all, none). " \
                                "Without it: " \
                                "the ones wired before, else the ones found, else none"
    class_option :skip_bundle, type: :boolean, default: false,
                               desc: "Skip `bundle install` after adding the herb gem (poetry:check's parser)"
    # --no-preflight: the host imports Tailwind without preflight (its own
    # reset). Poetry's components lean on a handful of preflight's
    # normalizations, so the install vendors the reset floor - preflight at
    # zero specificity (lib/poetry/ui/reset_floor.rb) - and imports it
    # into layer(base) ahead of the theme; on a fresh entry it writes the
    # split no-preflight import. Remembered like the theme: a re-run keeps
    # vendoring the floor while reset.css is present.
    class_option :preflight, type: :boolean, default: true,
                             desc: "Pass --no-preflight when your Tailwind entry omits preflight: vendors poetry's " \
                                   "reset floor (poetry/reset.css) so the components keep their normalizations"

    # The step config/ci.rb gains.
    CI_STEP = %(step "Poetry: check", "bin/rails poetry:check")
    # The test a Minitest app gains. It skips, and says why, in an app
    # whose test group has no herb (an install from before this test).
    CHECK_TEST = <<~RUBY
      require "test_helper"

      # Written by poetry:install - this file is yours. It holds the suite to
      # `bin/rails poetry:check`: a component call that cannot render (an
      # unknown option, a missing slot, an icon the set does not have) fails
      # here, whoever or whatever made the change. Delete it to opt out.
      class PoetryCheckTest < ActiveSupport::TestCase
        test "the app's templates pass poetry check" do
          skip "add herb to the Gemfile's test group to check templates here" unless Poetry::Core::CSS::TemplateClasses.available?

          errors = Poetry::Ui::CheckCatalog.errors(root: Rails.root)

          assert_empty errors.map(&:to_s), "bin/rails poetry:check lists these with their fixes"
        end
      end
    RUBY
    # The same test for an RSpec app.
    CHECK_SPEC = <<~RUBY
      require "rails_helper"

      # Written by poetry:install - this file is yours. It holds the suite to
      # `bin/rails poetry:check`: a component call that cannot render fails
      # here, whoever or whatever made the change. Delete it to opt out.
      RSpec.describe "poetry check" do
        it "passes for the app's templates" do
          skip "add herb to the Gemfile's test group to check templates here" unless Poetry::Core::CSS::TemplateClasses.available?

          errors = Poetry::Ui::CheckCatalog.errors(root: Rails.root)

          expect(errors.map(&:to_s)).to be_empty, "bin/rails poetry:check lists these with their fixes"
        end
      end
    RUBY
    # A Gemfile line declaring herb, in any quoting, at any indentation
    # (a `group :development do` block included).
    HERB_GEM_LINE = /^\s*gem\s+["']herb["']/

    # Install-time theme selection. Every themes/<name>.css fragment is
    # a complete visual theme; the chosen one fills the style-default.css
    # slot (the SLOT filename never changes - that keeps ENTRY_LINES
    # idempotent and makes switching themes a re-run with a different
    # --theme, overwriting in place). One theme per build; the multi-theme
    # .style-<name> wrapper arrives with the docs switcher, not here.
    #
    # The upgrade-path contract: the default is nil, not "default" -
    # a plain re-run sniffs the theme already in the slot and keeps it, so
    # upgrading (bundle update + re-run) never swaps an app's design. An
    # explicit --theme always wins; only a first install falls to "default".
    class_option :theme, type: :string, default: nil,
                         desc: "Visual theme fragment to install (a themes/<name>.css shipped by poetry-ui); " \
                               "defaults to the theme already installed, or \"default\" on a first install"

    # Injected line by line (not as one block) so a re-run after an upgrade
    # appends any line a previous poetry version didn't know about.
    ENTRY_LINES = [
      # layer(theme): any unlayered token the host declares beats poetry's,
      # whatever the order in the entry (the appended import used to land
      # after the host's own :root and take its brand colors over).
      %(@import "./poetry/tokens.css" layer(theme);),
      %(@import "./poetry/theme.css";),
      %(@import "./poetry/animate.css";),
      %(@import "./poetry/utilities.css";),
      %(@import "./poetry/aliases.css";),
      %(@import "./poetry/style-default.css" layer(base);),
      %(@import "./poetry/base.css";),
      %(@import "./poetry/typeset.css";),
      %(@source "./poetry/safelist.txt";)
    ].freeze

    # Entry lines earlier versions wrote, keyed to their current form: a
    # re-run rewrites them in place instead of appending a second import
    # (two tokens imports would let the old unlayered one win again).
    SUPERSEDED_ENTRY_LINES = {
      %(@import "./poetry/tokens.css";) => %(@import "./poetry/tokens.css" layer(theme);)
    }.freeze

    # The line that serves the app's islands directory as islands/*, with
    # poetry-island bundled. Not preloaded: a page fetches an island's
    # module when an island on it connects, never on every page.
    ISLANDS_PIN = %(pin_all_from "app/javascript/islands", under: "islands", preload: false)

    # Importmap lines 0.2.0 wrote with importmap's default preload, which
    # put every island module, and every module poetry:add copied under
    # app/javascript/community, in every page's preloads. A re-run rewrites
    # the exact line in place; a line the app changed is the app's.
    SUPERSEDED_IMPORTMAP_LINES = {
      %(pin_all_from "app/javascript/islands", under: "islands") => ISLANDS_PIN,
      %(pin_all_from "app/javascript/community", under: "community") =>
        %(pin_all_from "app/javascript/community", under: "community", preload: false)
    }.freeze

    # The base layer (upstream's init writes the same defaults into the
    # host stylesheet):
    # without it body/border/outline don't ride the tokens and dark mode
    # only flips the components. Seeded once,
    # user-owned - re-install never overwrites.
    BASE_CSS = <<~CSS
      /* poetry base layer (source-parity defaults) - yours to edit. */
      @layer base {
        * {
          border-color: var(--border);
          outline-color: color-mix(in oklab, var(--ring) 50%, transparent);
        }
        body {
          background-color: var(--background);
          color: var(--foreground);
        }
      }
    CSS

    desc "Install poetry: tokens, Tailwind theme, safelist, initializer, and the component manifest"

    # Step: reports every poetry token name and theme key the host's own
    # stylesheets already declare. Never blocks - precedence (layer(theme)
    # + @theme default) makes the install safe - but the host reads, at
    # the moment the share is created, which of its values now reach
    # poetry's components and what those roles paint. Runs first, on the
    # host's files only (poetry's vendored directory is excluded), so a
    # re-run reports the same set. `bin/rails poetry:check` repeats it.
    # @api private
    def report_token_collisions
      scan = Poetry::Core::CSS::TokenCollisions.scan(root: destination_root)
      return if scan.ok?

      scan.collisions.each { |collision| say_status :token, collision.to_s, :yellow }
      say_status :note, scan.to_text.lines.last.strip, :yellow
    end

    # Step: a Tailwind entry that imports neither preflight nor the reset
    # floor is a host that removed preflight after installing, or before
    # installing without saying so - the components lose the
    # normalizations they lean on. Says so; never blocks (poetry:check
    # repeats it).
    # @api private
    def report_preflight
      return if floor?

      path = File.join(destination_root, TAILWIND_ENTRY)
      return unless File.exist?(path) && Poetry::Ui::ResetFloor.entry_state(File.read(path)) == :none

      say_status :preflight, "#{TAILWIND_ENTRY} imports Tailwind without preflight and without poetry's reset " \
                             "floor - re-run with --no-preflight to vendor the floor (the components lean on " \
                             "preflight's normalizations)", :yellow
    end

    # Fails fast BEFORE any file lands: --charts against a bundle without
    # the gem would otherwise half-install (css copied, dead registration).
    # @api private
    def verify_charts_gem
      return if !options[:charts] || charts_available?

      raise Thor::Error, "--charts needs poetry-charts in the bundle - add " \
                         '`gem "poetry-charts"` to the Gemfile, bundle, and re-run'
    end

    # The same fail-fast for --motion.
    # @api private
    def verify_motion_gem
      return if !options[:motion] || motion_available?

      raise Thor::Error, "--motion needs poetry-motion in the bundle - add " \
                         '`gem "poetry-motion"` to the Gemfile, bundle, and re-run'
    end

    # Same fail-fast for --theme: an unknown name (or one poetry-charts
    # doesn't ship when --charts is on) must not half-install.
    # @api private
    def verify_theme_choice
      unless ui_theme_path.exist?
        available = Dir[Poetry::Ui.root.join("themes/*.css").to_s].map { |f| File.basename(f, ".css") }.sort
        raise Thor::Error, "unknown poetry theme #{resolved_theme.inspect} - poetry-ui ships: #{available.join(", ")}"
      end

      return if !options[:charts] || !charts_available? || charts_theme_path.exist?

      raise Thor::Error, "poetry-charts does not ship theme #{resolved_theme.inspect} - " \
                         "every installed poetry gem must provide themes/#{resolved_theme}.css"
    end

    # Step: copies tokens, the Tailwind theme mapping, the vendored css,
    # and the theme slot.
    # @api private
    def copy_tokens_and_theme
      create_file "app/assets/tailwind/poetry/tokens.css",
                  Poetry::Core.root.join("tokens/tokens.css").read, force: true
      create_file "app/assets/tailwind/poetry/theme.css",
                  Poetry::Core.root.join("tokens/tailwind-theme.css").read, force: true
      create_file "app/assets/tailwind/poetry/animate.css",
                  Poetry::Core.root.join("vendor/tw-animate-css/tw-animate.css").read, force: true
      # The upstream first-party utility layer (shimmer / scroll-fade
      # families + the chat-set keyframes), vendored verbatim at a pinned
      # SHA - provenance in THIRD_PARTY_NOTICES.md (host filename stays
      # utilities.css).
      create_file "app/assets/tailwind/poetry/utilities.css",
                  Poetry::Core.root.join("vendor/shadcn-tailwind/tailwind.css").read, force: true
      create_file "app/assets/tailwind/poetry/aliases.css",
                  Poetry::Core.root.join("tokens/aliases.css").read, force: true
      # The cn-* theme layer: the named-class design source, imported
      # layer(base) so host utilities always win. Vendored like tokens
      # (force) - a host restyles by overriding .cn-* rules in its OWN css
      # (any utilities-layer or unlayered rule beats layer(base)), never by
      # editing this file, so theme updates keep flowing on re-install.
      # --theme swaps the CONTENT; the slot filename stays put - and since
      # the name never says which theme fills it, the install does, on a
      # first install or an explicit --theme (a plain re-run already
      # reports the theme it keeps).
      announce_slot = options[:theme] || !File.exist?(File.join(destination_root, STYLE_SLOT))
      create_file STYLE_SLOT, ui_theme_path.read, force: true
      if announce_slot
        say_status :theme, "#{resolved_theme.inspect} fills #{STYLE_SLOT} - the slot name never changes, " \
                           "the file's first line names the theme (--theme <name> switches)", :cyan
      end
      # The reset floor: preflight at zero specificity, for hosts without
      # preflight (--no-preflight, remembered while the file is present).
      create_file RESET_FILE, Poetry::Ui.root.join(Poetry::Ui::ResetFloor::RELATIVE_PATH).read, force: true if floor?
      seed_file "app/assets/tailwind/poetry/base.css", BASE_CSS
      # poetry/typeset (the vendored prose-styling port - provenance in
      # THIRD_PARTY_NOTICES.md): prose styling for
      # rendered markdown. App-OWNED like base.css (seeded once, never
      # rewritten) - the whole point of the artifact is that the file is
      # yours to tune.
      seed_file "app/assets/tailwind/poetry/typeset.css",
                Poetry::Ui.root.join("typeset/typeset.css").read
    end

    # Step: writes the dictionary + template-class safelist.
    # @api private
    def generate_safelist
      # Style.descendants is empty until the component classes load - under
      # `rails g` nothing has autoloaded them (the fresh-app proof caught
      # this; the dummy suite masked it by eager-loading first).
      Rails.application.eager_load!
      styles = Poetry::Core::Style.descendants.select(&:name)
      # Template-static classes (sr-only, animate-spin) come from the
      # COMMITTED list - herb-extracted and drift-gated in poetry's CI,
      # never required in a host (the browser pass caught the live-scan
      # skip purging them).
      # poetry-agent's A2UI catalogs write their classes in Ruby.
      surfaces = agent_available? && defined?(Poetry::Agent::A2UI) ? Poetry::Agent::A2UI.class_candidates : []
      safelist = Poetry::Core::CSS::Safelist.new(style_classes: styles,
                                                 template_classes: Poetry::Ui.template_classes | surfaces)
      create_file "app/assets/tailwind/poetry/safelist.txt", safelist.text, force: true
    end

    # Step: injects the poetry @import/@source lines into the host's
    # Tailwind entry.
    # @api private
    def wire_tailwind_entry
      unless File.exist?(File.join(destination_root, TAILWIND_ENTRY))
        create_file TAILWIND_ENTRY, floor? ? Poetry::Ui::ResetFloor::NO_PREFLIGHT_ENTRY : %(@import "tailwindcss";\n)
      end
      SUPERSEDED_ENTRY_LINES.each { |old, current| replace_line(TAILWIND_ENTRY, old, current) }
      ENTRY_LINES.each { |line| inject_unless_present(TAILWIND_ENTRY, line) }
      # The floor imports into layer(base) AHEAD of the theme: its few
      # pseudo-element rules cannot be :where()-wrapped, and earlier in the
      # same layer loses a tie to the theme, as preflight would.
      inject_line_before(TAILWIND_ENTRY, RESET_LINE, %(@import "./poetry/style-default.css" layer(base);)) if floor?
    end

    # Step: writes the commented configuration initializer.
    # @api private
    def create_initializer
      seed_file "config/initializers/poetry.rb", <<~RUBY
        # frozen_string_literal: true

        # poetry configuration. Defaults shown commented.
        #
        # Poetry::Core::Config.current.css_mode = :tailwind   # the default for component kits YOU write on the
        #                                                      # DSL (:bem = bring your own CSS); poetry-ui is
        #                                                      # Tailwind-native and pins its own, so this never
        #                                                      # reaches it
        # Poetry::Core::Config.current.icon_library = :lucide
      RUBY
    end

    # Step: writes the empty copy-in manifest.
    # @api private
    def create_manifest
      seed_file "config/poetry_components.yml", "components: {}\n"
    end

    # Pins alone don't register controllers: without this call every poetry
    # controller is dead JS (the browser pass caught the dialog trigger
    # doing nothing in a fresh host).
    # @api private
    def register_controllers
      index = "app/javascript/controllers/index.js"
      unless File.exist?(File.join(destination_root, index))
        say_status :note, "no #{index} - register poetry's controllers yourself: " \
                          "registerPoetryControllers(application) from \"@poetry/controllers\" " \
                          "(and registerPoetryAgent(application) from \"@poetry/agent\" " \
                          "when poetry-agent is bundled)", :yellow
        return
      end

      inject_unless_present(index, <<~JS.strip)
        import { registerPoetryControllers } from "@poetry/controllers"
        registerPoetryControllers(application)
      JS
      register_agent_runtime(index)
    end

    # Direct uploads: FileInput's upload modes load @rails/activestorage
    # through the importmap, and Rails' own submit-time flow needs
    # ActiveStorage.start() - the two lines Active Storage's install leaves
    # to the app. Only when Active Storage is in the app; idempotent.
    # @api private
    def wire_active_storage
      return unless active_storage_available?

      importmap = "config/importmap.rb"
      if File.exist?(File.join(destination_root, importmap))
        pinned = File.read(File.join(destination_root, importmap)).match?(%r{pin\s+["']@rails/activestorage["']})
        append_to_file importmap, %(pin "@rails/activestorage", to: "activestorage.esm.js"\n) unless pinned
      else
        say_status :note, "no #{importmap} - serve @rails/activestorage from your bundler for FileInput's " \
                          "direct uploads", :yellow
      end
      entry = "app/javascript/application.js"
      return unless File.exist?(File.join(destination_root, entry))
      return if File.read(File.join(destination_root, entry)).include?("@rails/activestorage")

      append_to_file entry, %(import * as ActiveStorage from "@rails/activestorage"\nActiveStorage.start()\n)
    end

    # --charts: the two host-side wires the charts engine cannot do itself.
    # The motion stylesheet is COPIED (tailwindcss-rails compiles standalone;
    # a gem-path @import would not resolve) - vendored artifact, force like
    # tokens; the entry @import and the Stimulus registration ride the same
    # idempotent primitives as the core wiring.
    # @api private
    def wire_charts
      return unless charts?

      unless defined?(Poetry::Charts) && Poetry::Charts.respond_to?(:root)
        say_status :note, "poetry/charts.css is installed but poetry-charts is not in the bundle - " \
                          "the chart files were not refreshed (add the gem, or delete the file)", :yellow
        return
      end

      create_file "app/assets/tailwind/poetry/charts.css",
                  Poetry::Charts.root.join("app/assets/stylesheets/poetry-charts.css").read,
                  force: true
      inject_unless_present(TAILWIND_ENTRY, %(@import "./poetry/charts.css";))
      # The charts cn-* theme fragment - vendored like style-default,
      # same --theme selection.
      create_file "app/assets/tailwind/poetry/style-charts.css",
                  charts_theme_path.read, force: true
      inject_unless_present(TAILWIND_ENTRY, %(@import "./poetry/style-charts.css" layer(base);))

      index = "app/javascript/controllers/index.js"
      unless File.exist?(File.join(destination_root, index))
        say_status :note, "no #{index} - register the chart controllers yourself: " \
                          "registerPoetryChartsControllers(application) from \"@poetry/charts\"", :yellow
        return
      end

      inject_unless_present(index, <<~JS.strip)
        import { registerPoetryChartsControllers } from "@poetry/charts"
        registerPoetryChartsControllers(application)
      JS
    end

    # --motion: the tokens stylesheet, copied and imported like charts.css,
    # and the controller registration, which installs the motion policy. The
    # engine's pins (the animation engine without preload) come from the gem.
    # @api private
    def wire_motion
      return unless motion?

      unless motion_available? && Poetry::Motion.respond_to?(:root)
        say_status :note, "poetry/motion.css is installed but poetry-motion is not in the bundle - " \
                          "the motion files were not refreshed (add the gem, or delete the file)", :yellow
        return
      end

      create_file "app/assets/tailwind/poetry/motion.css",
                  Poetry::Motion.root.join("app/assets/stylesheets/poetry-motion.css").read, force: true
      inject_unless_present(TAILWIND_ENTRY, %(@import "./poetry/motion.css";))

      index = "app/javascript/controllers/index.js"
      unless File.exist?(File.join(destination_root, index))
        say_status :note, "no #{index} - register the motion controllers yourself: " \
                          "registerPoetryMotionControllers(application) from \"@poetry/motion\"", :yellow
        return
      end

      inject_unless_present(index, <<~JS.strip)
        import { registerPoetryMotionControllers } from "@poetry/motion"
        registerPoetryMotionControllers(application)
      JS
    end

    # Step: rewrites the importmap lines an earlier version wrote in a
    # superseded form (SUPERSEDED_IMPORTMAP_LINES). Idempotent.
    # @api private
    def refresh_importmap_pins
      SUPERSEDED_IMPORTMAP_LINES.each { |old, current| replace_line("config/importmap.rb", old, current) }
    end

    # poetry-island, when bundled: the island controller registered beside
    # core's, and the app's own islands directory pinned as islands/*, so
    # app/javascript/islands/map.js is `import: "islands/map"`. Idempotent.
    # @api private
    def wire_island
      return unless island_available?

      index = "app/javascript/controllers/index.js"
      if File.exist?(File.join(destination_root, index))
        inject_unless_present(index, <<~JS.strip)
          import { registerPoetryIslandControllers } from "@poetry/island"
          registerPoetryIslandControllers(application)
        JS
      else
        say_status :note, "no #{index} - register the island controller yourself: " \
                          "registerPoetryIslandControllers(application) from \"@poetry/island\"", :yellow
      end
      importmap = "config/importmap.rb"
      if File.exist?(File.join(destination_root, importmap))
        source = File.read(File.join(destination_root, importmap))
        pinned = source.match?(%r{pin_all_from\s+["']app/javascript/islands["']})
        append_to_file importmap, "#{ISLANDS_PIN}\n" unless pinned
      else
        say_status :note, "no #{importmap} - serve your islands from your bundler and name them with import:", :yellow
      end
      create_file "app/javascript/islands/.keep", "", skip: true
    end

    # poetry-agent's stylesheet (the WebMCP agent-focus states) rides along
    # when the gem is bundled: vendored like charts.css, imported into
    # layer(base) beside the theme. Hosts without the gem carry neither the
    # rules nor the two warnings the CSS optimizer prints for the origin-trial
    # pseudo-classes on every minified build.
    # @api private
    def wire_agent_stylesheet
      return unless agent_available? && Poetry::Agent.respond_to?(:root)

      create_file "app/assets/tailwind/poetry/agent.css",
                  Poetry::Agent.root.join("app/assets/stylesheets/poetry-agent.css").read, force: true
      inject_line_before(TAILWIND_ENTRY, AGENT_LINE, %(@import "./poetry/base.css";))
    end

    # poetry:check parses ERB with herb, which stays out of poetry's runtime
    # dependencies on purpose (hosts never need it to render), so the
    # install adds it to the development group - once, never when the
    # Gemfile already declares it anywhere, and never when Action View
    # depends on it (Rails 8.2 on: the bundle resolves it already). Then
    # `bundle install`, unless --skip-bundle (the note says what is left
    # to do).
    # @api private
    def add_herb_gem
      gemfile = File.join(destination_root, "Gemfile")
      return unless File.exist?(gemfile)

      if gemfile_sources(gemfile).any? { |source| source.match?(HERB_GEM_LINE) }
        say_status :skip, "herb is already in the Gemfile (poetry:check's parser)", :cyan
        return
      end
      if action_view_ships_herb?
        say_status :skip, "herb comes with Action View (poetry:check's parser)", :cyan
        return
      end

      if check_in_ci?
        gem "herb", group: %i[development test],
                    comment: "poetry:check parses ERB with herb; the test group holds the suite to it"
      else
        gem "herb", group: :development, comment: "poetry:check parses ERB with herb (development only)"
      end
      if options[:skip_bundle]
        say_status :note, "run `bundle install` to fetch herb before `bin/rails poetry:check`", :cyan
      else
        bundle_install
      end
    end

    # Runs `bundle install` in the environment the person's shell had before
    # this process loaded Bundler. What they set for Bundler by variable
    # stays (BUNDLE_PATH, as a dev container or a CI job sets it), so herb
    # lands where the rest of the app's gems are; only what this process's
    # Bundler added is taken back out.
    # @api private
    def bundle_install
      in_root { Bundler.with_original_env { run "bundle install" } }
    end

    # The llms.txt / llms-full.txt agent docs are engine routes - without
    # the mount they are unreachable (the fresh-app proof caught this).
    # @api private
    def mount_engine
      routes = File.join(destination_root, "config/routes.rb")
      return unless File.exist?(routes)
      return if File.read(routes).include?("Poetry::Ui::Engine")

      route %(mount Poetry::Ui::Engine => "/poetry" # llms.txt + llms-full.txt (agent-facing docs))
    end

    # The AGENTS.md pointer section - marker-bounded so a re-run
    # refreshes it in place. Standalone refresh: `rails g poetry:agents`.
    # @api private
    def write_agents_md
      apply_agents_section
    end

    # The Claude Code skills - part of the standard
    # install surface, like AGENTS.md. Standalone refresh:
    # `rails g poetry:skill` (re-run after updating poetry gems).
    # @api private
    def write_skills
      apply_poetry_skills
    end

    # The editors in use get the MCP server and the hook that runs check
    # on every template an agent edits. Which editors is never assumed
    # (Generators::EditorChoice): with none named, remembered or found,
    # nothing is written and one line says how.
    # @api private
    def wire_editors
      chosen = editor_choice(otherwise: [])
      if chosen.empty?
        say_status :note, "no editor wired - `bin/rails g poetry:editor --editor claude` (or cursor, vscode) adds " \
                          "the MCP server and the check-on-edit hook", :cyan
      else
        # The editor generator is a run of its own, and has to be told
        # what this one was: a pretend install would write its files for
        # real, a forced one would still ask about a file the app changed,
        # and one told to skip would ask where it was told not to.
        told = %i[pretend force skip].filter_map { |name| "--#{name}" if options[name] }
        Rails::Generators.invoke("poetry:editor", ["--editor", *chosen, *told], behavior: behavior,
                                                                                destination_root: destination_root)
      end
    end

    # Step: writes the app's launcher for the command line, `bin/poetry`
    # (Generators::Launcher). The file is the app's once written.
    # @api private
    def write_launcher
      seed_launcher
    end

    # One test that holds the app's suite to `poetry:check`: whoever, or
    # whatever, runs the tests is told about a template that cannot
    # render, in any editor and in CI. The file is the app's from then on
    # (never rewritten; delete it and pass --skip-ci to keep it gone).
    # @api private
    def write_check_test
      return unless check_in_ci?

      if File.directory?(File.join(destination_root, "spec")) && !File.directory?(File.join(destination_root, "test"))
        seed_file "spec/poetry_check_spec.rb", CHECK_SPEC
      else
        seed_file "test/poetry_check_test.rb", CHECK_TEST
      end
    end

    # Rails 8.1's config/ci.rb gets the check as a step of its own, ahead
    # of the tests, when the app has the file and the step is not there.
    # @api private
    def add_ci_step
      path = File.join(destination_root, "config/ci.rb")
      return unless check_in_ci? && File.exist?(path)
      if File.read(path).include?("poetry:check")
        return say_status(:skip, "config/ci.rb already runs poetry:check",
                          :cyan)
      end

      anchor = File.read(path)[/^[ \t]*step "Tests: Rails".*\n/]
      if anchor
        inject_into_file "config/ci.rb", "#{anchor[/\A[ \t]*/]}#{CI_STEP}\n", before: anchor
      else
        say_status :note, %(add `#{CI_STEP}` to config/ci.rb (no "Tests: Rails" step to place it by)), :cyan
      end
    end

    # `poetry:audit` writes its files under .poetry/audit/, regenerated on
    # every run and disposable - ignored once, like any built artifact.
    # @api private
    def ignore_audit_folder
      line = "#{Poetry::Ui::Audit::OUTPUT}/"
      gitignore = File.join(destination_root, ".gitignore")
      if File.exist?(gitignore)
        append_to_file ".gitignore", "#{line}\n" unless File.read(gitignore).lines.map(&:strip).include?(line)
      else
        create_file ".gitignore", "#{line}\n"
      end
    end

    # Dark mode is one layout line, but nothing else in the install touches
    # the layout - without the pointer the theme never applies before first
    # paint and hosts rediscover the flash-of-light-mode pothole.
    # @api private
    def announce_color_scheme
      say_status :note, "dark mode: render <%= poetry_color_scheme_script %> in your layout <head> " \
                        "(the Theming guide, \"Color scheme\")", :cyan
    end

    # poetry_optimistic_form reconciles failures via a Turbo refresh, which
    # must MORPH to be seamless - a setting of the layout's that the install
    # cannot make for the host (the redirect trap and server contract live
    # in the doc). The note names Rails' helper, which renders the two
    # metas through yield :head; the guide shows the metas themselves for
    # an app without turbo-rails.
    # @api private
    def announce_optimistic_form
      say_status :note, "optimistic forms: call <%= turbo_refreshes_with(method: :morph, scroll: :preserve) %> " \
                        "in your layout, above yield :head, before using poetry_optimistic_form " \
                        "(the Optimistic Forms guide has the two <meta> tags it renders)", :cyan
    end

    # The cold start for an assistant that has none of this in front of it
    # yet (a hosted agent, a teammate's editor before the skills landed):
    # the prompt names the surfaces the install just wrote and ends on
    # check, and the clipboard is one pipe away.
    # @api private
    def announce_prompt
      say_status :note, "cold start: `bin/rails poetry:prompt | pbcopy` copies the prompt that points an " \
                        "assistant without the skills or MCP server at poetry's workflow " \
                        "(verify, catalog, usage rules, check last)", :cyan
    end

    private

    # Whether this install vendors the reset floor: asked for now, or
    # installed by an earlier run (the file is present).
    # --charts, or a charts stylesheet already vendored: a plain re-run
    # (the upgrade path) refreshes the chart files like every other
    # vendored artifact, and a theme switch swaps the chart fragment too.
    def charts?
      options[:charts] || File.exist?(File.join(destination_root, "app/assets/tailwind/poetry/charts.css"))
    end

    # --motion, or a motion stylesheet already vendored (the upgrade path).
    def motion?
      options[:motion] || File.exist?(File.join(destination_root, "app/assets/tailwind/poetry/motion.css"))
    end

    # Whether preflight is skipped: by option, or a reset file is present.
    def floor?
      options[:preflight] == false || File.exist?(File.join(destination_root, RESET_FILE))
    end

    # The theme to install: the option, the installed one, or default.
    def resolved_theme
      @resolved_theme ||= options[:theme] || installed_theme || "default"
    end

    # Which theme fills the slot right now. Unreadable header (a
    # hand-edited file, or an install predating theme selection) falls back
    # to "default" WITH a warning - never silently.
    def installed_theme
      path = File.join(destination_root, STYLE_SLOT)
      return nil unless File.exist?(path)

      name = File.foreach(path).first.to_s[THEME_HEADER, 1]
      if name.nil?
        say_status :theme, "could not identify the installed theme from #{STYLE_SLOT} - " \
                           "installing \"default\" (pass --theme <name> to keep yours)", :yellow
      elsif name != "default"
        say_status :theme, "keeping installed theme #{name.inspect} (pass --theme to switch)", :cyan
      end
      name
    end

    # Whether the Action View in the boot depends on herb, as it does from
    # Rails 8.2: the app's bundle then resolves the gem without a line of
    # its own.
    def action_view_ships_herb?
      spec = Gem.loaded_specs["actionview"]
      return false unless spec

      spec.runtime_dependencies.any? { |dependency| dependency.name == "herb" }
    end

    # Whether the charts gem is bundled.
    def charts_available?
      defined?(Poetry::Charts::Engine) ? true : false
    end

    # Whether the motion gem is bundled.
    def motion_available?
      defined?(Poetry::Motion::Engine) ? true : false
    end

    # Whether the island gem is bundled.
    def island_available?
      defined?(Poetry::Island::Engine) ? true : false
    end

    # Whether Active Storage is in the app (its engine loaded).
    def active_storage_available?
      defined?(::ActiveStorage::Engine) ? true : false
    end

    # Whether the agent gem is bundled.
    def agent_available?
      defined?(Poetry::Agent::Engine) ? true : false
    end

    # poetry-agent's WebMCP runtime registers beside the controllers when
    # the gem is bundled (the engine already pins @poetry/agent); without
    # it, `webmcp:` opt-ins have nothing to register with. Private: Thor
    # would otherwise expose an argument-taking method as a command.
    def register_agent_runtime(index)
      return unless agent_available?

      inject_unless_present(index, <<~JS.strip)
        import { registerPoetryAgent } from "@poetry/agent"
        registerPoetryAgent(application)
      JS
    end

    # The Gemfile's text plus every file it pulls in with eval_gemfile (a
    # shared Gemfile.shared, a family Gemfile) - a gem declared there is
    # declared, and the install must not add it a second time.
    def gemfile_sources(gemfile)
      text = File.read(gemfile)
      # Any spelling: `eval_gemfile "x"`, `eval_gemfile("x")`,
      # `File.expand_path("x", __dir__)`, `File.join(__dir__, "x")`,
      # `"#{__dir__}/x"` - the quoted path on the line, relative to the
      # Gemfile.
      evaluated = text.each_line.grep(/^\s*eval_gemfile\b/).filter_map do |line|
        quoted = line.scan(/["']([^"']+)["']/).flatten.reject { |piece| piece == "__dir__" }.last
        next unless quoted

        relative = quoted.delete_prefix("\#{__dir__}/")
        path = File.expand_path(relative, File.dirname(gemfile))
        File.read(path) if File.exist?(path)
      end
      [text] + evaluated
    end

    # The ui theme stylesheet for the resolved theme.
    def ui_theme_path
      Poetry::Ui.root.join("themes/#{resolved_theme}.css")
    end

    # The charts theme stylesheet for the resolved theme.
    def charts_theme_path
      Poetry::Charts.root.join("themes/#{resolved_theme}.css")
    end

    # The idempotency lives in the file-mutation primitive, not the
    # generator: appending is a no-op when
    # the line is already present.
    def inject_unless_present(relative, line)
      path = File.join(destination_root, relative)
      return if File.exist?(path) && File.read(path).include?(line)

      append_to_file relative, "#{line}\n"
    end

    # Whether the install writes the check's test and CI step: what
    # --skip-ci (or --no-skip-ci) says now, else what a run before it said,
    # else yes. What is said is written to the manifest, whose other lines
    # and comments are kept (Generators::ManifestText).
    def check_in_ci?
      return @check_in_ci unless @check_in_ci.nil?

      path = File.join(destination_root, Generators::EditorChoice::MANIFEST)
      data = File.exist?(path) ? YAML.safe_load_file(path, permitted_classes: [Date]) : nil
      data = {} unless data.is_a?(Hash)
      said = options[:skip_ci]
      if !said.nil? && data["ci"] != !said
        text = Generators::ManifestText.with(path, "ci", !said)
        create_file Generators::EditorChoice::MANIFEST, text, force: true, verbose: false
      end
      @check_in_ci = said.nil? ? data["ci"] != false : !said
    end

    # A host-owned file, seeded once: the file is the host's to edit from
    # the moment it exists, so a re-run never rewrites it - not under
    # --force either. (Thor's skip: yields to --force, which is right for a
    # template the flag is meant to refresh and wrong for a manifest of the
    # host's own declarations; the vendored artifacts are force: true on
    # every run, so the flag has nothing left to add here.)
    def seed_file(relative, content)
      if File.exist?(File.join(destination_root, relative))
        say_status :exists, relative, :blue
      else
        create_file relative, content
      end
    end

    # Injects a line before an anchor line (appends when the anchor is
    # absent); a no-op when the line is already present.
    def inject_line_before(relative, line, anchor)
      path = File.join(destination_root, relative)
      return if File.exist?(path) && File.read(path).include?(line)

      if File.exist?(path) && File.read(path).include?(anchor)
        inject_into_file relative, "#{line}\n", before: anchor
      else
        append_to_file relative, "#{line}\n"
      end
    end

    # Rewrites one superseded entry line in place (whole line, so the
    # current form - which contains the old one's prefix - is never touched).
    def replace_line(relative, old, current)
      path = File.join(destination_root, relative)
      return unless File.exist?(path)

      # Indented, annotated, or carriage-returned (a checkout through
      # autocrlf), the old line still converges; the line ending it had is
      # the one it keeps.
      pattern = %r{^[ \t]*#{Regexp.escape(old)}[ \t]*(?:/\*.*?\*/)?[ \t]*(\r?)$}
      return unless File.read(path).match?(pattern)

      gsub_file relative, pattern, "#{current}\\1"
    end
  end
end
