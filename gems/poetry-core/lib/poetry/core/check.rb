# frozen_string_literal: true

require "json"
require "active_support/notifications"

module Poetry
  module Core
    # poetry check: a static linter for consumer/agent-written ERB.
    # It herb-parses the template and validates every poetry surface against
    # the committed registry + controllers manifest WITHOUT rendering -
    # unknown components/options/variants (did-you-mean), and unknown
    # Stimulus controllers/actions/targets/values (the Ruby<->JS seam, now at
    # consumer-markup level - hand-written attributes and `data:` keywords
    # alike, values checked against their declared type), plus the style
    # exits that bypass the tokens - raw and arbitrary color classes,
    # inline style colors, and the important modifier - in class=""/style=""
    # attributes and class:/style: keywords alike, and the fake button (an
    # inert element wearing onclick or role=button). The mechanical gate an
    # agent self-corrects against before any deeper review runs.
    #
    # @example Lint one template string
    #   findings = Poetry::Core::Check.lint(erb_source, catalog: catalog)
    #   findings.reject { |finding| finding.severity == :warning }
    #
    # @api private
    module Check
      SEVERITIES = %i[error warning].freeze

      # One helper call the linter validated, as the audit reads it: the
      # helper, where it sits, its keyword literals (nil for a value passed
      # dynamically) and its first positional literal.
      #
      # @api private
      Call = Struct.new(:helper, :line, :file, :keywords, :positional, keyword_init: true)

      # A single lint result. file is attached by the Runner; line is
      # 1-based into that file. suggestion is a did-you-mean fix or nil.
      #
      # @api private
      # subject is the name the finding is about, where a rename can act on
      # it (the retired option, the renamed icon); it is not printed.
      # known is true for a warning the file already held at an earlier
      # revision (see Since); it is nil for every other finding.
      Finding = Struct.new(:rule, :severity, :message, :line, :suggestion, :file, :subject, :known,
                           keyword_init: true) do
        # The finding as a hash with its nil fields dropped.
        def to_h
          { rule: rule, severity: severity, message: message,
            line: line, suggestion: suggestion, file: file, known: known }.compact
        end

        # The finding as one line: location, severity, rule, message and the suggestion.
        def to_s
          location = [file, line].compact.join(":")
          hint = suggestion ? " (did you mean #{suggestion}?)" : ""
          "#{location}: [#{severity}] #{rule}: #{message}#{hint}"
        end
      end

      # Query wrapper over the committed registry hash + the controllers
      # manifest. Language-agnostic data in, poetry semantics out.
      #
      # @api private
      class Catalog
        PASSTHROUGH = %w[class id key webmcp identity trusted_attributes data aria role style if unless].freeze
        COLOR_FAMILIES = %w[
          slate gray zinc neutral stone red orange amber yellow lime green emerald
          teal cyan sky blue indigo violet purple fuchsia pink rose
        ].freeze
        COLOR_UTILITIES = %w[
          bg text border ring fill stroke from to via outline decoration divide accent caret shadow
        ].freeze
        # The palette exit: a color-scale utility (bg-red-500) where a
        # semantic token belongs.
        RAW_COLOR = /\b(?:#{COLOR_UTILITIES.join("|")})-(?:#{COLOR_FAMILIES.join("|")})-\d{2,3}\b/
        COLOR_FUNCTIONS = %w[rgb rgba hsl hsla oklch oklab lab lch hwb color].freeze
        # The arbitrary exit: a color literal typed straight into a utility
        # (bg-[#6366f1], text-[oklch(0.7_0.1_250)]). Unanchored, so it reads
        # one class token and a whole rendered document alike - the eval's
        # universal gate shares it, and one pattern defines the exit.
        ARBITRARY_COLOR = /\b(?:#{COLOR_UTILITIES.join("|")})-\[(?:#|(?:#{COLOR_FUNCTIONS.join("|")})\()/
        # The cascade exit: the important modifier on one class token,
        # trailing (pl-2!) or the legacy leading form (!pl-2).
        IMPORTANT_MODIFIER = /\A!.|.!\z/
        # An arbitrary variant reaching past the element into markup by a
        # class Poetry does not draw ([&_.maplibregl-canvas]:,
        # [&>.ql-editor]:): another library's widget, whose stylesheet sits
        # outside the layers, where ! is the one way a utility wins. A
        # Poetry part (data-slot, a cn- class), an ancestor ([.dark_&]:) or
        # a bare tag ([&_svg]:) is not foreign.
        FOREIGN_REACH = /\[&[^\[\]]*\.(?!cn-)-?[A-Za-z_][\w-]*[^\[\]]*\]:/
        # The role a palette family most often plays, where it has one: the
        # semantic token a color-scale utility stands in for. Purple, pink
        # and their neighbours have none and are left out.
        FAMILY_ROLES = {
          "red" => "destructive", "rose" => "destructive",
          "green" => "success", "emerald" => "success", "lime" => "success", "teal" => "success",
          "amber" => "warning", "yellow" => "warning", "orange" => "warning",
          "blue" => "info", "sky" => "info", "cyan" => "info", "indigo" => "info"
        }.freeze
        # The grey families, read by what the utility paints, not by a role.
        NEUTRAL_FAMILIES = %w[slate gray zinc neutral stone].freeze
        # The utilities that draw a line: a grey there is the border token.
        LINE_UTILITIES = %w[border divide outline].freeze
        # One palette class apart: variants, utility, family, shade, opacity.
        PALETTE_CLASS = %r{\A(?<variants>(?:[^:\s]+:)*)!?(?<utility>#{COLOR_UTILITIES.join("|")})-
                           (?<family>#{COLOR_FAMILIES.join("|")})-(?<shade>\d{2,3})(?<opacity>/[\w.\[\]%]+)?!?\z}x
        # A color literal in an inline style (color: #333; background:
        # rgb(...)) - a url(#fragment) is not a color.
        STYLE_COLOR = /(?<!url\()#\h{3,8}\b|\b(?:#{COLOR_FUNCTIONS.join("|")})\([^)]*\)/i

        # A catalog over one registry root; the options are from_registries'.
        def self.from_registry(root, **)
          from_registries([root], **)
        end

        # A host catalog spans every installed poetry gem (ui + charts): a
        # gem whose components stay out of the merge leaves its helpers
        # name-valid but pathless, and every one of their blocks reads as a
        # yieldless wrapper block (the chart false-positive class).
        # host_registry: the app's own components (HostComponents.registry),
        # merged in beside the gem registries - their declared helpers join
        # the valid set and their contracts are checked like any other.
        # rubocop:disable Metrics/ParameterLists
        def self.from_registries(roots, helpers: nil, icon_names: nil, host_registry: nil, host_helpers: nil,
                                 icon_libraries: nil, icon_aliases: nil, icon_library_aliases: nil, icon_finder: nil)
          # rubocop:enable Metrics/ParameterLists
          payloads = roots.map do |root|
            YAML.load_file(Pathname.new(root).join(Registry::RELATIVE_PATH), aliases: true)
          end
          components = payloads.map { |payload| payload.fetch("components") }.reduce({}, :merge)
          helper_args = payloads.map { |payload| payload["helper_args"] || {} }.reduce({}, :merge)
          # The family's internals: every registry's list, plus core's own
          # (its registry is internal and never one of the roots, but its
          # hidden namespaces are the ones a host most often reaches for).
          internals = payloads.flat_map { |payload| Array(payload["internals"]) }
          internals += Registry.committed(Poetry::Core.root).internals
          if host_registry
            components = components.merge(host_registry.entries)
            helper_args = helper_args.merge(host_registry.helper_args || {}) if host_registry.respond_to?(:helper_args)
          end
          new(components,
              helpers: helpers,
              helper_entries: payloads.map { |payload| payload["helpers"] || {} }.reduce({}, :merge),
              icon_names: icon_names,
              helper_args: helper_args,
              host_helpers: host_helpers,
              internals: internals.uniq.sort,
              icon_libraries: icon_libraries,
              icon_aliases: icon_aliases,
              icon_library_aliases: icon_library_aliases,
              icon_finder: icon_finder)
        end

        # The catalog for an app from what is committed, the app never
        # booted: what the MCP server's check tool and `bin/poetry check`
        # read. The gems' registries and the app's own file
        # (`bin/rails poetry:registry`) give the components; an app that
        # never committed its file has its declared helpers read from
        # source, valid by name with contracts unknown; the app's own
        # `poetry_*` helper methods are read from app/helpers; and the icon
        # sets are the bundle's, the active one read from the app's
        # configuration source ({Icons::Declared}).
        #
        # A booted check ({Poetry::Ui::CheckCatalog}) builds the same
        # catalog from the loaded classes. The two agree wherever the
        # committed files are current.
        #
        # @param app_root [String, Pathname, nil] the app, or nil for the gems alone
        # @param roots [Array<String, Pathname>, nil] the registry roots;
        #   the bundle's published registries and the app's when left out
        # @param helpers [Array<String>, nil] the full set of valid helper
        #   names, where the caller has it (see {#initialize})
        # @return [Catalog]
        # @raise [ArgumentError] with no registry root
        def self.committed(app_root: nil, roots: nil, helpers: nil)
          roots ||= Registry.gem_roots(app_root: app_root)
          merged = Registry.merged(roots, source_root: roots.first)
          helper_entries = (merged.helpers || {}).dup
          # Only for an app that never committed its registry: once the
          # file exists it is the truth (helpers, contracts), not the scan.
          if app_root && !Registry.published_at?(app_root)
            HostComponents.declared_helpers(root: app_root).each { |name| helper_entries[name] ||= {} }
          end
          mapped = merged.entries.filter_map { |path, entry| Registry.helper_for(path, entry) }
          new(merged.entries,
              helpers: helpers && (helpers + mapped).uniq,
              helper_entries: helper_entries,
              helper_args: merged.helper_args,
              host_helpers: app_root ? HostComponents.helper_methods(root: app_root) : nil,
              internals: (merged.internals + Registry.committed(Poetry::Core.root).internals).uniq.sort,
              **Icons::Declared.catalog(root: app_root))
        end

        # helpers: the FULL set of valid poetry_* helper method names (from
        # the host's ComponentsHelper) - the truth for "is this a real
        # helper". Group / provider / item helpers (poetry_bubble_group,
        # poetry_tooltip_provider) are valid but map to no component, so they
        # pass the existence check and skip option/variant validation. When
        # omitted, the valid set falls back to the component-mapped helpers
        # plus the registry's own "helpers" section (helper_entries), which
        # also carries the value contracts runtime-enforced inside wrapper
        # helpers (poetry_input_group_addon align: et al). icon_names: the
        # active icon set's valid names - when given, icon-formatted option
        # values are checked for membership, not just shape. icon_libraries:
        # every registered set's names by library key, so a call naming its
        # set (`library: :tabler`) is checked against that set; a key whose
        # names are nil is a set known to exist and nothing more, so a call
        # naming it has its icon checked for shape alone. icon_aliases:
        # the active set's old names => current names (an old name renders,
        # and check warns with the rename); icon_library_aliases: the same by
        # library key.
        # rubocop:disable Metrics/ParameterLists
        def initialize(components, helpers: nil, helper_entries: nil, icon_names: nil, helper_args: nil,
                       host_helpers: nil, internals: [], icon_libraries: nil, icon_aliases: nil,
                       icon_library_aliases: nil, icon_finder: nil)
          # rubocop:enable Metrics/ParameterLists
          @components = components
          @icon_finder = icon_finder
          @internals = internals
          @helper_entries = helper_entries || {}
          @helper_args = helper_args || {}
          @icon_names = icon_names&.to_set(&:to_s)
          @icon_libraries = icon_libraries&.to_h { |key, names| [key.to_s, names&.to_set(&:to_s)] }
          @icon_aliases = (icon_aliases || {}).to_h { |old, current| [old.to_s, current.to_s] }
          @icon_library_aliases = (icon_library_aliases || {}).to_h do |key, map|
            [key.to_s, map.to_h { |old, current| [old.to_s, current.to_s] }]
          end
          # The app's own poetry_* helper METHODS (HostComponents.helper_methods:
          # a pagination adapter, a wrapper of the host's own) - valid by
          # name, contracts their own.
          @host_helpers = (host_helpers || []).to_set(&:to_s)
          # helper name -> registry path: poetry_ + the path under the gem
          # namespace (poetry/ui/command/dialog -> poetry_command_dialog,
          # avoiding the last-segment collision with poetry/ui/dialog). The
          # prefix strip covers every poetry gem, not just poetry/ui/ - a
          # merged catalog carries poetry/charts/* too, and a chart helper
          # that fails to map here reads as a yielding wrapper (the chart
          # yieldless-block false positives).
          # Every entry names its helper (the registry stamps the gems'
          # convention and an app component's declaration); an entry with
          # none has no helper to lint, so it maps nowhere.
          @path_by_helper = components.filter_map do |path, entry|
            helper = Registry.helper_for(path, entry)
            [helper, path] if helper
          end.to_h
          @helper_by_path = @path_by_helper.invert
          @helper_names = ((helpers&.map(&:to_s) || @path_by_helper.keys) + @helper_entries.keys).to_set
          @helper_names.merge(@host_helpers)
        end

        # The active icon set's names, or nil when membership is not checked.
        attr_reader :icon_names

        # Every registered set's names by library key, or nil when unknown.
        attr_reader :icon_libraries

        # What to add to an unknown icon name nothing is close to: the
        # active set's advice for the word (the icons filed under it, what
        # the set does not draw), or nothing without a finder.
        #
        # @param name [String] the unknown name
        # @return [String] the advice, led by a dash, or an empty string
        def icon_advice(name)
          advice = @icon_finder ? @icon_finder.advice(name) : ""
          advice.empty? ? "" : " - #{advice}"
        end

        # The renamed-icon map for a library (nil: the active set).
        def icon_aliases_for(library = nil) = library ? @icon_library_aliases.fetch(library, {}) : @icon_aliases

        # The family's `@api private` namespaces (the registries' "internals"
        # sections), top-most only.
        #
        # @return [Array<String>]
        attr_reader :internals

        # Whether a written constant path names an internal, or sits under one.
        #
        # @param path [String] a fully qualified constant name as written
        # @return [Boolean]
        def internal?(path) = ApiInternals.internal?(path, @internals)

        # Every valid helper name.
        def helper_names = @helper_names.to_a

        # Whether the name is a valid helper.
        def helper?(name) = @helper_names.include?(name)

        # A helper method the app defines under the prefix and no registry
        # describes: the name is valid, its contract is the app's own. A
        # registry entry of the same name (a gem helper the app redefines)
        # keeps the registry's contract.
        def host_helper?(name)
          @host_helpers.include?(name) && !@path_by_helper.key?(name) && !@helper_entries.key?(name)
        end

        # The registry path a helper renders, or nil.
        def path_for(helper) = @path_by_helper[helper]
        # A component's registry entry by path (its styles, options, slots), or nil.
        def component_entry(path) = @components[path]
        # The helper that renders a registry path (the declared name, or the
        # poetry_ convention).
        def helper_for(path) = @helper_by_path[path]

        # Max positional arity for a helper, or nil when the registry does
        # not state one (legacy registries stay lint-identical).
        def helper_args(helper) = @helper_args[helper]

        # A pathless helper that DECLARES it yields (registry helpers
        # section, "yields" key): the dispatcher exception to the
        # no-wrapper-yields invariant - poetry_chart routes to a component
        # that yields its slot builder.
        def helper_yields?(helper) = !@helper_entries.dig(helper, "yields").nil?

        # A helper whose component entry declares "identity" => false, or
        # a pathless helper whose registry helpers-section entry declares
        # it (a table part helper stamps no poetry-minted id): its rendered
        # output carries no random id, so key:/id: have nothing to
        # stabilize and the stable-identity rules skip it. Legacy entries
        # (no key) read as minting - their warnings stand.
        def identity_free?(helper)
          @components.dig(@path_by_helper[helper], "identity") == false ||
            @helper_entries.dig(helper, "identity") == false
        end

        # The element-level wiring projection: which elements of
        # a component carry which controllers, values, actions, and
        # targets - use_stimulus declarations, serialized. Empty for
        # registries that predate the projection; future check rules and
        # suggestions read the component's actual wiring here instead of
        # the controllers section's whole-API view.
        def stimulus_wiring(path)
          @components.dig(path, "stimulus") || []
        end

        # The component's declared agent tools (the operate surface a
        # webmcp: instance registers).
        def tools_of(path)
          @components.dig(path, "tools") || []
        end

        # The names of the behaviors a component uses (the registry's
        # behaviors section).
        def behaviors_of(path)
          (@components.dig(path, "behaviors") || []).map { |behavior| behavior["name"] }
        end

        # Every option and style name a component declares.
        def option_names(path)
          entry = @components.fetch(path, {})
          (entry["options"] || []).map { |option| option["name"] } +
            (entry["styles"] || []).map { |style| style["name"] }
        end

        # The full declaration (variants/required/default/format) for one
        # option or style attribute, or nil for pass-through keys.
        def option_entry(path, key)
          entry = @components.fetch(path, {})
          ((entry["options"] || []) + (entry["styles"] || [])).find { |option| option["name"] == key }
        end

        # Options a call cannot omit: required with no default to fall back
        # on (poetry_icon name:). Required styles WITH defaults (alert
        # variant:) are satisfiable by omission and stay out.
        def required_options(path)
          entry = @components.fetch(path, {})
          ((entry["options"] || []) + (entry["styles"] || []))
            .select { |option| option["required"] && !option.key?("default") }
            .map { |option| option["name"] }
        end

        # Slot queries take an OWNER: a component path (String) or a nested
        # builder surface (Hash - the "builders" payload of a slot entry),
        # so `menubar.with_menu do |menu|` and `menu.with_item` walk
        # the same rules at every depth.
        def slots_of(owner)
          owner.is_a?(Hash) ? (owner["slots"] || []) : (@components.dig(owner, "slots") || [])
        end

        # The slot extras of an owner: a registry entry hash carries its own, a component name looks them up.
        def slot_extras_of(owner)
          owner.is_a?(Hash) ? (owner["slot_extras"] || []) : (@components.dig(owner, "slot_extras") || [])
        end

        # The slot behind a with_<name> call: exact match, the singular form
        # of a many-slot (renders_many :items => with_item), or one of a
        # polymorphic slot's types (with_separator => items' separator type).
        def slot_entry(owner, name)
          slots_of(owner).find do |slot|
            slot["name"] == name || (slot["many"] && slot["name"] == "#{name}s") ||
              (slot["types"] || []).include?(name)
          end
        end

        # Hand-rolled with_* conveniences the registry knows are real
        # (NavigationMenu#with_link) - valid calls with no slot entry to
        # validate against.
        def slot_extra?(owner, name)
          slot_extras_of(owner).include?(name)
        end

        # Every name valid after with_ on this owner (many-slots accept both
        # the plural and the singular setter; polymorphic slots accept one
        # setter per type).
        def slot_call_names(owner)
          slots_of(owner).flat_map do |slot|
            names = slot["many"] ? [slot["name"], slot["name"].delete_suffix("s")] : [slot["name"]]
            names + (slot["types"] || [])
          end + slot_extras_of(owner)
        end

        # The declared value contract of a wrapper helper's option (from the
        # registry "helpers" section), or nil.
        def helper_option_entry(helper, key)
          (@helper_entries.dig(helper, "options") || []).find { |option| option["name"] == key }
        end

        # The component's requires_content hint (Avatar: "the initials
        # fallback"), or nil when content is optional.
        def requires_content(path)
          @components.dig(path, "requires_content")
        end

        # Setters an owner's call cannot omit (Menubar's menu without
        # with_trigger raises at render) - setter
        # name => hint, at every depth the slot queries work at.
        def required_slots(owner)
          (owner.is_a?(Hash) ? owner["required_slots"] : @components.dig(owner, "required_slots")) || {}
        end

        # The conditional any-of contracts: groups of alternatives
        # (content / slots / options) of which a call must satisfy at least
        # one - Button's visible-content rule, Command's accessible name.
        def requires_any(path)
          @components.dig(path, "requires_any") || []
        end

        # The setter names that satisfy one required-slot key: the slot's
        # own name, a collection's singular, and every polymorphic type
        # ("at least one item" is satisfied by any member of the union -
        # exactly the runtime items? predicate).
        def satisfying_setters(owner, key)
          slot = slot_entry(owner, key)
          return [key] unless slot

          names = [slot["name"]]
          names << slot["name"].delete_suffix("s") if slot["many"]
          names + (slot["types"] || [])
        end

        # Class tokens painting a color outside the tokens: palette
        # utilities and arbitrary literals, variant prefixes included.
        def raw_colors(class_string)
          class_string.split.select { |token| token.match?(RAW_COLOR) || token.match?(ARBITRARY_COLOR) }
        end

        # The semantic token a palette class most likely stands for, as
        # the class to write in its place (variants and opacity kept), or
        # nil where the family has no role or the class is an arbitrary
        # literal. A red is destructive, a green success, an amber
        # warning, a blue info (or the primary, on a filled background); a
        # grey is read by what it paints: text is foreground or muted
        # foreground by its shade, a pale background is muted, a line is
        # the border. A pale status background is the status at a tenth.
        #
        # @param token [String] one class token (`hover:bg-red-600`)
        # @return [String, nil] the class to use (`hover:bg-destructive`)
        def token_for(token)
          parts = PALETTE_CLASS.match(token) or return
          shade = parts[:shade].to_i
          neutral = NEUTRAL_FAMILIES.include?(parts[:family])
          named = neutral ? neutral_token(parts[:utility], shade) : role_token(parts, shade)
          named && named.split(" or ").map { |name| "#{parts[:variants]}#{name}" }.join(" or ")
        end

        # A grey as the token for what the utility paints, or nil.
        def neutral_token(utility, shade)
          return "#{utility}-border" if LINE_UTILITIES.include?(utility)
          return "ring-ring" if utility == "ring"
          return ("bg-muted" if shade <= 200) if utility == "bg"
          return unless %w[text fill stroke].include?(utility)

          shade >= 700 ? "#{utility}-foreground" : "#{utility}-muted-foreground"
        end

        # A status family as its role on the utility, or nil for a family with none.
        def role_token(parts, shade)
          role = FAMILY_ROLES[parts[:family]] or return
          utility = parts[:utility]
          return "#{utility}-#{role}#{parts[:opacity]}" unless utility == "bg"
          return "bg-#{role}#{parts[:opacity] || "/10"}" if shade <= 200

          filled = "bg-#{role}#{parts[:opacity]}"
          role == "info" ? "bg-primary#{parts[:opacity]} or #{filled}" : filled
        end

        # Class tokens carrying the important modifier, but for those
        # reaching into another library's markup (FOREIGN_REACH).
        def important_tokens(class_string)
          class_string.split.grep(IMPORTANT_MODIFIER).grep_v(FOREIGN_REACH)
        end

        # Color literals in an inline style string.
        def style_colors(style_string)
          style_string.scan(STYLE_COLOR)
        end

        private :slots_of, :slot_extras_of, :neutral_token, :role_token
      end

      # Lints one ERB source string. Rules split cleanly: the Ruby-call rules
      # (component/option/variant) walk Prism ASTs of the ERB chunks; the
      # markup rules (wiring/color) walk herb's HTML attribute nodes.
      #
      # @api private
      class Linter
        # Any identifier: the definition lookup keeps the rule to registered
        # controllers (poetry's, and a host's once its manifest is registered).
        ACTION_TOKEN = /(?:[\w.:@-]+->)?(?<identifier>[a-z][\w-]*)#(?<method>\w+)/
        # Chrome's guidance for a registered tool name is 30 characters;
        # the composed poetry.{instance}.{tool} name is what an agent reads.
        WEBMCP_NAME_BUDGET = 30
        # A webmcp: instance name (snake_case, at most 64 characters).
        WEBMCP_NAME = /\A[a-z][a-z0-9_-]{0,63}\z/
        # The options that set a component's own heading level, each with
        # the slot whose presence draws the heading and the words for it.
        HEADING_OPTIONS = { "title_tag" => ["title", "its title"],
                            "heading_level" => ["item", "each item's heading"] }.freeze
        # The component a slot renders when the slot is itself a button.
        BUTTON_PATH = "poetry/ui/button"
        # What draws a control of its own: these inside a slot that is
        # already a button are a control in a control.
        CONTROL_HELPERS = %w[poetry_button poetry_link link_to button_to button_tag].freeze
        # The elements that are controls.
        CONTROL_TAGS = %w[button a].freeze
        # A setter that opens a block across ERB tags: its receiver, its
        # slot and the rest of its arguments.
        SETTER_BLOCK = /\A\s*(?<receiver>[a-z_]\w*)\.with_(?<slot>\w+)\b(?<rest>.*)\z/m
        # A heading level written as a tag name.
        HEADING_TAG = /\Ah([1-6])\z/
        # An HTML entity, and a tag, as they would be typed into a string.
        ESCAPED_ENTITY = /&(?:[a-zA-Z][a-zA-Z0-9]{1,30}|#\d{1,7}|#x\h{1,6});/
        ESCAPED_TAG = %r{</?[a-zA-Z][a-zA-Z0-9-]*(?:\s[^<>]*)?/?>}
        # The characters the common entities stand for.
        ENTITY_CHARACTERS = {
          "rsquo" => "’", "lsquo" => "‘", "rdquo" => "”", "ldquo" => "“", "amp" => "&", "mdash" => "—",
          "ndash" => "–", "hellip" => "…", "copy" => "©", "times" => "×", "middot" => "·", "bull" => "•",
          "rarr" => "→", "larr" => "←", "nbsp" => "a non-breaking space", "lt" => "<", "gt" => ">",
          "quot" => "\"", "apos" => "'"
        }.freeze
        POETRY_PREFIX = Stimulus::Manifest::POETRY_PREFIX
        # Elements with no interactive semantics of their own: a click
        # handler or role=button on one of these is a button in costume.
        INERT_TAGS = %w[div span p li tr td th section article header footer nav main aside figure img svg].freeze
        # A Stimulus controller whose name says it reorders rows by dragging
        # (the sortable wrappers an app writes or installs).
        REORDER_CONTROLLER = /sortable|reorder/i
        # Words that name a move on a button: the way a row moves without a drag.
        MOVE_WORDS = /\b(?:move|up|down|top|bottom|earlier|later|first|last)\b/i
        # The calls that render a button, read for a move's words.
        BUTTON_CALLS = /\b(?:button_to|button_tag|poetry_button)\b/
        # A literal `nil` argument, distinct from "no literal to check"
        # (dynamic values return plain nil and are left alone).
        NIL_LITERAL = Object.new.tap { |sentinel| sentinel.define_singleton_method(:inspect) { "nil" } }.freeze

        # A template linter over the catalog.
        def initialize(catalog)
          @catalog = catalog
        end

        # Lints one ERB template; a mailer template keeps its raw colors.
        # @param source [String] the ERB template source
        # @param mail [Boolean] a mailer template: email has no stylesheet
        #   and no tokens (mail clients drop var()), so a color literal is
        #   the only paint there is and the raw-color rule stays quiet;
        #   every other rule runs as on a page.
        # @param importmap_pins [Array<String>, nil] the host's importmap pins
        #   (Check.importmap_pins); nil skips the rules that read them
        # @param calls [Array<Call>, nil] a sink the known helper calls are
        #   appended to as they are validated (the audit's inventory)
        def lint(source, mail: false, importmap_pins: nil, calls: nil)
          require "herb"
          require "prism"
          @mail = mail
          @calls = calls
          # The host's importmap pins, when the runner read them (nil: no
          # importmap, so the pin rules stand down).
          @importmap_pins = importmap_pins
          # Every block-param binding this lint opens, in document order -
          # each accumulates the setters actually called on it so the
          # required-slot accounting can run once the whole template has
          # been walked (a with_trigger in the last chunk satisfies a
          # requirement opened in the first). Reset per lint: the Runner
          # reuses one Linter across files.
          @instances = []
          @headings = []
          @webmcp_names = {}
          @reorder_markers = []
          @move_controls = false
          document = Herb.parse(source)
          findings = document.errors.map do |error|
            Finding.new(rule: "parse-error", severity: :error, message: error.message,
                        line: error.location&.start&.line)
          end
          # Block-param name -> instance (owner + accounting), accumulated in
          # document order (the `do |alert|` chunk precedes the
          # `alert.with_icon` chunk), so slot calls resolve across ERB tag
          # boundaries.
          bindings = {}
          @element_controllers = []
          walk(document.value) do |node|
            findings.concat(ruby_findings(node, bindings)) if erb?(node)
            note_heading(node)
            # The open tag is visited before its attributes: its controller
            # list is the context every attribute below it is read in.
            @element_controllers = element_controllers(node) if node.class.name.to_s.end_with?("HTMLOpenTagNode")
            findings.concat(attribute_findings(node)) if node.is_a?(Herb::AST::HTMLAttributeNode)
            findings.concat(form_autosubmit_findings(node)) if open_tag?(node, "form")
            findings.concat(fake_button_findings(node)) if INERT_TAGS.include?(open_tag_name(node))
            note_reorder(node)
          end
          findings.concat(missing_slot_findings)
          findings.concat(heading_findings)
          findings.concat(drag_only_findings)
          findings.concat(transform_overlay_findings(document.value))
          findings.concat(nested_control_findings(document.value, bindings))
          findings.sort_by { |finding| [finding.line || 0, finding.rule] }
        end

        private

        # Whether a Herb node is an ERB tag with code, not a comment.
        def erb?(node)
          node.respond_to?(:content) && node.content.respond_to?(:value) &&
            node.class.name.include?("ERB") && !erb_comment?(node)
        end

        # <%# ... %> carries content like any output tag, whichever node
        # class the parser gives it - only the tag opening tells prose from
        # code. Comment text mentioning a helper ("a plain poetry_input
        # chromes it") must never reach Prism as Ruby (the helper-arity
        # false-positive class).
        def erb_comment?(node)
          node.respond_to?(:tag_opening) && node.tag_opening&.value == "<%#"
        end

        # --- Ruby-call rules (component / option / variant / value / slot) ---

        def ruby_findings(node, bindings)
          base_line = node.location.start.line
          parsed = Prism.parse(node.content.value)
          calls = []
          collect_calls(parsed.value, calls)
          held = held_objects(parsed.value)
          calls.reject! { |call| held.include?(call.object_id) }
          @calls&.concat(calls.filter_map { |call| call_record(call, base_line) })
          content_fed = content_fed_calls(parsed.value)
          findings = calls.flat_map { |call| call_findings(call, base_line, bindings, content_fed) }
          findings += slot_findings(parsed.value, bindings, base_line)
          findings += escaped_text_findings(calls, parsed.value, bindings, base_line)
          @internal_constants ||= InternalConstants.new(@catalog)
          findings += @internal_constants.lint(node.content.value, base_line: base_line)
          @island_imports ||= IslandImports.new
          findings += @island_imports.findings_in(parsed.value, @importmap_pins, base_line)
          mark_escaped_bindings(parsed.value, bindings)
          findings
        end

        # Receivers of a chained .with_content("...") - content arrives
        # without a block, so the missing-content-block rule stands down.
        def content_fed_calls(node, into = Set.new)
          return into unless node

          into << node.receiver if node.is_a?(Prism::CallNode) && node.name == :with_content && node.receiver
          if node.respond_to?(:compact_child_nodes)
            node.compact_child_nodes.each do |child|
              content_fed_calls(child, into)
            end
          end
          into
        end

        # Collects the receiverless helper calls under a node into the list.
        def collect_calls(node, into)
          return unless node

          # A bare call only: `u.badge` or `Foo.badge` is somebody's method,
          # not the view helper the catalog declares.
          into << node if node.is_a?(Prism::CallNode) && node.receiver.nil? && helper_call?(node.name.to_s)
          node.compact_child_nodes.each { |child| collect_calls(child, into) } if node.respond_to?(:compact_child_nodes)
        end

        # A poetry_* call (the gem convention, so an unknown one still reads
        # as unknown-component) or a helper the catalog knows by name (an
        # app component's declared helper).
        def helper_call?(name) = name.start_with?("poetry_") || @catalog.helper?(name)

        # The bare names a method is called on by name, where the catalog
        # knows no such helper: objects the template holds, not renders. A
        # mounted engine's route proxy takes the engine's name, so an engine
        # called poetry_docs is reached as `poetry_docs.root_path`. A render
        # is written with its options or its content, so a name given
        # arguments or a block is still read as one, and so is a name an
        # operator joins (`poetry_buton + tag.br`).
        def held_objects(root)
          held = Set.new
          walk_prism(root) do |node|
            next unless node.is_a?(Prism::CallNode) && node.call_operator_loc

            receiver = node.receiver
            held << receiver.object_id if variable_read_name(receiver) && !@catalog.helper?(receiver.name.to_s)
          end
          held
        end

        # The audit's record of a known helper call, or nil for a helper the
        # catalog does not know (that one is a finding, not inventory).
        def call_record(call, base_line)
          helper = call.name.to_s
          return unless @catalog.helper?(helper)

          # A literal nil is "not passed" to the inventory (the default
          # applies), unlike a dynamic value, which it lists as such.
          keywords = keyword_pairs(call).filter_map do |key, value, _line|
            [key, value] unless value.equal?(NIL_LITERAL)
          end
          first = positional_arguments(call)&.first
          first &&= literal_value(first)
          Call.new(helper: helper, line: base_line + (call.location.start_line - 1), keywords: keywords.to_h,
                   positional: first.equal?(NIL_LITERAL) ? nil : first)
        end

        # The findings for one helper call: an unknown helper, or its arity, block, options, values and content.
        def call_findings(call, base_line, bindings, content_fed = Set.new)
          helper = call.name.to_s
          line = base_line + (call.location.start_line - 1)

          unless @catalog.helper?(helper)
            suggestion = suggest(helper, @catalog.helper_names)
            return [Finding.new(rule: "unknown-component", severity: :error,
                                message: "no poetry component #{helper}", line: line, suggestion: suggestion)]
          end

          # A helper method of the app's own under the prefix (a pagination
          # adapter poetry:pagination copied in, a wrapper the host wrote):
          # no registry knows its options or whether it yields, so only the
          # wiring rules apply.
          if @catalog.host_helper?(helper)
            return passthrough_findings(keyword_pairs(call), base_line) + data_findings(call, base_line, helper)
          end

          # A valid helper with no component mapping (group / provider / item
          # wrapper): its registry-declared value contracts still check, and
          # NO wrapper yields anything to its block (a roster invariant) - a
          # declared block param will be nil at render
          # (e.g. `poetry_sidebar_group do |group|`).
          path = @catalog.path_for(helper)
          unless path
            return helper_findings(helper, call, base_line) + yieldless_findings(helper, call, line) +
                   helper_arity_findings(helper, call, line) + webmcp_form_findings(helper, call, line) +
                   passthrough_findings(keyword_pairs(call), base_line) + data_findings(call, base_line, helper)
          end

          record_binding(call, path, bindings, line)
          pairs = keyword_pairs(call)
          library = icon_library(pairs)
          findings = pairs.flat_map do |key, value, kw_line|
            option_findings(path, key, value, base_line + kw_line - 1, library: library)
          end
          findings + webmcp_findings(path, pairs, line) + motion_findings(path, call, base_line) +
            upload_findings(path, call, pairs, line) + island_findings(path, pairs, line) +
            missing_option_findings(path, helper_of(path), call, pairs, line) +
            helper_arity_findings(helper, call, line) +
            content_findings(path, helper, call, line, content_fed) +
            blockless_slot_findings(path, helper, call, pairs, line) +
            requires_any_findings(path, call, pairs, line, content_fed) +
            passthrough_findings(pairs, base_line, @catalog.option_names(path)) + data_findings(call, base_line, helper)
        end

        # The requires_content tier: a component that raises without a
        # content block, called with none.
        # Positional arguments or a chained .with_content may carry content
        # invisibly - such calls are left alone.
        def content_findings(path, helper, call, line, content_fed)
          hint = @catalog.requires_content(path)
          return [] unless hint
          return [] if call.block || content_fed.include?(call)

          positionals = positional_arguments(call)
          return [] if positionals.nil? || positionals.any?

          [Finding.new(rule: "missing-content-block", severity: :error,
                       message: "#{helper} requires a content block (#{hint})", line: line)]
        end

        # The helper-arity rule (e.g. `poetry_link "text", href:` on a
        # kwargs-only helper - an ArgumentError at render). Enforced
        # only where the registry states an arity - introspected from the
        # helper module's real signatures, never assumed - and only on
        # receiverless calls (a form builder's poetry_select owns its own
        # signature).
        def helper_arity_findings(helper, call, line)
          return [] if call.receiver

          allowed = @catalog.helper_args(helper)
          return [] unless allowed

          positionals = positional_arguments(call)
          return [] if positionals.nil? || positionals.size <= allowed

          limit = if allowed.zero?
                    "no positional arguments - options are keywords, content is the block"
                  else
                    "at most #{allowed} positional argument#{"s" if allowed > 1}"
                  end
          [Finding.new(rule: "helper-arity", severity: :error,
                       message: "#{helper} takes #{limit}", line: line)]
        end

        # The finding for a block parameter on a helper that yields nothing.
        def yieldless_findings(helper, call, line)
          return [] if @catalog.helper_yields?(helper)

          block = call.block
          return [] unless block.respond_to?(:parameters) && block.parameters

          [Finding.new(rule: "yieldless-block", severity: :error,
                       message: "#{helper} yields nothing to its block - the param will be nil; " \
                                "remove it and write the content directly", line: line)]
        end

        # The findings for one keyword on a helper call: reserved, unknown, or an off-contract value.
        def option_findings(path, key, value, line, library: nil)
          findings = []
          known = @catalog.option_names(path)
          entry = @catalog.option_entry(path, key)

          # The component's identity attribute: never overridable (the render
          # raises in development and test, drops it in production).
          return [reserved_finding("data-component", helper_of(path), line)] if key == "data-component"

          unless known.include?(key) || Catalog::PASSTHROUGH.include?(key)
            suggestion = suggest(key, known)
            # No suggestion => an intentional pass-through html attribute, not a
            # typo. A suggestion is the render-time raise (development, test).
            if suggestion
              findings << Finding.new(rule: "unknown-option", severity: :error,
                                      message: "#{helper_of(path)} has no option #{key} " \
                                               "(unknown keywords render as HTML attributes)",
                                      line: line, suggestion: suggestion)
            end
          end

          retired = entry && entry["deprecated"]
          findings << deprecated_finding(helper_of(path), key, retired, line) if retired
          findings + (entry ? value_findings(entry, helper_of(path), key, value, line, library: library) : [])
        end

        # An option its component has retired: it still works, and the
        # warning carries the option to write instead when one replaces it.
        def deprecated_finding(owner, key, notice, line)
          since = notice["since"] ? " since #{notice["since"]}" : ""
          advice = [notice["use"] && "use #{notice["use"]}:", notice["note"]].compact.join(" - ")
          Finding.new(rule: "deprecated-option", severity: :warning,
                      message: "#{key}: is deprecated on #{owner}#{since}#{" - #{advice}" unless advice.empty?}",
                      line: line, suggestion: notice["use"], subject: key)
        end

        # The value-contract tier: the call shapes that raise or misrender
        # at render time - enumerated values on any declared attribute, literal nil
        # or an empty literal against required options, and icon-name
        # format/membership.
        def value_findings(entry, owner, key, value, line, library: nil)
          if value.equal?(NIL_LITERAL)
            return [] unless entry["required"]

            return [Finding.new(rule: "missing-option", severity: :error,
                                message: "#{key}: is required on #{owner} and cannot be nil", line: line)]
          end
          return [] unless value
          # An empty literal is no value either: a required option written
          # as "" (a link's address left for later) raises at render.
          if value == "" && entry["required"]
            return [Finding.new(rule: "missing-option", severity: :error,
                                message: "#{key}: is required on #{owner} and cannot be empty", line: line)]
          end

          variants = entry["variants"]
          if variants && !variants.include?(value)
            return [Finding.new(rule: "unknown-variant", severity: :error,
                                message: "#{key}: #{value.inspect} is not a #{owner} #{key} " \
                                         "(#{variants.join(", ")})",
                                line: line, suggestion: suggest(value, variants))]
          end

          entry["format"] == "icon-name" ? icon_findings(key, value, line, library) : []
        end

        # The literal `library:` a call names, or nil (the active set).
        def icon_library(pairs)
          value = pairs.find { |key, _value, _line| key == "library" }&.dig(1)
          value.is_a?(String) ? value : nil
        end

        # Icon names are kebab-case names from the active icon set, or from the
        # set a literal `library:` names. Shape is always checkable (a snake_case
        # `:folder_plus` never renders); membership only when the catalog carries
        # the set's names.
        def icon_findings(key, value, line, library = nil)
          return [unknown_library_finding(library, line)] if library && @catalog.icon_libraries &&
                                                             !@catalog.icon_libraries.key?(library)

          names = library && @catalog.icon_libraries ? @catalog.icon_libraries[library] : @catalog.icon_names
          unless value.match?(Icons::FileSet::NAME_FORMAT)
            kebab = value.tr("_", "-")
            suggestion = kebab if kebab.match?(Icons::FileSet::NAME_FORMAT) && (names.nil? || names.include?(kebab))
            return [Finding.new(rule: "unknown-icon", severity: :error,
                                message: "#{key}: #{value.inspect} is not an icon name " \
                                         "(icon names are kebab-case, like :\"circle-alert\")",
                                line: line, suggestion: suggestion)]
          end
          return [] if names.nil? || names.include?(value)

          current = @catalog.icon_aliases_for(library)[value]
          return [renamed_icon_finding(key, value, current, line)] if current

          # Icons.suggest, not the generic checker: it catches the Lucide v1
          # reversed-compound renames (alert-circle -> circle-alert) that
          # edit distance misses every time.
          set = library ? "the #{library} icon set" : "the icon set"
          suggestion = Icons.suggest(value, names)
          advice = suggestion || library ? "" : @catalog.icon_advice(value)
          [Finding.new(rule: "unknown-icon", severity: :error,
                       message: "#{key}: #{value.inspect} is not in #{set}#{advice}", line: line,
                       suggestion: suggestion, subject: value)]
        end

        # An old name the set still renders through an alias: a warning
        # that carries the rename.
        def renamed_icon_finding(key, value, current, line)
          Finding.new(rule: "renamed-icon", severity: :warning,
                      message: "#{key}: #{value.inspect} was renamed #{current.to_sym.inspect} upstream; " \
                               "the old name still renders through an alias",
                      line: line, suggestion: current, subject: value)
        end

        # A `library:` no registered set answers to: the render raises.
        def unknown_library_finding(library, line)
          known = @catalog.icon_libraries.keys.sort
          Finding.new(rule: "unknown-icon-library", severity: :error,
                      message: "library: #{library.to_sym.inspect} is not a registered icon set " \
                               "(require the gem that provides it; registered: #{known.join(", ")})",
                      line: line, suggestion: suggest(library, known))
        end

        # Required-with-no-default options that a literal call omits (a
        # **splat may carry anything - such calls are left alone).
        def missing_option_findings(path, owner, call, pairs, line)
          # A receiver'd call owns its contract (a form builder's
          # poetry_date_picker supplies name: itself) - same stand-down as
          # helper arity. A positional argument may feed a required option
          # (poetry_typewriter("Hello") is text: "Hello"), as it may feed
          # content - the same stand-down as the content rule.
          return [] if splatted?(call) || call.receiver
          return [] if positional_arguments(call)&.any?

          (@catalog.required_options(path) - pairs.map(&:first)).map do |key|
            Finding.new(rule: "missing-option", severity: :error,
                        message: "#{key}: is required on #{owner}", line: line)
          end
        end

        # A wrapper helper (no component mapping) with registry-declared
        # value contracts: poetry_input_group_addon(align: :leading) fails
        # here the way it fails at render - minus the render.
        def helper_findings(helper, call, base_line)
          keyword_pairs(call).flat_map do |key, value, kw_line|
            entry = @catalog.helper_option_entry(helper, key)
            entry ? value_findings(entry, helper, key, value, base_line + kw_line - 1) : []
          end
        end

        # --- slot rules (typed slots are prop calls, not blocks) ---

        # A poetry_* call opening a block binds its param name to the
        # component (poetry_alert do |alert| -> alert), so later chunks can
        # validate alert.with_icon(...) against the alert slot surface.
        # Bindings map param name -> instance: owner is a component path or
        # a nested builder surface, label names the owner in
        # messages, and called/escaped carry the required-slot accounting.
        def record_binding(call, path, bindings, line)
          name = block_param_name(call)
          return unless name

          bindings[name] = track_instance(owner: path, label: helper_of(path), line: line)
          bindings[name][:heading] = component_heading(call, path)
        end

        # The heading a component draws for itself: the option that sets
        # its level, the slot whose presence draws it, and the level. A
        # level the call names is the author's (authored: true); one the
        # call leaves to the default is the component's. Nil for a
        # component with no such option and for a level the call computes.
        def component_heading(call, path)
          HEADING_OPTIONS.each do |option, (slot, words)|
            default = @catalog.option_entry(path, option)&.dig("default").to_s[HEADING_TAG, 1]
            next unless default

            given = keyword_pairs(call).find { |key, _value, _line| key == option }
            return nil if splatted?(call) || (given && given[1].to_s[HEADING_TAG, 1].nil?)

            level = given ? given[1].to_s[HEADING_TAG, 1] : default
            return { option: option, slot: slot, words: words, level: level.to_i, authored: !given.nil? }
          end
          nil
        end

        # Records a hand-written heading element's level and line.
        def note_heading(node)
          level = open_tag_name(node).to_s[HEADING_TAG, 1]
          @headings << { line: node.location.start.line, level: level.to_i, authored: true } if level
        end

        # A heading that lands more than one level below the one above it:
        # the outline skips a level. Two kinds are told apart. A
        # component's own heading left at its default level is measured
        # against the last heading the author chose, and every such one is
        # reported, so siblings are fixed together. A heading the author
        # wrote (an element, or a level a call names) is measured against
        # the heading just above it, counted at the level its own finding
        # asks for. A template with no heading above is a fragment and is
        # left alone.
        def heading_findings
          drawn = @instances.filter_map do |instance|
            heading = instance[:heading]
            next unless heading && instance[:called].include?(heading[:slot])

            { line: instance[:line], level: heading[:level], authored: heading[:authored], instance: instance }
          end
          chosen = above = nil
          (@headings + drawn).sort_by.with_index { |entry, index| [entry[:line] || 0, index] }.filter_map do |entry|
            if entry[:authored]
              finding = written_skip_finding(entry, above) if above && entry[:level] > above + 1
              chosen = entry
              above = finding ? above + 1 : entry[:level]
              next finding
            end
            skips = chosen && entry[:level] > chosen[:level] + 1
            above = skips ? chosen[:level] + 1 : entry[:level]
            heading_skip_finding(entry[:instance], chosen[:level]) if skips
          end
        end

        # The finding for a heading the author wrote that skips a level.
        def written_skip_finding(entry, above)
          instance = entry[:instance]
          what = "this h#{entry[:level]}"
          what = "#{instance[:label]}'s #{instance[:heading][:option]}: :h#{entry[:level]}" if instance
          Finding.new(rule: "heading-skip", severity: :warning,
                      message: "#{what} follows an h#{above} - heading levels go one step at a time: make it an " \
                               "h#{above + 1} (how large a heading looks is its classes, not its level)",
                      line: entry[:line])
        end

        # The finding for one component heading that skips a level.
        def heading_skip_finding(instance, above)
          heading = instance[:heading]
          Finding.new(rule: "heading-skip", severity: :warning,
                      message: "#{instance[:label]} draws #{heading[:words]} as an h#{heading[:level]} unless " \
                               "#{heading[:option]}: says otherwise, and the heading above it is an h#{above} - " \
                               "pass #{heading[:option]}: :h#{above + 1} so the outline does not skip a level",
                      line: instance[:line])
        end

        # Text a block hands back as a plain string is escaped: an entity
        # or a tag written inside it is shown as it is typed. Reads the
        # block of every helper call and of every setter on a tracked
        # binding; a string made safe (.html_safe, raw) is a call, not a
        # string, and is left alone.
        def escaped_text_findings(calls, root, bindings, base_line)
          setters = []
          collect_slot_calls(root, setters)
          setters.select! { |call| bindings.key?(receiver_name(call)) }
          (calls.select { |call| @catalog.helper?(call.name.to_s) } + setters).filter_map do |call|
            text = block_string(call)
            shown = text && (text[ESCAPED_ENTITY] || text[ESCAPED_TAG])
            next unless shown

            Finding.new(rule: "escaped-markup", severity: :error, message: escaped_message(shown),
                        line: base_line + (call.location.start_line - 1))
          end
        end

        # The string a call's block returns when that is all the block is.
        def block_string(call)
          body = call.block.respond_to?(:body) ? call.block.body : nil
          statements = body.respond_to?(:body) ? body.body : []
          statement = statements.first if statements.size == 1
          return statement.unescaped if statement.is_a?(Prism::StringNode)
          return unless statement.is_a?(Prism::InterpolatedStringNode)

          statement.parts.grep(Prism::StringNode).map(&:unescaped).join(" ")
        rescue StandardError
          nil # a block shape Prism could not recover fully never blocks linting
        end

        # What to write instead of the entity or the tag.
        def escaped_message(shown)
          if shown.start_with?("&")
            character = ENTITY_CHARACTERS[shown[/\w+/]]
            fix = character ? "write the character itself (#{character})" : "write the character itself"
            return "#{shown} will show as text: a block's string is escaped - #{fix}"
          end
          "#{shown} will show as text: a block's string is escaped - write the markup in the template " \
            "(a do ... end block with the HTML in it), not in a Ruby string"
        end

        # Records a block-param binding for the required-slot accounting.
        def track_instance(owner:, label:, line:)
          instance = { owner: owner, label: label, line: line, called: Set.new, escaped: false }
          @instances << instance
          instance
        end

        # The first block parameter's name, or nil when the block has none or Prism could not read it.
        def block_param_name(call)
          block_parameters = call.block&.parameters&.parameters
          name = block_parameters && block_parameters.requireds.first&.name
          name&.to_s
        rescue StandardError
          nil # a block shape Prism could not recover fully never blocks linting
        end

        # The findings for every slot setter called on a tracked binding.
        def slot_findings(root, bindings, base_line)
          slot_calls = []
          collect_slot_calls(root, slot_calls)
          slot_calls.flat_map do |call|
            instance = bindings[receiver_name(call)]
            instance ? slot_call_findings(call, instance, base_line, bindings) : []
          end
        end

        # Collects the with_ setter calls with a receiver under a node into the list.
        def collect_slot_calls(node, into)
          return unless node

          into << node if node.is_a?(Prism::CallNode) && node.name.to_s.start_with?("with_") && node.receiver
          return unless node.respond_to?(:compact_child_nodes)

          node.compact_child_nodes.each do |child|
            collect_slot_calls(child, into)
          end
        end

        # Inside one ERB chunk the receiver parses as a local variable; in a
        # later chunk the same name parses as a bare method call - both are
        # the block param the bindings map knows.
        def receiver_name(call)
          receiver = call.receiver
          case receiver
          when Prism::LocalVariableReadNode then receiver.name.to_s
          when Prism::CallNode then receiver.name.to_s if receiver.receiver.nil? && receiver.arguments.nil?
          end
        end

        # The findings for one slot setter call: an unknown slot, else its
        # arity, block, keywords and wiring, and the component rules when
        # the slot renders one.
        def slot_call_findings(call, instance, base_line, bindings)
          owner = instance[:owner]
          slot_name = call.name.to_s.delete_prefix("with_")
          instance[:called] << slot_name
          line = base_line + (call.location.start_line - 1)
          entry = @catalog.slot_entry(owner, slot_name)
          return unknown_slot_findings(owner, slot_name, instance[:label], line) unless entry

          bind_builder_surface(call, entry, slot_name, bindings, line)
          findings = arity_findings(entry, slot_name, call,
                                    line) + inline_nested_control_findings(call, entry, instance, line) +
                     setter_block_findings(entry, slot_name, call, line) +
                     setter_keyword_findings(entry, slot_name, call, base_line) +
                     passthrough_findings(keyword_pairs(call), base_line) +
                     data_findings(call, base_line, instance[:label])
          component = entry["component"]
          return findings unless component

          findings + typed_slot_findings(call, component, slot_name, base_line, line)
        end

        # The finding for a setter naming no slot; none when the slot is a declared extra.
        def unknown_slot_findings(owner, slot_name, label, line)
          return [] if @catalog.slot_extra?(owner, slot_name)

          [Finding.new(rule: "unknown-slot", severity: :error, message: "#{label} has no slot #{slot_name}",
                       line: line, suggestion: suggest(slot_name, @catalog.slot_call_names(owner)))]
        end

        # A setter opening a block over a declared builder binds the nested
        # surface (menubar.with_menu do |menu| - menu's own items then lint
        # at this same depth).
        def bind_builder_surface(call, entry, slot_name, bindings, line)
          surface = entry.dig("builders", slot_name)
          param = surface && block_param_name(call)
          return unless param

          bindings[param] = track_instance(owner: surface, label: "with_#{slot_name}", line: line)
        end

        # A typed slot IS a component call: the option and value rules, the
        # block-form trap (with_icon do ... end builds the component with no
        # props at all), the content-block requirement and the any-of groups.
        def typed_slot_findings(call, component, slot_name, base_line, line)
          pairs = keyword_pairs(call)
          library = icon_library(pairs)
          findings = pairs.flat_map do |key, value, kw_line|
            option_findings(component, key, value, base_line + kw_line - 1, library: library)
          end
          unless splatted?(call)
            findings += (@catalog.required_options(component) - pairs.map(&:first)).map do |key|
              Finding.new(rule: "missing-option", severity: :error,
                          message: "#{slot_name} is a typed slot rendering #{helper_of(component)} - pass " \
                                   "#{key}: (with_#{slot_name}(#{key}: ...)), not a block", line: line)
            end
          end
          if (hint = @catalog.requires_content(component)) && call.block.nil?
            findings << Finding.new(rule: "missing-content-block", severity: :error,
                                    message: "with_#{slot_name} renders #{helper_of(component)}, which " \
                                             "requires a content block (#{hint})", line: line)
          end
          findings + slot_requires_any_findings(call, component, slot_name, pairs, line)
        end

        # The any-of contracts ride the component fact too (e.g.
        # with_action(label:) - a Button through a forwarding lambda, nothing
        # visible). At a slot site the block IS the content; sub-slot
        # alternatives are unreachable and drop out of the satisfiable set,
        # so the phrase names only what THIS site can still do. A splat or a
        # positional argument is an unknowable path, and stands down.
        def slot_requires_any_findings(call, component, slot_name, pairs, line)
          return [] if splatted?(call) || positional_arguments(call).nil? || positional_arguments(call).any?

          keys = pairs.map(&:first)
          @catalog.requires_any(component).filter_map do |group|
            next if call.block && group["content"]
            next if (group["options"] || []).intersect?(keys)

            reachable = group.slice("hint", "content", "options")
            reachable = group unless reachable["content"] || reachable["options"]
            Finding.new(rule: "requires-any", severity: :error,
                        message: "with_#{slot_name} renders #{helper_of(component)}, which " \
                                 "requires #{RequiresAny.phrase(reachable)}", line: line)
          end
        end

        # --- the required-slot tier (setters a call cannot omit) ---

        # A required-slot component called with NO block cannot set the
        # slot at all (the setters live on the block param) - the blockless
        # sibling of the bound-block accounting below. Positional arguments
        # or a same-named keyword may carry the requirement invisibly, and
        # a receiver'd call (a form builder's poetry_select) owns its own
        # contract - all of those stand down.
        def blockless_slot_findings(path, helper, call, pairs, line)
          return [] if call.block || call.receiver

          required = @catalog.required_slots(path)
          return [] if required.empty?

          positionals = positional_arguments(call)
          return [] if positionals.nil? || positionals.any? || splatted?(call)

          keys = pairs.map(&:first)
          required.filter_map do |key, hint|
            next if keys.include?(key)

            Finding.new(rule: "missing-slot", severity: :error,
                        message: "#{helper} requires with_#{key} (#{hint}) - open a block: " \
                                 "#{helper}(...) do |c| ... c.with_#{key} ... end", line: line)
          end
        end

        # The conditional any-of tier: the contracts no single-fact rule
        # can state. A group passes when ANY listed
        # alternative is satisfied or possibly satisfied: a block counts
        # for content AND for slot alternatives (the setters may be called
        # inside), a listed option key counts by presence (a literal-false
        # loading: is the runtime's to catch), and receiver'd calls,
        # splats, and positionals stand the whole rule down.
        def requires_any_findings(path, call, pairs, line, content_fed)
          groups = @catalog.requires_any(path)
          return [] if groups.empty? || call.receiver || splatted?(call)

          positionals = positional_arguments(call)
          return [] if positionals.nil? || positionals.any?

          keys = pairs.map(&:first)
          groups.filter_map do |group|
            next if call.block && (group["content"] || (group["slots"] || []).any?)
            next if content_fed.include?(call) && group["content"]
            next if (group["options"] || []).intersect?(keys)

            Finding.new(rule: "requires-any", severity: :error,
                        message: "#{helper_of(path)} requires #{RequiresAny.phrase(group)}", line: line)
          end
        end

        # A bound block param that travels anywhere except a with_* receiver
        # position (a partial's locals, a helper argument, a non-setter
        # method) may set slots where this lint cannot see - required-slot
        # accounting stands down for that instance rather than guess.
        def mark_escaped_bindings(root, bindings)
          return if bindings.empty?

          receivers = Set.new
          walk_prism(root) do |node|
            next unless node.is_a?(Prism::CallNode) && node.name.to_s.start_with?("with_")

            receivers << node.receiver.object_id if node.receiver
          end
          walk_prism(root) do |node|
            name = variable_read_name(node)
            next unless name && (instance = bindings[name])

            instance[:escaped] = true unless receivers.include?(node.object_id)
          end
        end

        # A read of a bound name: a local variable in the binding chunk, a
        # bare argless call in later chunks (the receiver_name duality).
        def variable_read_name(node)
          case node
          when Prism::LocalVariableReadNode then node.name.to_s
          when Prism::CallNode
            node.name.to_s if node.receiver.nil? && node.arguments.nil? && node.block.nil?
          end
        end

        # The end-of-template accounting: every non-escaped binding must
        # have called each required setter of its owner (satisfied by the
        # slot's own setter, a collection's singular, or any polymorphic
        # type - the runtime predicate, textually). A call can pass every
        # other rule truthfully and still fail on exactly this omission.
        def missing_slot_findings
          @instances.flat_map do |instance|
            next [] if instance[:escaped]

            @catalog.required_slots(instance[:owner]).filter_map do |key, hint|
              next if @catalog.satisfying_setters(instance[:owner], key).intersect?(instance[:called].to_a)

              Finding.new(rule: "missing-slot", severity: :error,
                          message: "#{instance[:label]} requires with_#{key} (#{hint})",
                          line: instance[:line])
            end
          end
        end

        # Yields every Prism node under the node, depth first.
        def walk_prism(node, &)
          return unless node

          yield node
          return unless node.respond_to?(:compact_child_nodes)

          node.compact_child_nodes.each { |child| walk_prism(child, &) }
        end

        # The block seam of a setter, both directions. A yieldless
        # setter (its lambda consumes the block as content) yields nothing -
        # a declared block param is nil at render (e.g.
        # `menu.with_item do |item|`). A required_content setter crashes
        # WITHOUT a block (Carousel with_item).
        def setter_block_findings(entry, slot_name, call, line)
          findings = []
          if (entry["yieldless"] || []).include?(slot_name) && !composed?(call) && block_param_name(call)
            findings << Finding.new(rule: "yieldless-block", severity: :error,
                                    message: "with_#{slot_name} yields nothing to its block - the param " \
                                             "will be nil; remove it and write the content directly",
                                    line: line)
          end
          if (hint = entry.dig("required_content", slot_name)) && call.block.nil?
            findings << Finding.new(rule: "missing-content-block", severity: :error,
                                    message: "with_#{slot_name} requires a content block (#{hint})",
                                    line: line)
          end
          findings
        end

        # Keywords a closed-signature setter does not accept
        # (e.g. `with_item(class:)` against
        # `|classes: nil, &block|` - an ArgumentError at render, and NOT a
        # pass-through surface, unlike component options).
        def setter_keyword_findings(entry, slot_name, call, base_line)
          allowed = entry.dig("setter_kwargs", slot_name)
          return [] unless allowed

          takes = "takes #{allowed.map { |name| "#{name}:" }.join(", ")}"
          keyword_pairs(call).filter_map do |key, _value, kw_line|
            next if allowed.include?(key)

            Finding.new(rule: "slot-keyword", severity: :error,
                        message: "with_#{slot_name} does not take #{key}: (#{takes})",
                        line: base_line + kw_line - 1, suggestion: suggest(key, allowed))
          end
        end

        # Positional args a setter does not take (e.g.
        # `with_item(:item, ...)` - a type-as-argument dispatch no
        # setter has; the type IS the setter). Arity comes from the
        # registry's introspected lambda signatures; anything unknowable
        # (splats, untracked setters) is left alone.
        def arity_findings(entry, slot_name, call, line)
          max = entry.dig("setter_args", slot_name)
          return [] unless max

          positionals = positional_arguments(call)
          return [] if positionals.nil? || positionals.size <= max

          first = positionals.first
          first_symbol = first.unescaped if first.is_a?(Prism::SymbolNode)
          sibling = first_symbol && first_symbol != slot_name &&
                    (entry["setter_args"].key?(first_symbol) || (entry["types"] || []).include?(first_symbol))
          detail = if first_symbol && (entry["types"] || []).include?(first_symbol)
                     " - the type is the setter (#{(entry["types"] || []).map { |type| "with_#{type}" }.join(" / ")})"
                   else
                     ""
                   end
          limit = max.zero? ? "keyword options only" : "at most #{max} positional argument#{"s" if max > 1}"
          [Finding.new(rule: "slot-arity", severity: :error,
                       message: "with_#{slot_name} takes #{limit}#{detail}", line: line,
                       suggestion: (sibling ? "with_#{first_symbol}" : nil))]
        end

        # nil when a splat makes the count unknowable.
        def positional_arguments(call)
          arguments = call.arguments&.arguments
          return [] unless arguments
          return nil if arguments.any?(Prism::SplatNode)

          arguments.reject do |argument|
            argument.is_a?(Prism::KeywordHashNode) || argument.is_a?(Prism::BlockArgumentNode)
          end
        end

        # A setter called with `compose: true` is the slot's other
        # contract: it yields the wiring for the caller's own control, so
        # the block param is the point, not a mistake.
        def composed?(call)
          hash = call.arguments&.arguments&.find { |argument| argument.is_a?(Prism::KeywordHashNode) }
          return false unless hash

          hash.elements.any? do |element|
            element.is_a?(Prism::AssocNode) && element.key.respond_to?(:unescaped) &&
              element.key.unescaped == "compose" && element.value.is_a?(Prism::TrueNode)
          end
        end

        # [key_string, literal_value_or_nil, line] per keyword argument.
        def keyword_pairs(call)
          hash = call.arguments&.arguments&.find { |argument| argument.is_a?(Prism::KeywordHashNode) }
          return [] unless hash

          hash.elements.filter_map do |element|
            next unless element.is_a?(Prism::AssocNode) && element.key.respond_to?(:unescaped)

            [element.key.unescaped, literal_value(element.value), element.key.location.start_line]
          end
        end

        # A call carrying **splat (or a bare hash variable) may set anything
        # statically invisible - required-option checks stand down.
        def splatted?(call)
          arguments = call.arguments&.arguments
          return false unless arguments

          arguments.any? do |argument|
            argument.is_a?(Prism::KeywordHashNode) &&
              argument.elements.any? { |element| !element.is_a?(Prism::AssocNode) }
          end
        end

        # Simple literal values only (symbols/strings, plus literal nil as
        # its own sentinel) - dynamic values are unknowable statically and
        # are left alone.
        def literal_value(node)
          return NIL_LITERAL if node.is_a?(Prism::NilNode)

          node.unescaped if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)
        end

        # The value node of one keyword on a call, for the rules that read
        # a literal literal_value leaves out (true, false, a number).
        def keyword_node(call, name)
          hash = call.arguments&.arguments&.find { |argument| argument.is_a?(Prism::KeywordHashNode) }
          pair = hash&.elements&.find do |element|
            element.is_a?(Prism::AssocNode) && element.key.respond_to?(:unescaped) && element.key.unescaped == name
          end
          pair&.value
        end

        # --- Markup rules (Stimulus wiring / the style exits) ---

        def attribute_findings(node)
          name = attribute_name(node)
          value = attribute_value(node)
          return [] unless name && value

          case name
          when "class" then class_findings(value, line_of(node))
          when "style" then style_findings(value, line_of(node))
          else
            # A value with ERB inside is not a literal: its fragments would
            # type-check as garbage, so the wiring rules leave it alone.
            dynamic_attribute?(node) ? [] : stimulus_findings(name, value, line_of(node), @element_controllers)
          end
        end

        # The identifiers an open tag declares in its data-controller
        # literal (none when the attribute is absent or dynamic).
        def element_controllers(open_tag)
          attribute = open_tag.child_nodes.compact.grep(Herb::AST::HTMLAttributeNode)
                              .find { |node| attribute_name(node) == "data-controller" }
          return [] unless attribute && !dynamic_attribute?(attribute)

          attribute_value(attribute).to_s.split
        end

        # The Stimulus wiring rules on one rendered attribute, whether it
        # was hand-written in the markup or arrives through a `data:` hash.
        def stimulus_findings(name, value, line, controllers = [])
          case name
          when "data-controller" then controller_findings(value, line)
          when "data-action" then action_findings(value, line)
          when /\Adata-[\w-]+-target\z/ then target_attribute_findings(name, value, line, controllers)
          else value_attribute_findings(name, value, line, controllers)
          end
        end

        # The registered identifier a `data-<identifier>-<rest>` attribute
        # names: one the element declares when several fit (`foo` and
        # `foo-bar` both registered), else the longest fit; nil for an
        # unregistered controller, which is not this rule's finding.
        def attribute_identifier(name, controllers)
          candidates = Stimulus::Manifest.catalog.keys.select { |id| name.start_with?("data-#{id}-") }
          candidates.find { |id| controllers.include?(id) } || candidates.max_by(&:length)
        end

        # `poetry_button(data: { action: "click->poetry--core--sheet#close" })`
        # and `card.with_footer(data: { ... })` render the same data-*
        # attributes a template could hand-write, and were the one place a
        # typo reached the browser unchecked (an editor cannot see inside a
        # helper's keywords either). Rails dasherizes every underscore in a
        # data key (`poetry__core__x_target:` and `"poetry--core--x-target":`
        # both render data-poetry--core--x-target), so the rendered name is
        # what gets checked. Dynamic values are left alone.
        def data_findings(call, base_line, helper)
          hash = hash_argument(call, "data")
          return [] unless hash

          pairs = hash_pairs(hash)
          controllers = pairs.filter_map { |key, node| literal_value(node) if key == "controller" }
                             .grep(String).flat_map(&:split)
          pairs.flat_map do |key, node|
            line = base_line + node.location.start_line - 1
            next [reserved_finding("data: { component: }", helper, line)] if key == "component"

            value = literal_value(node)
            next [] unless value.is_a?(String)

            stimulus_findings("data-#{key.tr("_", "-")}", value, line, controllers)
          end
        end

        # The finding for a caller overriding a component's identity attribute.
        def reserved_finding(spelling, helper, line)
          Finding.new(rule: "reserved-attribute", severity: :error,
                      message: "#{spelling} is #{helper}'s own identity attribute and is never overridable " \
                               "(a composed root takes identity: instead; the raw attribute raises at render " \
                               "in development)",
                      line: line)
        end

        # The findings for data-controller tokens naming no poetry controller.
        def controller_findings(value, line)
          value.split.filter_map do |identifier|
            next unless identifier.start_with?(POETRY_PREFIX)
            next if definition(identifier)

            Finding.new(rule: "unknown-controller", severity: :error,
                        message: "no poetry controller #{identifier}", line: line,
                        suggestion: suggest(identifier, Stimulus::Manifest.catalog.keys))
          end
        end

        # The findings for data-action descriptors naming an unknown controller method or event.
        def action_findings(value, line)
          # scan with a block: each descriptor is validated as it is matched
          # (without the block, every iteration would read the last match).
          value.to_enum(:scan, ACTION_TOKEN).filter_map do
            identifier = Regexp.last_match(:identifier)
            method = Regexp.last_match(:method)
            definition = definition(identifier)
            next unless definition
            next if definition["methods"].include?(method)

            Finding.new(rule: "unknown-action", severity: :error,
                        message: "#{identifier} has no action ##{method}", line: line,
                        suggestion: suggest(method, definition["methods"] - %w[connect disconnect]))
          end
        end

        # `data-<identifier>-target`, any registered controller's.
        def target_attribute_findings(name, value, line, controllers)
          identifier = attribute_identifier(name, controllers)
          return [] unless identifier && name == "data-#{identifier}-target"

          target_findings(identifier, value, line)
        end

        # The finding for a target name a controller does not declare.
        def target_findings(identifier, value, line)
          definition = definition(identifier)
          return [] unless definition
          return [] if definition["targets"].include?(value)

          [Finding.new(rule: "unknown-target", severity: :error,
                       message: "#{identifier} has no target #{value.inspect}", line: line,
                       suggestion: suggest(value, definition["targets"]))]
        end

        # --- Stimulus values (the manifest's typed value contract) ---

        # `data-<identifier>-<name>-value`: the name must be one the
        # controller declares (Stimulus dasherizes the JS name:
        # weekStart -> week-start), and a literal must parse as the
        # declared type - Stimulus reads a Number through Number() (NaN
        # for anything else), Array/Object through JSON.parse, and a
        # Boolean as anything but "false"/"0" (so a misspelt "flase" is
        # silently TRUE). The identifier is the longest manifest identifier
        # the attribute starts with; an unknown one is data-controller's
        # finding, not this rule's. Classes and outlets: no poetry
        # controller declares any, so there is nothing to check yet.
        def value_attribute_findings(name, value, line, controllers = [])
          # Any registered controller's value (a host manifest registers the
          # app's); an unregistered host controller yields no identifier.
          return [] unless name.start_with?("data-") && name.end_with?("-value")

          identifier = attribute_identifier(name, controllers)
          definition = identifier && definition(identifier)
          return [] unless definition

          # `data-foo-value` names no value: an attribute of the host's own.
          return [] if name == "data-#{identifier}-value"

          value_name = name.delete_prefix("data-#{identifier}-").delete_suffix("-value")
          declared = (definition["values"] || {}).to_h { |key, spec| [dasherize_value(key), spec] }
          spec = declared[value_name]
          unless spec
            return [Finding.new(rule: "unknown-value", severity: :error,
                                message: "#{identifier} has no value #{value_name.inspect}", line: line,
                                suggestion: suggest(value_name, declared.keys))]
          end

          value_type_findings(identifier, value_name, spec["type"], value, line)
        end

        # The finding for a value literal that cannot be its declared type.
        def value_type_findings(identifier, value_name, type, value, line)
          problem = case type
                    when "Boolean"
                      %w[true false 1 0].include?(value) ? nil : "write \"true\" or \"false\""
                    when "Number"
                      Float(value, exception: false) ? nil : "#{value.inspect} is not a number"
                    when "Array"
                      json_literal(value).is_a?(Array) ? nil : "#{value.inspect} is not a JSON array"
                    when "Object"
                      json_literal(value).is_a?(Hash) ? nil : "#{value.inspect} is not a JSON object"
                    end
          return [] unless problem

          [Finding.new(rule: "value-type", severity: :error,
                       message: "#{identifier} value #{value_name} is #{type} - #{problem}", line: line)]
        end

        # Stimulus's own attribute spelling of a JS value name.
        def dasherize_value(key)
          key.to_s.gsub(/([A-Z])/) { "-#{Regexp.last_match(1).downcase}" }
        end

        # The value parsed as JSON, or nil when it is not.
        def json_literal(value)
          JSON.parse(value)
        rescue JSON::ParserError
          nil
        end

        # A literal class string wherever it appears (a class="" attribute,
        # a class: keyword on a component, wrapper, or slot call): color
        # utilities off the tokens, and the important modifier forcing a
        # cascade the class merge already resolves.
        def class_findings(value, line)
          colors = (@mail ? [] : @catalog.raw_colors(value).uniq).map do |token|
            Finding.new(rule: "raw-color", severity: :warning,
                        message: "raw color class #{token.inspect} - use a semantic token " \
                                 "(bg-primary, text-destructive, ...) or add one to the theme", line: line,
                        suggestion: @catalog.token_for(token))
          end
          important = @catalog.important_tokens(value).uniq.map do |token|
            Finding.new(rule: "important-modifier", severity: :warning,
                        message: "#{token.inspect} forces the cascade with ! - on a component, class: wins " \
                                 "over the dictionary without it; against a rule from another element, " \
                                 "theme the surface", line: line)
          end
          colors + important
        end

        # A literal style string: a color literal here is the one exit no
        # dictionary or theme rule reaches.
        def style_findings(value, line)
          return [] if @mail

          @catalog.style_colors(value).uniq.map do |literal|
            Finding.new(rule: "raw-color", severity: :warning,
                        message: "inline style paints #{literal.inspect} - use a token (var(--primary)) " \
                                 "or a theme rule", line: line)
          end
        end

        # The passthrough keywords that are markup in disguise: a literal
        # class:/style: string lints like the attribute it becomes, and an
        # inline script is refused as the render refuses it.
        def passthrough_findings(pairs, base_line, options = [])
          pairs.flat_map do |key, value, kw_line|
            next [] unless value.is_a?(String)

            line = base_line + kw_line - 1
            case key
            when "class" then class_findings(value, line)
            when "style" then style_findings(value, line)
            else script_findings(key, value, line, options)
            end
          end
        end

        # A script written into a helper call: an inline event handler given
        # a string (onclick:), where the component declares no option of that
        # name (once:), or a javascript: address as an href, src, action or
        # formaction (HTML::Scripts). The render raises on either in
        # development and test and leaves it out in production.
        def script_findings(key, value, line, options)
          handler = HTML::Scripts.handler?(key) && !options.include?(key)
          address = HTML::Scripts::ADDRESSES.include?(key) && HTML::Scripts.address?(value)
          return [] unless handler || address

          what = handler ? "an inline script" : "a javascript: address"
          [Finding.new(rule: "inline-script", severity: :error,
                       message: "#{key}: is #{what} - wire the behaviour with a Stimulus action " \
                                "(data: { action: \"click->controller#method\" }), or pass it in " \
                                "trusted_attributes: when the script is the app's own",
                       line: line)]
        end

        # --- Upload rules (FileInput's direct uploads) ---

        # upload: :immediate with nowhere to upload to, and a direct upload
        # (either mode) in a host whose importmap does not pin
        # @rails/activestorage: the dynamic import fails one upload with a
        # message, never the module graph, but every upload.
        def upload_findings(path, call, pairs, line)
          return [] unless path == "poetry/ui/file_input"

          options = pairs.to_h { |key, value, _kw_line| [key, value] }
          immediate = options["upload"] == "immediate"
          direct = keyword_node(call, "direct_upload").is_a?(Prism::TrueNode) || options.key?("direct_upload_url")
          findings = []
          if immediate && !direct
            findings << Finding.new(rule: "upload-immediate-without-direct-upload", severity: :error,
                                    message: "poetry_file_input with upload: :immediate has no endpoint - pass " \
                                             "direct_upload: true (Rails' route) or direct_upload_url:",
                                    line: line)
          end
          if (immediate || direct) && @importmap_pins && !@importmap_pins.include?("@rails/activestorage")
            findings << Finding.new(rule: "direct-upload-unpinned", severity: :warning,
                                    message: "direct uploads load @rails/activestorage through the importmap and " \
                                             "config/importmap.rb does not pin it - add " \
                                             "pin \"@rails/activestorage\", to: \"activestorage.esm.js\" " \
                                             "(poetry:install adds it when Active Storage is in the app)",
                                    line: line)
          end
          findings
        end

        # --- Island rules (poetry-island's mounts) ---

        # An island whose module the host's importmap does not pin: the
        # dynamic import fails that one island, with the shell left in
        # place, but every time. A pin covers the specifier exactly, or as
        # the `under:` prefix of a pin_all_from.
        def island_findings(path, pairs, line)
          return [] unless path == "poetry/island/island" && @importmap_pins

          import = pairs.to_h { |key, value, _kw_line| [key, value] }["import"]
          [IslandImports.finding(import, @importmap_pins, line)].compact
        end

        # --- Motion rules (poetry-motion's effects) ---

        # A looping effect rendered without its pause control: anything
        # that moves on its own for more than five seconds needs one (WCAG
        # 2.2.2).
        def motion_findings(path, call, base_line)
          return [] unless path == "poetry/motion/marquee"

          hash = call.arguments&.arguments&.find { |argument| argument.is_a?(Prism::KeywordHashNode) }
          pausable = hash&.elements&.find do |element|
            element.is_a?(Prism::AssocNode) && element.key.respond_to?(:unescaped) &&
              element.key.unescaped == "pausable" && element.value.is_a?(Prism::FalseNode)
          end
          return [] unless pausable

          [Finding.new(rule: "motion-autoplay-pause", severity: :warning,
                       message: "#{helper_of(path)} with pausable: false loops with no pause control - " \
                                "WCAG 2.2.2 needs one for motion longer than five seconds",
                       line: base_line + pausable.location.start_line - 1)]
        end

        # A component with the popper behavior (an anchored panel) inside a
        # transforming effect's block.
        def transform_overlay_findings(node, inside = nil, into = [])
          return into unless node

          if erb?(node)
            paths = erb_call_paths(node)
            if inside && (overlay = paths.find { |path| @catalog.behaviors_of(path).include?("popper") })
              into << Finding.new(rule: "motion-overlay-in-transform", severity: :warning,
                                  message: "#{helper_of(overlay)} sits inside #{helper_of(inside)}: the tilted " \
                                           "layer becomes the containing block for its panel - move it outside",
                                  line: line_of(node))
            end
            inside ||= paths.find { |path| motion_transform?(path) } if node.respond_to?(:body)
          end
          node.child_nodes.compact.each { |child| transform_overlay_findings(child, inside, into) }
          into
        end

        # A control inside a slot that is already one. Dialog, Sheet,
        # Popover and their kin render their trigger as a Button; a
        # poetry_button (or a link, or a <button>) written inside
        # with_trigger is then a button in a button. The parser closes the
        # outer one when it meets the inner, the inner lands outside the
        # trigger, and a click on it opens nothing - a page that renders,
        # passes every other rule, and does not work. The stored eval runs
        # held 24 of them in 40 pages. Walks the template tree, since the
        # setter and what it wraps are usually in different ERB tags.
        def nested_control_findings(node, bindings, slot = nil, into = [])
          return into unless node

          if slot && (control = control_drawn_by(node))
            into << nested_control_finding(slot, control, line_of(node))
            return into
          end
          slot ||= button_slot(node, bindings) if erb?(node) && node.respond_to?(:body)
          node.child_nodes.compact.each { |child| nested_control_findings(child, bindings, slot, into) }
          into
        end

        # The same, where setter and control share one ERB tag:
        # with_trigger { poetry_button { "Open" } }.
        def inline_nested_control_findings(call, entry, instance, line)
          return [] unless entry["component"] == BUTTON_PATH && call.block && !composes?(call)

          inner = []
          collect_calls(call.block, inner)
          control = inner.map { |nested| nested.name.to_s }.find { |name| CONTROL_HELPERS.include?(name) }
          control ? [nested_control_finding(slot_label(instance, call.name.to_s), control, line)] : []
        end

        # The slot an ERB block opens, when that slot renders a Button and
        # the call does not hand the wiring to a control of the block's own.
        def button_slot(node, bindings)
          match = SETTER_BLOCK.match(node.content.value.to_s)
          instance = match && bindings[match[:receiver]]
          entry = instance && @catalog.slot_entry(instance[:owner], match[:slot])
          return nil unless entry && entry["component"] == BUTTON_PATH
          return nil if match[:rest].match?(/\bcompose:\s*true\b/)

          slot_label(instance, "with_#{match[:slot]}")
        end

        # How a finding names the slot: the helper and its setter.
        def slot_label(instance, setter) = "#{instance[:label]}'s #{setter}"

        # Whether a setter call hands its wiring to the block (compose: true).
        def composes?(call) = keyword_node(call, "compose").is_a?(Prism::TrueNode)

        # The control a template node draws: an element that is one, or an
        # ERB tag calling a helper that renders one. Nil for anything else.
        def control_drawn_by(node)
          tag = open_tag_name(node)
          return "<#{tag}>" if CONTROL_TAGS.include?(tag)
          return nil unless erb?(node)

          calls = []
          collect_calls(Prism.parse(node.content.value).value, calls)
          calls.map { |call| call.name.to_s }.find { |name| CONTROL_HELPERS.include?(name) }
        end

        # The finding for one control inside a slot that is a button.
        def nested_control_finding(slot, control, line)
          setter = slot[/with_\w+\z/]
          Finding.new(rule: "nested-control", severity: :error,
                      message: "#{slot} already renders a Button, so the #{control} inside it is a control in a " \
                               "control: the browser pulls them apart and the trigger opens nothing - give the " \
                               "label and the Button's options to #{setter} itself (#{setter}(variant: :outline) " \
                               "{ \"Open\" }), or pass compose: true and put the wiring it yields on your own control",
                      line: line)
        end

        # Whether the effect rotates or scales a layer around its content. A
        # transformed element becomes the containing block for its
        # fixed-position descendants, so a popper panel inside one is
        # positioned against the layer, not the viewport.
        def motion_transform?(path) = path == "poetry/motion/tilt_card"

        # The component paths of the helper calls in one ERB tag.
        def erb_call_paths(node)
          calls = []
          collect_calls(Prism.parse(node.content.value).value, calls)
          calls.filter_map { |call| @catalog.path_for(call.name.to_s) }
        end

        # --- WebMCP rules (the operate surface) ---

        # webmcp: on a component that declares no tools registers nothing;
        # a name outside the tool-name grammar cannot register; a name the
        # template already used collides (the browser rejects duplicates).
        def webmcp_findings(path, pairs, line)
          pair = pairs.find { |key, _value, _line| key == "webmcp" }
          return [] unless pair

          _key, value, kw_line = pair
          at = line + kw_line - 1
          findings = []
          if @catalog.tools_of(path).empty?
            findings << Finding.new(rule: "webmcp-without-tools", severity: :error,
                                    message: "#{helper_of(path)} declares no agent tools - webmcp: has nothing " \
                                             "to register", line: at)
          end
          return findings unless value.is_a?(String)

          unless WEBMCP_NAME.match?(value)
            findings << Finding.new(rule: "webmcp-name", severity: :error,
                                    message: "webmcp: #{value.inspect} is not a valid instance name " \
                                             "(snake_case, at most 64 characters)", line: at)
          end
          if (first = @webmcp_names[value])
            findings << Finding.new(rule: "webmcp-duplicate-name", severity: :warning,
                                    message: "webmcp: #{value.inspect} already names the instance on line " \
                                             "#{first} - the browser rejects duplicate tool names", line: at)
          else
            @webmcp_names[value] = at
          end
          findings + webmcp_name_budget_findings(path, value, at)
        end

        # The composed poetry.{instance}.{tool} names an agent reads
        # should stay inside Chrome's 30-character guidance.
        def webmcp_name_budget_findings(path, instance, at)
          longest = @catalog.tools_of(path).map { |tool| "poetry.#{instance}.#{tool["name"]}" }.max_by(&:length)
          return [] if longest.nil? || longest.length <= WEBMCP_NAME_BUDGET

          [Finding.new(rule: "webmcp-name-budget", severity: :warning,
                       message: "webmcp: #{instance.inspect} composes #{longest} (#{longest.length} chars) - " \
                                "agents read names best under #{WEBMCP_NAME_BUDGET}; a shorter instance name " \
                                "keeps the tool name legible", line: at)]
        end

        # poetry_webmcp_form(tool: { autosubmit: true }) must be a GET form:
        # an agent may submit a read-only lookup by itself, never a
        # mutation (the helper raises at render; this catches it first).
        def webmcp_form_findings(helper, call, line)
          return [] unless helper == "poetry_webmcp_form"

          pairs = keyword_pairs(call)
          tool = hash_argument(call, "tool")
          unless tool && hash_pairs(tool).any? { |key, value| key == "autosubmit" && value.is_a?(Prism::TrueNode) }
            return []
          end

          method = pairs.find { |key, _value, _line| key == "method" }&.then { |(_key, value, _line)| value }
          return [] if method.is_a?(String) && method.casecmp?("get")

          [Finding.new(rule: "webmcp-autosubmit", severity: :error,
                       message: "autosubmit: true needs method: :get - an agent may submit a read-only " \
                                "lookup by itself, never a mutating form", line: line)]
        end

        # <form toolautosubmit> whose method is not GET (absent = GET).
        def form_autosubmit_findings(node)
          attributes = node.child_nodes.compact.grep(Herb::AST::HTMLAttributeNode)
          names = attributes.to_h { |attribute| [attribute_name(attribute)&.downcase, attribute_value(attribute)] }
          return [] unless names.key?("toolautosubmit")

          method = names["method"]
          return [] if method.nil? || method.casecmp?("get")

          [Finding.new(rule: "webmcp-autosubmit", severity: :error,
                       message: "toolautosubmit on a #{method.upcase} form - an agent may submit a read-only " \
                                "lookup by itself, never a mutating form", line: line_of(node))]
        end

        # A click target that is not a button: an inert element carrying
        # onclick or wearing role=button. A real <button> brings focus,
        # keyboard activation, and the role for free, which is the first
        # rule of ARIA. Anchors stay out (a link is a link - the Button's
        # anchor form renders no role, and an author who adds one has
        # chosen it), and so does a Stimulus click on a bare div - a
        # backdrop or a row is a legitimate click target without a role.
        def fake_button_findings(node)
          tag = open_tag_name(node)
          attributes = node.child_nodes.compact.grep(Herb::AST::HTMLAttributeNode)
          names = attributes.to_h { |attribute| [attribute_name(attribute)&.downcase, attribute_value(attribute)] }
          tell = if names.key?("onclick") then "onclick"
                 elsif names["role"]&.casecmp?("button") then %(role="button")
                 end
          return [] unless tell

          [Finding.new(rule: "fake-button", severity: :warning,
                       message: "<#{tag}> with #{tell} acts as a button without a button's focus, keyboard " \
                                "activation, and accessible role - render a <button type=\"button\"> " \
                                "(poetry_button) instead", line: line_of(node))]
        end

        # Notes what a template says about reordering: markup that drags rows
        # (a controller named for it, a data-sortable attribute, rows marked
        # draggable), and any control that moves a row without a drag (a
        # button named for a move, or poetry_reorderable_list, whose buttons
        # come with it).
        def note_reorder(node)
          kind = node.class.name.to_s
          if kind.end_with?("HTMLOpenTagNode")
            note_reorder_tag(node)
          elsif kind.end_with?("HTMLElementNode") && node.respond_to?(:open_tag) && open_tag?(node.open_tag, "button")
            @move_controls = true if element_text(node).match?(MOVE_WORDS)
          elsif erb?(node)
            code = node.content.value.to_s
            @move_controls = true if code.match?(/\bpoetry_reorderable_list\b/) ||
                                     (code.match?(BUTTON_CALLS) && code.match?(MOVE_WORDS))
          end
        end

        # One open tag's part in the reorder rule: a drag marker, or a button
        # whose name, label or value names a move.
        def note_reorder_tag(node)
          tag = open_tag_name(node)
          attributes = node.child_nodes.compact.grep(Herb::AST::HTMLAttributeNode)
          names = attributes.to_h { |attribute| [attribute_name(attribute)&.downcase, attribute_value(attribute).to_s] }
          controller = names["data-controller"].to_s.split.find { |token| token.match?(REORDER_CONTROLLER) }
          marker = if controller then %(data-controller="#{controller}")
                   elsif names.keys.compact.any? { |name| name.start_with?("data-sortable") } then "data-sortable"
                   elsif names["draggable"] == "true" && %w[li tr].include?(tag) then %(<#{tag} draggable="true">)
                   end
          @reorder_markers << [line_of(node), marker] if marker
          return unless tag == "button" || (tag == "input" && %w[submit button].include?(names["type"].to_s.downcase))

          @move_controls = true if names.values_at("aria-label", "title", "value", "name").join(" ").match?(MOVE_WORDS)
        end

        # The text inside an element, literal and in ERB.
        def element_text(node)
          texts = []
          walk(node) do |child|
            texts << child.content.to_s if child.class.name.to_s.end_with?("HTMLTextNode")
            texts << child.content.value.to_s if erb?(child)
          end
          texts.join(" ")
        end

        # Rows a template reorders only by dragging: a keyboard, a switch and
        # a row that belongs on another page cannot move one (WCAG 2.5.7).
        # One finding, on the first marker, when nothing else moves a row.
        def drag_only_findings
          return [] if @reorder_markers.empty? || @move_controls

          line, marker = @reorder_markers.first
          [Finding.new(rule: "drag-only-reorder", severity: :warning,
                       message: "rows reordered only by dragging (#{marker}): a keyboard, a switch and a row on " \
                                "another page have no way to move one (WCAG 2.5.7) - render " \
                                "poetry_reorderable_list, whose move buttons work with no JavaScript, or give each " \
                                "row buttons that move it",
                       line: line)]
        end

        # The lowercase tag name of an open tag, nil for any other node.
        def open_tag_name(node)
          return unless node.class.name.to_s.end_with?("HTMLOpenTagNode") && node.respond_to?(:tag_name) &&
                        node.tag_name.respond_to?(:value)

          node.tag_name.value.to_s.downcase
        end

        # Whether the Herb node opens the named element.
        def open_tag?(node, name) = open_tag_name(node) == name.downcase

        # The Prism::HashNode passed as a keyword argument, or nil.
        def hash_argument(call, key)
          hash = call.arguments&.arguments&.find { |argument| argument.is_a?(Prism::KeywordHashNode) }
          pair = hash&.elements&.find do |element|
            element.is_a?(Prism::AssocNode) && element.key.respond_to?(:unescaped) && element.key.unescaped == key
          end
          pair&.value if pair&.value.is_a?(Prism::HashNode)
        end

        # [key, value node] pairs of a literal hash.
        def hash_pairs(hash)
          hash.elements.filter_map do |element|
            next unless element.is_a?(Prism::AssocNode) && element.key.respond_to?(:unescaped)

            [element.key.unescaped, element.value]
          end
        end

        # --- shared ---

        def definition(identifier)
          Stimulus::Manifest.definition(identifier)
        rescue StandardError
          nil # unknown poetry controller is reported by controller_findings
        end

        # The closest dictionary entry to the input, or nil.
        def suggest(input, dictionary)
          require "did_you_mean"
          DidYouMean::SpellChecker.new(dictionary: dictionary.map(&:to_s)).correct(input.to_s).first
        end

        # The helper for a registry path, or the path itself.
        def helper_of(path) = @catalog.helper_for(path) || path
        # A Herb node's starting line.
        def line_of(node) = node.location.start.line

        # A Herb attribute's literal name, or nil when it is dynamic.
        def attribute_name(node)
          name_node = node.name
          return unless name_node

          # An attribute named by ERB has no literal name; nothing to read.
          first = Array(name_node.child_nodes).compact.first
          first.content if first.is_a?(Herb::AST::LiteralNode)
        end

        # Whether the attribute's value carries ERB (its literal fragments
        # alone do not describe it).
        def dynamic_attribute?(node)
          value = node.value
          return false unless value

          value.child_nodes.compact.any? { |chunk| !chunk.is_a?(Herb::AST::LiteralNode) }
        end

        # A Herb attribute's literal value chunks joined, with the ERB chunks noted.
        def attribute_value(node)
          value = node.value
          return unless value

          literals = value.child_nodes.compact.filter_map do |chunk|
            chunk.content if chunk.is_a?(Herb::AST::LiteralNode)
          end
          joined = literals.join(" ").strip
          joined.empty? ? nil : joined
        end

        # Yields every Herb node under the node, depth first.
        def walk(node, &)
          return unless node

          yield node
          node.child_nodes.compact.each { |child| walk(child, &) } if node.respond_to?(:child_nodes)
        end
      end

      # The declaration tier (the FLASH_ICONS pattern): icon names
      # that live in app RUBY - `icon:`-keyed hash pairs and ICON-named
      # constants - and reach the renderer through a lookup the ERB tier can
      # never see (`poetry_icon name: ICONS[status]`). Prism-walks .rb files
      # for icon-shaped literals in those declaration positions and validates
      # them against the active set. Warning severity: a key named `icon` is
      # strong-but-not-certain evidence. Skipped entirely when the catalog
      # carries no set names (membership IS the question), and on files that
      # don't parse (broken Ruby is not this tier's finding). Prism ships
      # with Ruby - no new dependency, same optional-parse posture as herb.
      #
      # @api private
      class IconDeclarations
        # `icon:`, `menu_icon:`, `icons:`, `status_icons:` - but NOT
        # `icon_position:` (an enum, not a name; the FP that loose /icon/
        # matching would create).
        ICON_KEY = /\A[a-z0-9_]*icons?\z/
        # ICON underscore-bounded on both sides: FLASH_ICONS, ICON_NAMES,
        # ICON - but not LEXICON or ICONOGRAPHY.
        ICON_CONSTANT = /(?:\A|_)ICONS?(?:_|\z)/
        # A literal that could be an icon name. Excludes CSS class strings
        # (spaces, slashes), paths, and interpolation.
        NAME_SHAPED = /\A[a-z][a-z0-9_-]*\z/

        # An icon-declaration linter over the catalog.
        def initialize(catalog)
          @catalog = catalog
        end

        # Lint one Ruby source string. Returns [Finding].
        def lint(source)
          names = @catalog.icon_names
          return [] if names.nil?

          require "prism"
          result = Prism.parse(source)
          return [] unless result.success?

          findings = []
          walk(result.value, findings, names, Set.new)
          findings
        end

        private

        # Harvests icon-shaped literals from icon keys and constants under the node, recursing.
        def walk(node, findings, names, seen)
          case node
          when Prism::AssocNode
            key = node.key
            if key.is_a?(Prism::SymbolNode) && key.unescaped.match?(ICON_KEY)
              harvest(node.value, key.unescaped, findings, names, seen)
            end
          when Prism::ConstantWriteNode
            harvest(node.value, node.name.to_s, findings, names, seen) if node.name.to_s.match?(ICON_CONSTANT)
          when Prism::CallNode
            # A style's variant axis names its values: in `variant :size,
            # { icon: "size-9" }` the icon: key is a size and the value a
            # class string, so nothing under the call is an icon name.
            return if node.name == :variant && node.receiver.nil?
          end
          node.child_nodes.compact.each { |child| walk(child, findings, names, seen) }
        end

        # Collects icon-name candidates from a declaration value: a bare
        # literal, an array of literals, or a hash's VALUES ({ success:
        # :circle-check } - the keys are the app's domain, not icon names).
        # `.freeze` and parentheses are peeled so frozen constant maps still
        # harvest.
        def harvest(value_node, owner, findings, names, seen)
          value_node = unwrap(value_node)
          case value_node
          when Prism::SymbolNode, Prism::StringNode
            check(value_node, owner, findings, names, seen)
          when Prism::ArrayNode
            value_node.elements.each { |element| harvest(element, owner, findings, names, seen) }
          when Prism::HashNode
            value_node.elements.grep(Prism::AssocNode).each { |assoc| harvest(assoc.value, owner, findings, names, seen) }
          end
        end

        # The value node behind a freeze call or single-statement parentheses.
        def unwrap(value_node)
          while value_node.is_a?(Prism::CallNode) && value_node.name == :freeze && value_node.receiver &&
                (value_node.arguments.nil? || value_node.arguments.arguments.empty?)
            value_node = value_node.receiver
          end
          value_node = value_node.body.first if value_node.is_a?(Prism::ParenthesesNode) &&
                                                value_node.body.is_a?(Prism::StatementsNode) &&
                                                value_node.body.body.size == 1
          value_node
        end

        # The finding for one icon-shaped literal that is not in the set, once per line and name.
        def check(literal, owner, findings, names, seen)
          raw = literal.unescaped
          return unless raw.is_a?(String) && raw.match?(NAME_SHAPED)

          line = literal.location.start_line
          return unless seen.add?([line, raw])

          kebab = raw.tr("_", "-")
          if names.include?(kebab)
            return if raw == kebab

            findings << Finding.new(rule: "icon-declaration", severity: :warning,
                                    message: "#{owner}: #{raw.inspect} is written snake_case - " \
                                             "icon names are kebab-case (#{kebab.to_sym.inspect} " \
                                             "is what renders)",
                                    line: line, suggestion: kebab)
          elsif (current = @catalog.icon_aliases_for[kebab])
            findings << Finding.new(rule: "renamed-icon", severity: :warning,
                                    message: "#{owner}: #{raw.inspect} was renamed #{current.to_sym.inspect} " \
                                             "upstream; the old name still renders through an alias",
                                    line: line, suggestion: current, subject: raw)
          else
            suggestion = Icons.suggest(kebab, names)
            advice = suggestion ? "" : @catalog.icon_advice(kebab)
            findings << Finding.new(rule: "icon-declaration", severity: :warning,
                                    message: "#{owner}: #{raw.inspect} looks like an icon name " \
                                             "but is not in the icon set#{advice}",
                                    line: line, suggestion: suggestion, subject: raw)
          end
        end
      end

      # A host naming one of the family's `@api private` namespaces (the
      # catalog's internals, from the registries): the constant works today
      # and may change without notice, so the finding is a warning, one per
      # reference. Prism-walks constant paths; a path is matched as written,
      # exactly or under an internal namespace, so no boot and no type
      # inference is needed.
      #
      # @api private
      class InternalConstants
        # Holds the catalog whose internals the paths are matched against.
        def initialize(catalog)
          @catalog = catalog
        end

        # Lint one Ruby source string. Returns [Finding].
        #
        # @param source [String] Ruby source
        # @param base_line [Integer] the line the source starts on in its file
        def lint(source, base_line: 1)
          return [] if @catalog.internals.empty?

          require "prism"
          result = Prism.parse(source)
          return [] unless result.success?

          findings = []
          walk(result.value, findings, base_line - 1)
          findings
        end

        private

        # Judges each constant path once and descends into everything else.
        def walk(node, findings, offset)
          if node.is_a?(Prism::ConstantPathNode)
            path = written_path(node)
            return unless path # a dynamic segment: nothing to name

            if @catalog.internal?(path)
              findings << Finding.new(rule: "internal-constant", severity: :warning,
                                      message: "#{path} is internal to Poetry (@api private) and may change " \
                                               "without notice - reach it through the documented surface",
                                      line: node.location.start_line + offset)
            end
            return # the parent path is a prefix of this one, already judged
          end
          node.compact_child_nodes.each { |child| walk(child, findings, offset) }
        end

        # The constant path as written, or nil when a segment is dynamic.
        def written_path(node)
          node.full_name
        rescue Prism::ConstantPathNode::DynamicPartsInConstantPathError,
               Prism::ConstantPathNode::MissingNodesInConstantPathError
          nil
        end
      end

      # The island-import-unpinned rule for an island built directly,
      # Poetry::Island::Island::Component.new(import: ...), in a
      # component's Ruby or in a template; the Linter reads the
      # poetry_island helper's calls (island_findings). The import is read
      # as the helper's is, a literal string, or a constant the same source
      # assigns a literal string (`MODULE = "community/islands/weather"`).
      #
      # @api private
      class IslandImports
        # The island component's class, as a source names it (a leading ::
        # is dropped before the comparison).
        COMPONENT = "Poetry::Island::Island::Component"

        # The finding for one island's import, or nil: a literal import the
        # pins cover, exactly or as the `under:` prefix of a pin_all_from,
        # and one that is not a literal string say nothing.
        #
        # @param import [Object] the import as read, a String when static
        # @param pins [Array<String>] the host's importmap pins
        # @param line [Integer, nil] the line of the island
        # @return [Finding, nil]
        def self.finding(import, pins, line)
          return unless import.is_a?(String) && !import.empty?
          return if pins.any? { |pin| import == pin || import.start_with?("#{pin}/") }

          Finding.new(rule: "island-import-unpinned", severity: :warning,
                      message: "poetry_island loads #{import.inspect} through the importmap and " \
                               "config/importmap.rb does not pin it - add pin \"#{import}\", to: ..., or " \
                               "pin_all_from its directory under: its prefix (poetry:install pins " \
                               "app/javascript/islands as islands)",
                      line: line)
        end

        # Lint one Ruby source string; nil pins (no importmap) find nothing.
        #
        # @param source [String] Ruby source
        # @param importmap_pins [Array<String>, nil] the host's importmap pins
        # @return [Array<Finding>]
        def lint(source, importmap_pins:)
          require "prism"
          findings_in(Prism.parse(source).value, importmap_pins, 1)
        end

        # The findings for the islands a parsed tree builds directly.
        #
        # @param tree [Prism::Node] the parsed source
        # @param pins [Array<String>, nil] the host's importmap pins
        # @param base_line [Integer] the line the source starts on in its file
        # @return [Array<Finding>]
        def findings_in(tree, pins, base_line)
          return [] unless pins

          strings = assigned_strings(tree)
          islands(tree).filter_map do |call|
            self.class.finding(import_of(call, strings), pins, base_line + call.start_line - 1)
          end
        end

        private

        # Every Component.new call under a node.
        def islands(node, into = [])
          into << node if node.is_a?(Prism::CallNode) && node.name == :new && island?(node.receiver)
          node.compact_child_nodes.each { |child| islands(child, into) }
          into
        end

        # Whether a receiver names the island component.
        def island?(receiver)
          receiver.is_a?(Prism::ConstantPathNode) && receiver.slice.delete_prefix("::") == COMPONENT
        end

        # The import: keyword's value, a literal string or a constant the
        # source assigns one; nil for anything else.
        def import_of(call, strings)
          value = import_value(call)
          return value.unescaped if value.is_a?(Prism::StringNode)

          strings[value.name] if value.is_a?(Prism::ConstantReadNode)
        end

        # The node given as import:, or nil. A call's keywords are its last
        # argument; a **splat among them is passed over.
        def import_value(call)
          return unless call.arguments

          keywords = call.arguments.arguments.last
          return unless keywords.is_a?(Prism::KeywordHashNode)

          pair = keywords.elements.find do |element|
            element.is_a?(Prism::AssocNode) && element.key.is_a?(Prism::SymbolNode) && element.key.unescaped == "import"
          end
          pair&.value
        end

        # The constants the source assigns a literal string, by name.
        def assigned_strings(node, into = {})
          if node.is_a?(Prism::ConstantWriteNode) && node.value.is_a?(Prism::StringNode)
            into[node.name] = node.value.unescaped
          end
          node.compact_child_nodes.each { |child| assigned_strings(child, into) }
          into
        end
      end

      # Reads files, lints each, attaches the file to every finding. Ruby
      # files go through the declaration tiers; everything else is ERB.
      #
      # @api private
      class Runner
        # A runner over the catalog's linters.
        #
        # @param catalog [Catalog] the component catalog to validate against
        # @param compile [Compile, nil] the compile tier, which a host's
        #   check hands over and a gem's own leaves to its compile gate
        # @param renderable [RenderableReaders] the renderable rule for
        #   component classes, an error where the host's Rails renders every
        #   view through the renderer
        def initialize(catalog, compile: nil, renderable: RenderableReaders.new)
          @linter = Linter.new(catalog)
          @declarations = IconDeclarations.new(catalog)
          @internals = InternalConstants.new(catalog)
          @island_imports = IslandImports.new
          @stable_identity = StableIdentity.new(catalog)
          @tag_helpers = TagHelpers.new
          @compile = compile
          @renderable = renderable
        end

        # The ActiveSupport::Notifications event a run is reported as, for
        # a host that wants to know how often its templates are checked and
        # what the check finds: the payload carries files, errors and
        # warnings as counts.
        EVENT = "check.poetry"

        # Every finding across the paths, each stamped with its file. The
        # run is one {EVENT}.
        # @param paths [Array<String>] the files to lint
        # @param root [String, Pathname, nil] the app root the paths sit
        #   under, so a template is read as a mailer's by its path inside
        #   the app, never by a folder above it
        # @param calls [Array<Call>, nil] a sink the helper calls of every
        #   template are appended to, each stamped with its file
        def run(paths, root: nil, calls: nil)
          ActiveSupport::Notifications.instrument(EVENT, files: paths.size) do |payload|
            findings = paths.flat_map do |path|
              before = calls&.size || 0
              found = run_one(path, root, calls)
              calls&.drop(before)&.each { |call| call.file = path }
              found.each { |finding| finding.file = path }
            end
            payload[:errors] = findings.count { |finding| finding.severity == :error }
            payload[:warnings] = findings.size - payload[:errors]
            findings
          end
        end

        # What a template's own Ruby says that no helper call does. The
        # template is compiled to Ruby as Rails compiles it (so `<%= helper
        # do %>` blocks parse), on the template's own lines, and read twice:
        # for the icon names it declares in its data (`icon: :github` in a
        # list a loop renders from), as a Ruby file's declarations are, and
        # for Ruby that cannot compile inside a template's method (a
        # constant assigned in a scriptlet), which fails every render. A
        # name a helper call already answered for on that line is left to
        # it, and a template the parser already refused is not read again.
        def template_ruby(source, findings)
          ruby = compiled(source)
          return [] unless ruby

          answered = findings.filter_map { |finding| [finding.line, finding.subject.to_s] if finding.subject }
          declared = @declarations.lint(ruby).reject do |finding|
            answered.include?([finding.line, finding.subject.to_s])
          end
          refused = findings.any? { |finding| finding.rule == "parse-error" }
          declared + (refused ? [] : uncompilable(ruby))
        rescue StandardError
          []
        end

        # The template as the Ruby Rails compiles it to, or nil where Action
        # View cannot load.
        def compiled(source)
          engine = Runner.template_engine or return nil

          engine.new(source).src
        end

        # Action View's ERB compiler, loaded the first time a template is
        # read. A standalone process (poetry/core/standalone) has not
        # loaded Action View, and this tier is the one part of the check
        # that needs it: left to whoever happened to load it, the tier
        # would be on in an app and silently off from the command line.
        #
        # @return [Class, nil] the compiler, or nil where Action View cannot load
        def self.template_engine
          return @template_engine if defined?(@template_engine)

          @template_engine = begin
            require "action_view"
            ::ActionView::Template::Handlers::ERB::Erubi
          rescue LoadError, NameError
            nil
          end
        end

        # Ruby that parses on its own and not as the body of the method a
        # template becomes.
        def uncompilable(ruby)
          require "prism"
          Prism.parse("def __template\n#{ruby}\nend").errors.first(3).map do |error|
            Finding.new(rule: "parse-error", severity: :error, line: error.location.start_line - 1,
                        message: "#{error.message} - this Ruby cannot run inside a template, so the page never renders")
          end
        end

        # The host's importmap pins plus the bundled gems' (their engines
        # add their pins at boot), read once per root (nil without a root
        # or an importmap, so the pin rules stand down).
        def importmap_pins(root)
          return nil unless root

          @importmap_pins ||= {}
          @importmap_pins.fetch(root.to_s) do
            @importmap_pins[root.to_s] = Check.importmap_pins(root, engine_roots: engine_roots)
          end
        end

        # The bundled gems' roots, or none outside a bundle.
        def engine_roots
          Registry.gem_roots(registry: false)
        rescue StandardError
          []
        end

        # One file's findings; a file that cannot be read or decoded is one
        # warning naming it, never the end of the sweep.
        def run_one(path, root, calls = nil)
          source = File.read(path, encoding: "UTF-8")
          unless source.valid_encoding?
            return [Finding.new(rule: "unreadable", severity: :warning,
                                message: "not valid UTF-8 - skipped (re-encode the file to lint it)")]
          end
          if path.end_with?(".rb")
            return @declarations.lint(source) + @internals.lint(source) + @renderable.lint(source) +
                   @island_imports.lint(source, importmap_pins: importmap_pins(root))
          end

          findings = @linter.lint(source, mail: Check.mail_template?(path, root: root),
                                          importmap_pins: importmap_pins(root), calls: calls)
          # The StableId heuristics ride every ERB pass (warnings only -
          # they never flip the exit code); the element rule rides a
          # component's template, and so does the compile tier when the
          # runner was handed one.
          findings += template_ruby(source, findings)
          findings += @stable_identity.lint(source)
          findings += @tag_helpers.lint(source) if Check.component_template?(path)
          findings += @compile.lint(source, filename: path) if @compile && Compile.html_template?(path)
          findings
        rescue SystemCallError, IOError, ArgumentError, Encoding::CompatibilityError => e
          [Finding.new(rule: "unreadable", severity: :warning, message: "#{e.class}: #{e.message} - skipped")]
        end

        private :run_one
      end

      # A mailer template by Rails convention: a view under a `*_mailer/`
      # directory, or the mailer layout. Email is the one surface with no
      # stylesheet and no tokens, so the raw-color rule and the design tier
      # leave these alone.
      MAIL_TEMPLATE = %r{(?:\A|/)(?:[a-z0-9_]+_mailer|layouts/mailer|devise/mailer)(?:/|\.)}

      # A component's template by convention: an ERB file under
      # `app/components/`, where a sidecar template lives.
      COMPONENT_TEMPLATE = %r{(?:\A|/)app/components/.+\.erb\z}

      module_function

      # Whether a template path is a component's template by convention:
      # an ERB file under `app/components/`.
      #
      # @param path [String]
      # @return [Boolean]
      def component_template?(path)
        COMPONENT_TEMPLATE.match?(path.to_s)
      end

      # Whether a template path is a mailer template by convention: a view
      # under a `*_mailer/` directory (Devise's `devise/mailer/` included)
      # or the mailer layout. With a root, only the path inside it counts,
      # so an app checked out under a folder called `acme_mailer` keeps its
      # pages.
      #
      # @param path [String]
      # @param root [String, Pathname, nil] the app root
      # @return [Boolean]
      def mail_template?(path, root: nil)
        path = path.to_s
        if root
          prefix = "#{Pathname.new(root)}/"
          path = path.delete_prefix(prefix) if path.start_with?(prefix)
        end
        MAIL_TEMPLATE.match?(path)
      end

      # Lint file paths against a registry root.
      #
      # @param paths [Array<String>, String] template/Ruby file paths to lint
      # @param registry_root [String] the gem root holding the committed registry
      # @return [Array<Finding>]
      def run(paths:, registry_root:)
        Runner.new(Catalog.from_registry(registry_root)).run(Array(paths))
      end

      # Lint a single source string (no file).
      #
      # @param source [String] the ERB template source
      # @param catalog [Catalog] the component catalog to validate against
      # @param mail [Boolean] a mailer template (the raw-color rule stays quiet)
      # @return [Array<Finding>]
      # @param importmap_pins [Array<String>, nil] the host's importmap pins
      #   (Check.importmap_pins); nil skips the rules that read them
      def lint(source, catalog:, mail: false, importmap_pins: nil)
        Linter.new(catalog).lint(source, mail: mail, importmap_pins: importmap_pins)
      end

      # The names a host's config/importmap.rb pins (`pin "name"` and the
      # `under:` of a pin_all_from), plus those of the engines' importmaps
      # handed in (a bundled poetry gem adds its own pins at boot), or nil
      # when the host has none.
      #
      # @param root [String, Pathname] the app root
      # @param engine_roots [Array<String, Pathname>] gem roots whose config/importmap.rb joins the host's
      # @return [Array<String>, nil]
      def importmap_pins(root, engine_roots: [])
        path = Pathname.new(root).join("config/importmap.rb")
        return nil unless path.file?

        engines = engine_roots.map { |engine| Pathname.new(engine).join("config/importmap.rb") }.select(&:file?)
        ([path] + engines).flat_map { |file| pins_in(file.read) }.uniq
      end

      # The pin names in one importmap's source: `pin "name"` and the
      # `under:` of a pin_all_from, which often wraps onto the next line
      # (the tempered scan reads on until it, never into the next pin). An
      # interpolated name is unknowable here and dropped.
      #
      # @param source [String] the importmap's Ruby
      # @return [Array<String>]
      def pins_in(source)
        names = source.scan(/^\s*pin\s+["']([^"']+)["']/).flatten +
                source.scan(/^\s*pin_all_from\b(?:(?!\n\s*pin\b).)*?under:\s*["']([^"']+)["']/m).flatten
        names.reject { |name| name.include?("\#{") }
      end

      # The findings as pretty JSON.
      def to_json(findings)
        JSON.pretty_generate(findings.map(&:to_h))
      end

      # The findings as text, one per line, with the error and warning
      # counts. A warning marked known (see Since) is counted and not
      # listed, so a run set against a revision still says what it left out.
      #
      # @param findings [Array<Finding>]
      # @param since [String, nil] the revision the known warnings were found at, for the count's words
      # @return [String]
      def to_text(findings, since: nil)
        known, listed = findings.partition(&:known)
        already = unless known.empty?
                    "#{known.size} warning(s) were already there at #{since || "the earlier revision"} " \
                      "and are not listed"
                  end
        return ["poetry check: no issues found", already].compact.join(" - ") if listed.empty?

        errors = listed.count { |finding| finding.severity == :error }
        warnings = listed.length - errors
        (listed.map(&:to_s) + ["", "#{errors} error(s), #{warnings} warning(s)", already].compact).join("\n")
      end
    end
  end
end
