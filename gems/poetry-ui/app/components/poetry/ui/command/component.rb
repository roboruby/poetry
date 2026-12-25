# frozen_string_literal: true

module Poetry
  module Ui
    # Command family: the filterable command palette and its dialog form.
    module Command
      # The engine pieces below (ItemSet, Helpers, Item, Group) build the
      # palette's anatomy; Combobox reuses the same markup contract.

      # The server-side item registry: every rendered item (DOM order)
      # lands here so option ids are server-stable ("#{id}-item-<n>" - the
      # aria-activedescendant contract) and the initial highlight (the
      # value: option, else the first enabled item where the palette seats
      # one at rest) is decided in render order before the input derives
      # its activedescendant. Duplicate or blank values raise at render.
      #
      # @api private
      class ItemSet
        # The id of the highlighted item and the number registered.
        attr_reader :highlighted_id, :count

        # An empty item set under a base id, highlighting the given value,
        # or with none given the first enabled item when seat_first says so.
        def initialize(base_id:, seat_first:, highlight_value: nil)
          @base_id = base_id
          @seat_first = seat_first
          @highlight_value = highlight_value.presence
          @seen = Set.new
          @count = 0
          @highlighted_id = nil
        end

        # Registers one item; returns [item_id, highlighted].
        def register(value:, disabled: false)
          key = value.to_s
          raise ArgumentError, "Command item requires a non-blank value:" if key.blank?
          unless @seen.add?(key)
            raise ArgumentError, "duplicate Command item value #{key.inspect} - item values must be " \
                                 "unique within their command"
          end

          item_id = "#{@base_id}-item-#{@count}"
          @count += 1
          highlighted = highlight?(key, disabled)
          @highlighted_id = item_id if highlighted
          [item_id, highlighted]
        end

        private

        # value: given -> only that item (unless disabled; the controller's
        # connect-seat falls back client-side); no value -> first enabled,
        # or none in a palette that seats no highlight at rest.
        def highlight?(value, disabled)
          return false if @highlighted_id || disabled

          @highlight_value ? value == @highlight_value : @seat_first
        end
      end

      # Shared part builders for the item union - mixed into the root
      # Component and the nested Group so both levels render the same
      # anatomy through the same Builder. Hosts must expose #item_set.
      #
      # @api private
      module Helpers
        private

        # Hosts must also expose #item_wiring (the root Component computes
        # it from its :item declaration; Group receives it at construction)
        # so every item renders the same declared wiring.
        def item_component(**)
          Item.new(item_set: item_set, item_wiring: item_wiring, **)
        end

        # role=separator, server-rendered VISIBLE - the controller hides
        # every separator whenever the query is non-empty (a filtered
        # list has no stable sections).
        def separator_part(**options)
          attrs = {
            # Decorative inside role=listbox (only option/group children
            # are valid - axe aria-required-children, the Select precedent).
            "data-slot" => "command-separator", "aria-hidden" => "true",
            "class" => Style.css(:separator, class: options.delete(:class))
          }
          content_tag(:div, nil, attrs.merge(options))
        end
      end

      # One role=option div (APG editable combobox, activedescendant
      # flavor). A part component ON PURPOSE (not an eager lambda):
      # rendering happens in DOM order, so the shared ItemSet assigns
      # server-stable ids and the initial highlight in exactly the order
      # the controller's collection walks. NO tabindex (options are never
      # DOM-focused - the activedescendant design) and NO aria-selected
      # (reserved for committed values - a bare palette has none; the
      # highlight is data-highlighted + the input's activedescendant).
      #
      # @api private
      class Item < Poetry::Core::Component
        internal_component!
        include Helpers

        # The shared item set and the item wiring.
        attr_reader :item_set, :item_wiring

        # An item with its value, disabled state, keywords and filter value.
        # Its own options are named here, so only what is left reaches the
        # element as attributes.
        def initialize(item_set:, value:, item_wiring: {}, disabled: false, keywords: nil, filter_value: nil,
                       always_render: false, shortcut: nil, **options)
          super(options)
          @item_set = item_set
          @item_wiring = item_wiring
          @value = value.to_s
          @disabled = disabled
          @keywords = Array(keywords)
          @filter_value = filter_value
          @always_render = always_render
          @shortcut = shortcut
        end

        # Renders the option, registered in the set, with its wiring and highlighted state.
        def call
          item_id, highlighted = item_set.register(value: @value, disabled: @disabled)
          given = html_attributes
          attrs = {
            "id" => item_id, "data-slot" => "command-item", "role" => "option",
            "data-poetry-collection-item" => "", "data-value" => @value,
            "class" => Style.css(:item, class: given.delete(:class))
          }.merge(@item_wiring)
          attrs["data-highlighted"] = "" if highlighted
          if @disabled
            attrs["aria-disabled"] = "true"
            attrs["data-disabled"] = ""
          end
          attrs["data-keywords"] = @keywords.join(" ") if @keywords.any?
          attrs["data-filter-value"] = @filter_value
          attrs["data-always-render"] = "" if @always_render
          content_tag(:div, Poetry::Core::HTML::Attributes.merged(attrs, given)) do
            safe_join([label_part, shortcut_part].compact)
          end
        end

        private

        # The item's LABEL - the filter/typematch text source (shortcuts
        # excluded; icons contribute no textContent; icon-rich content
        # overrides via filter_value:/keywords:).
        def label_part
          content_tag(:span, content, "data-slot" => "command-item-text",
                                      "class" => Style.css(:item_text))
        end

        # Presentational only - Command never binds the hinted key (the
        # host recipe does); excluded from the filter text.
        def shortcut_part
          return if @shortcut.blank?

          content_tag(:span, @shortcut, "data-slot" => "command-shortcut",
                                        "class" => Style.css(:shortcut))
        end
      end

      # role=group labelled by its heading part (aria-labelledby wired) -
      # the same item union one level down, registering its items into the
      # PARENT's item set so ids and the initial highlight stay in DOM
      # order. Kept internal ON PURPOSE: nested parts are anatomy, not
      # registered components.
      #
      # @api private
      class Group < Poetry::Core::Component
        internal_component!
        include Helpers

        # The shared item set and the item wiring.
        attr_reader :item_set, :item_wiring

        renders_many :items,
                     doc: "The group's members: with_item actions and with_separator dividers, interleaved in " \
                          "declaration order.",
                     types: {
                       item: { renders: ->(**options) { item_component(**options) }, as: :item },
                       separator: { renders: ->(**options) { separator_part(**options) }, as: :separator }
                     }

        # A group with its heading; raises without one.
        def initialize(item_set:, heading:, item_wiring: {}, always_render: false, **extra_attributes)
          raise ArgumentError, "Command group requires heading: (the group's accessible name)" if heading.blank?

          super(extra_attributes)
          @item_set = item_set
          @item_wiring = item_wiring
          @heading_text = heading
          @always_render = always_render
        end

        # Raises when the group has no items.
        def before_render
          raise ArgumentError, "Command group requires at least one item" unless items?
        end

        # Renders the group with its heading and items.
        def call
          given = html_attributes
          attrs = {
            "data-slot" => "command-group", "role" => "group", "aria-labelledby" => heading_id,
            "class" => Style.css(:group, class: given.delete(:class))
          }
          attrs["data-always-render"] = "" if @always_render
          content_tag(:div, Poetry::Core::HTML::Attributes.merged(attrs, given)) do
            safe_join([heading_part, *items])
          end
        end

        private

        # The stable id the heading id derives from.
        def group_id
          @group_id ||= poetry_instance_id("poetry-command-group")
        end

        # The heading's id.
        def heading_id
          "#{group_id}-heading"
        end

        # A styled heading, no ARIA role - the group points at it via
        # aria-labelledby, and aria-hidden keeps the text from being read a
        # second time as a stray child of the listbox.
        def heading_part
          content_tag(:div, @heading_text, "data-slot" => "command-group-heading", "id" => heading_id,
                                           "aria-hidden" => "true", "class" => Style.css(:heading))
        end
      end

      # A command palette: an always-visible search input over a listbox
      # of actions, filtered client-side as you type. Real focus stays
      # pinned to the input for the whole session; the highlighted option
      # carries data-highlighted and its server-stable id in the input's
      # aria-activedescendant, and options never take focus themselves.
      #
      # The filter is deterministic substring matching with ranked bands,
      # and HIDE-ONLY: the server renders ALL items and the controller
      # hides non-matches, never reordering the DOM. Activating an item
      # fires a cancelable poetry:command:select event - the host (or
      # Combobox, which wraps this engine) owns the consequences.
      # filter: false leaves filtering to the server (the Turbo-frame
      # async recipe).
      #
      # Where the highlight goes by itself is auto_highlight: - :always
      # (the first enabled item at rest, the best match after each
      # keystroke), :typing (none at rest) or :never (it moves only by an
      # arrow key, the pointer or value:). highlight_on_hover: false keeps
      # the pointer from moving it.
      #
      # @example
      #   render Poetry::Ui::Command::Component.new("aria-label": "Command menu") do |command|
      #     command.with_item(value: "new-file") { "New file" }
      #     command.with_item(value: "search") { "Search" }
      #   end
      class Component < Poetry::Core::Component
        include Helpers

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Use poetry_command - never hand-roll a filterable listbox with an input + a list and ad-hoc JS.",
          "Command items DO things; they carry no form value. Picking a value for a form is Combobox " \
          "(which wraps this) - never bind a hidden input to a bare Command.",
          "Every item needs a unique value: (ArgumentError) and gets a server id - never strip item ids " \
          "(aria-activedescendant depends on them).",
          "Never put tabindex or focus on options; never write aria-selected in a bare Command - " \
          "highlight is data-highlighted + activedescendant only.",
          "Filtering is hide-only: never reorder, remove, or re-append items to 'sort' results - " \
          "DOM order is the contract.",
          "The poetry:command:select event is the ONLY activation surface - act in a listener (or item " \
          "data-action); don't patch the controller to navigate.",
          "Long/async data: filter: false + a Turbo frame (the recipe) - don't render 5,000 items and hope.",
          "Icon-rich labels: set filter_value:/keywords: rather than stuffing hidden text into items.",
          "The highlight is the palette's to place by default. auto_highlight: :typing leaves no item " \
          "highlighted until a query is typed; :never leaves it to the arrow keys, the pointer and value:. " \
          "highlight_on_hover: false keeps the pointer from moving it - never cancel pointermove or strip " \
          "data-highlighted by hand to get either."
        ].freeze

        # The closed vocabulary of auto_highlight:.
        AUTO_HIGHLIGHTS = %i[always typing never].freeze

        # The input-bound ARIA surface: aria-label/labelledby/describedby
        # passed to the component land on the INPUT - the combobox is the
        # interactive control the label must reach - never on the root div.
        INPUT_ARIA_KEYS = %w[label labelledby describedby].freeze

        # The accessible-name requirement stated statically: an id or an
        # aria name must be given, checkable at write time.
        REQUIRES_ANY = [
          { hint: "the input's accessible name",
            options: %w[id aria-label aria-labelledby aria] }
        ].freeze

        renders_one :empty, doc: "Custom zero-results content (defaults to t('poetry.command.empty'))."
        renders_one :loading, doc: "Custom pending content (a spinner); the HOST toggles visibility (Turbo frame " \
                                   "events) - Command renders the part, never sets it."

        renders_many :items,
                     doc: "The item UNION: item | group (heading + items) | separator - one ordered collection " \
                          "(interleaving preserved; items and groups are part COMPONENTS so id assignment follows " \
                          "render/DOM order).",
                     types: {
                       item: { renders: ->(**options) { item_component(**options) }, as: :item },
                       group: { renders: lambda { |**options|
                         Group.new(item_set: item_set, item_wiring: item_wiring, **options)
                       }, as: :group },
                       separator: { renders: ->(**options) { separator_part(**options) }, as: :separator }
                     }

        use_stimulus do
          on :root do
            controller :command do
              register
              value :filter
              value :loop
              value :auto_highlight, if: :quiet_highlight?
            end
          end
          on :input do
            controller :command do
              action :filter_input, on: :input
              action :keydown, on: :keydown
            end
          end
          # The show_clear: button: its press keeps focus in the input, its
          # click empties the input.
          on :clear do
            controller :command do
              action :hold_focus, on: :pointerdown
              action :clear, on: :click
            end
          end
          # Every item (root-level and grouped) wears this - the anatomy
          # classes receive it as item_wiring at construction. The pointer's
          # action is left off under highlight_on_hover: false.
          on :item do
            controller :command do
              action :activate, on: :click
              action :pointer_highlight, on: :pointermove, if: :highlight_on_hover
            end
          end
        end

        option :filter, :boolean, default: true, doc: "Client-side filtering; false leaves the list server-driven."
        option :loop, :boolean, default: false, doc: "Wraps arrow-key highlight movement past either end of the list."
        option :placeholder, :string, doc: "The filter input's placeholder text."
        option :list_label, :string, default: -> { I18n.t("poetry.command.list_label") },
                                     doc: "The listbox's accessible name."
        option :value, :string, doc: "Seats the initial highlight on the item with this value."
        option :auto_highlight, :symbol, default: :always,
                                         doc: "When the palette puts the highlight on an item by itself. :always: " \
                                              "the first enabled item at rest and the best match after each " \
                                              "keystroke. :typing: no item at rest, the best match once a query " \
                                              "is typed, and none again when the query is emptied. :never: the " \
                                              "highlight moves only by an arrow key or the pointer; typing keeps " \
                                              "it on its item, and while the filter hides that item none is " \
                                              "highlighted and Enter does nothing, until the query shows it " \
                                              "again. value: seats the first highlight in all three, and an " \
                                              "arrow key from no highlight starts at the first or the last item. " \
                                              "A Turbo morph puts the highlight back where it was rendered: " \
                                              "with no value:, :typing and :never are left with none."
        option :highlight_on_hover, :boolean, default: true,
                                              doc: "The pointer moves the highlight to the item under it. false " \
                                                   "leaves the highlight to the keyboard: a click still runs the " \
                                                   "item under the pointer, and how a hovered item looks is the " \
                                                   "caller's own class on the item (Poetry adds no hover style)."
        option :disabled, :boolean, default: false, doc: "Disables the filter input."
        option :show_clear, :boolean, default: false,
                                      doc: "Adds a clear button to the input row: it shows once text is typed, " \
                                           "empties the input and puts focus back in it."
        option :id, :string, doc: "The base DOM id; the input, list, and item ids derive from it."

        validates :auto_highlight, inclusion: { in: AUTO_HIGHLIGHTS }

        part "command", "Root of the palette - the input row over the listbox, carrying the " \
                        "engine controller"
        part "command-input-wrapper", "The input row - search icon + filter input above the list"
        part "command-search-icon", "Decorative search glyph beside the input"
        part "command-input", "The role=combobox filter input - real focus stays pinned here " \
                              "for the whole session; the highlight rides aria-activedescendant"
        part "command-clear", "The show_clear: button after the input - hidden while the input " \
                              "is empty, never a tab stop (select-all and delete is the keyboard path)"
        part "command-list", "The role=listbox holding empty/loading/items - the input's " \
                             "aria-controls target",
             states: {
               "data-empty" => "the filter pass left no visible item (controller-written; the empty " \
                               "part shows at the same moment)"
             }
        part "command-empty", "Zero-matches message (a disabled role=option, the one child a " \
                              "listbox may hold besides a group) - rendered hidden; the controller " \
                              "unhides it when the filter pass leaves no visible items"
        part "command-loading", "Pending affordance (a disabled role=option, as the empty " \
                                "message is) - rendered hidden; the HOST toggles it (Turbo frame " \
                                "events), Command never does"
        part "command-group", "role=group labelled by its heading - hidden by the controller " \
                              "when every member item is filtered out",
             states: {
               "data-always-render" => "always_render: is set - the group survives every filter pass"
             }
        part "command-group-heading", "The group heading - styled, no ARIA role (the group " \
                                      "points at it via aria-labelledby)"
        part "command-item", "One role=option action row - highlight, filtering, and " \
                             "disablement ride here (never aria-selected in a bare Command)",
             states: {
               "data-value" => "always - the item's unique value (its server-stable id follows " \
                               "registration order)",
               "data-highlighted" => "the item holds the highlight (bare; the controller " \
                                     "twin-writes it with the input's aria-activedescendant). Under " \
                                     "auto_highlight: :never an item the filter hides keeps it, and the " \
                                     "input names no item until that one shows again",
               "data-disabled" => "disabled: is set (aria-disabled rides along)",
               "data-keywords" => "keywords: given - extra filter terms beyond the label",
               "data-always-render" => "always_render: is set - the item survives every filter pass",
               "data-hidden" => "the filter scored the item zero (the controller pairs it with " \
                                "hidden; never rendered server-side)"
             }
        part "command-item-text", "The item's label span - the filter/typematch text source " \
                                  "(shortcuts and icons excluded)"
        part "command-shortcut", "Presentational keyboard hint - excluded from the filter text; " \
                                 "Command never binds the hinted key"
        part "command-separator", "Decorative divider (aria-hidden) - hidden by the controller " \
                                  "whenever the query is non-empty"
        part "command-status", "The sr-only polite result-count live region - the controller " \
                               "writes the debounced count from the localized templates",
             states: {
               "data-zero" => "always - the localized zero-results template",
               "data-one" => "always - the localized one-result template",
               "data-other" => "always - the localized many-results template (a literal count " \
                               "placeholder the controller interpolates)"
             }

        # The input row's trailing content - the seam the CommandDialog
        # seats its close button in (IN the row, never laid over the input).
        # A lambda the owner supplies, called at render time in the OWNER's
        # view context so it can render components. Never a helper kwarg:
        # this is composition between two components of the gem.
        # @api private
        attr_writer :input_trailing

        # Pulls the input-bound aria-* out of the root attributes.
        # @api private
        def initialize(attributes = {})
          super
          @input_aria = extract_input_aria!
        end

        # The rendered trailing content of the input row, or nil.
        def input_trailing_html
          @input_trailing&.call
        end

        # Enforces the accessible-name requirement.
        # @api private
        def before_render
          return if named?

          raise ArgumentError, "Command requires an accessible name for its input - pass 'aria-label' " \
                               "(or id: plus a visible label[for: \"<id>-input\"])"
        end

        # Stable server ids: "#{id}-input" / "#{id}-list" / "#{id}-item-<n>"
        # (aria-activedescendant NEEDS server-stable option ids).
        # @api private
        def base_id
          @base_id ||= id.presence || poetry_instance_id("poetry-command")
        end

        # The filter input's id.
        # @api private
        def input_id
          "#{base_id}-input"
        end

        # The listbox's id - the input's aria-controls target.
        # @api private
        def list_id
          "#{base_id}-list"
        end

        # The shared item registry for this render.
        # @api private
        def item_set
          @item_set ||= ItemSet.new(base_id: base_id, highlight_value: value, seat_first: !quiet_highlight?)
        end

        # THE combobox: aria-expanded is STATICALLY true - the listbox is
        # always rendered and visible in bare Command (Combobox flips it on
        # its trigger instead). The activedescendant is server-rendered
        # from the ItemSet (populated by the template's capture pass).
        # @api private
        def input_attributes
          attrs = {
            "type" => "text", "id" => input_id, "role" => "combobox", "aria-expanded" => "true",
            "aria-controls" => list_id,
            "aria-autocomplete" => "list", "autocomplete" => "off", "autocorrect" => "off",
            "spellcheck" => "false"
          }
          attrs = element_attributes(:input, attrs)
          attrs["placeholder"] = placeholder if placeholder.present?
          attrs["disabled"] = true if disabled
          attrs["aria-activedescendant"] = item_set.highlighted_id
          attrs.merge!(input_aria_attributes)
          attrs
        end

        # The show_clear: button: a plain button after the input, named by
        # the locale's "Clear search", hidden until the controller sees text
        # in the input, off the tab order like the SearchField's, and
        # disabled with the input.
        # @api private
        def clear_button
          attrs = {
            "type" => "button", "data-slot" => "command-clear", "aria-label" => t("poetry.command.clear"),
            "aria-controls" => input_id, "tabindex" => "-1", "hidden" => true, "class" => css(:clear)
          }
          attrs["disabled"] = true if disabled
          attrs.merge!(stimulus_attributes_for(:clear))
          content_tag(:button, attrs) do
            render(Icon::Component.new(name: :x, class: css(:clear_icon)))
          end
        end

        # Attributes for the role=listbox list.
        # @api private
        def list_attributes
          attrs = {
            "id" => list_id, "role" => "listbox",
            "tabindex" => "-1", "aria-label" => list_label
          }
          element_attributes(:list, attrs)
        end

        # Zero-matches message - rendered hidden; the controller unhides it
        # when the filter pass leaves no visible items. It is a disabled
        # option: a listbox may hold options and groups and nothing else,
        # and while nothing matches this is all the list shows. It is not
        # an item (the controller finds those by slot), so no key lands on
        # it; the count is still announced by the status live region. It
        # carries an id, as every option does.
        # @api private
        def empty_part
          content_tag(:div, empty? ? empty : t("poetry.command.empty"),
                      "id" => "#{base_id}-empty", "data-slot" => "command-empty",
                      "role" => "option", "aria-disabled" => "true",
                      "hidden" => true, "class" => css(:empty))
        end

        # Pending affordance - rendered hidden; the HOST toggles it. A
        # disabled option for the reason the empty message is one: shown,
        # it is a child of the listbox.
        # @api private
        def loading_part
          content_tag(:div, "id" => "#{base_id}-loading", "data-slot" => "command-loading",
                            "role" => "option", "aria-disabled" => "true",
                            "hidden" => true, "class" => css(:loading)) do
            safe_join([content_tag(:span, t("poetry.command.loading"), class: css(:sr_only)),
                       loading].compact)
          end
        end

        # The sr-only polite result-count region - the controller writes
        # the debounced count from the LOCALIZED templates carried as
        # data attributes (data-other keeps a literal %{count}
        # placeholder), so the engine stays i18n-free.
        # @api private
        def status_part
          content_tag(:span, nil,
                      "data-slot" => "command-status", "role" => "status", "aria-live" => "polite",
                      "class" => css(:status),
                      "data-zero" => t("poetry.command.results", count: 0),
                      "data-one" => t("poetry.command.results", count: 1),
                      "data-other" => t("poetry.command.results.other", count: "%{count}")) # rubocop:disable Style/FormatStringToken
        end

        # Attributes for the palette root.
        def root_attributes
          super({ "id" => base_id })
        end

        private

        # Whether the palette seats no highlight at rest (auto_highlight:
        # :typing or :never): the server then highlights only the value:
        # item, and the controller is told the mode.
        def quiet_highlight?
          auto_highlight != :always
        end

        # Whether the command has an accessible name: an id or an input aria label.
        def named?
          id.present? || @input_aria["label"].present? || @input_aria["labelledby"].present?
        end

        # Pull the input-bound aria-* out of the root's html attributes
        # (both flat "aria-label" and nested aria: {label:} spellings) so
        # the accessible name wires the combobox, not the wrapper.
        def extract_input_aria!
          aria = {}.with_indifferent_access
          nested = @html_attributes.delete("aria")
          nested.each { |nested_key, nested_value| aria[nested_key] = nested_value } if nested.is_a?(Hash)
          @html_attributes.keys.grep(/\Aaria-/).each do |flat|
            aria[flat.delete_prefix("aria-")] = @html_attributes.delete(flat)
          end
          aria
        end

        # The aria attributes pulled off the root for the input.
        def input_aria_attributes
          INPUT_ARIA_KEYS.to_h { |key| ["aria-#{key}", @input_aria[key]] }
        end

        # The wiring every item carries, memoized.
        def item_wiring
          @item_wiring ||= stimulus_attributes_for(:item)
        end

        private :base_id, :input_id, :list_id, :item_set, :input_attributes, :list_attributes
        private :empty_part, :loading_part, :status_part, :clear_button
        private :input_trailing_html
      end
    end
  end
end
