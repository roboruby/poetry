# frozen_string_literal: true

module Poetry
  module Ui
    # A dropdown field that picks one value, or several with multiple: - a
    # combobox trigger opening a popup listbox.
    module Select
      # The closed vocabulary for the trigger size axis.
      SIZES = %i[sm default].freeze
      # The closed vocabulary for the popup placement-side axis.
      SIDES = %i[top right bottom left].freeze
      # The closed vocabulary for the popup alignment axis.
      ALIGNS = %i[start center end].freeze
      # The closed vocabulary for the text-direction axis.
      DIRS = %i[ltr rtl].freeze

      # The server-side option registry: every rendered option (DOM order)
      # lands here so the hidden native <select> and the trigger's value
      # display are rendered from the same truth as the listbox items.
      # Duplicate values raise at render.
      #
      # @api private
      class OptionSet
        # One registered option: committable value, plain-text label, disabled flag.
        Entry = Struct.new(:value, :label, :disabled)

        # The registered options.
        attr_reader :entries

        # An empty option set.
        def initialize
          @entries = []
          @seen = Set.new
        end

        # Registers an option, raising on a blank or duplicate value.
        def add(value:, label:, disabled: false)
          key = value.to_s
          raise ArgumentError, "Select item requires a non-blank value:" if key.blank?
          unless @seen.add?(key)
            raise ArgumentError, "duplicate Select option value #{key.inspect} - option values must be " \
                                 "unique within their select"
          end

          @entries << Entry.new(key, label, disabled)
        end

        # The label of the option with a value, or nil.
        def label_for(value)
          entries.find { |entry| entry.value == value }&.label
        end
      end

      # Shared part builders for the option union - mixed into the root
      # Component and the nested Group so both levels render the same
      # anatomy. Hosts must expose #option_set (the shared OptionSet) and
      # #selected_value (the committed value, or with multiple: the
      # committed list).
      #
      # @api private
      module Helpers
        private

        # Whether a value is chosen: it is the committed value, or with
        # multiple: one of the committed list.
        def chosen?(candidate)
          Array(selected_value).include?(candidate)
        end

        # Hosts must expose #item_wiring (the root Component computes it
        # from its :item declaration; Group receives it at construction).
        def item_component(**)
          Item.new(option_set: option_set, selected_value: selected_value,
                   item_wiring: item_wiring, **)
        end

        # A separator row with the caller's class.
        def separator_part(**options)
          attrs = {
            "data-slot" => "select-separator", "aria-hidden" => "true",
            "class" => Style.css(:separator, class: options.delete(:class))
          }
          content_tag(:div, nil, attrs.merge(options))
        end

        # Server-rendered always - the parent item's data-selected absence
        # hides the check, so it stays decorative.
        def item_indicator
          content_tag(:span, "data-slot" => "select-item-indicator",
                             "class" => Style.css(:item_indicator, class: Style.css(:item_indicator_state))) do
            render(Icon::Component.new(name: :check, class: Style.css(:indicator_check)))
          end
        end
      end

      # One role=option div. A part component on purpose (not an eager
      # lambda): rendering happens in DOM order inside the viewport, so the
      # shared OptionSet registers options in exactly the order the native
      # <select> must mirror - whether the item sits at the top level or
      # inside a group. aria-selected and data-selected are written
      # together, never separately (unselected = data-selected absent),
      # on every chosen option of a select that takes several;
      # disabled divs carry aria-disabled + data-disabled together.
      #
      # @api private
      class Item < Poetry::Core::Component
        internal_component!
        include Helpers

        # The shared option set and the selected value.
        attr_reader :option_set, :selected_value

        # An item with its value, wiring, disabled state and text value.
        # Its own options are named here, so only what is left reaches the
        # element as attributes.
        def initialize(option_set:, selected_value:, value:, item_wiring: {}, disabled: false, text_value: nil,
                       **options)
          super(options)
          @item_wiring = item_wiring
          @option_set = option_set
          @selected_value = selected_value
          @value = value.to_s
          @disabled = disabled
          @text_value = text_value
        end

        # Renders the option, registered in the set, marked selected when it matches.
        def call
          label_html = content
          plain_label = (@text_value.presence || ActionView::Base.full_sanitizer.sanitize(label_html.to_s)).squish
          option_set.add(value: @value, label: plain_label, disabled: @disabled)

          selected = chosen?(@value)
          given = html_attributes
          attrs = {
            "data-slot" => "select-item", "role" => "option", "tabindex" => "-1",
            "data-poetry-collection-item" => "", "data-value" => @value,
            "aria-selected" => selected.to_s,
            "class" => Style.css(:item, class: given.delete(:class))
          }.merge(@item_wiring)
          # Selected state: bare data-selected on the committed option,
          # nothing while unselected (absence IS the state).
          attrs["data-selected"] = "" if selected
          if @disabled
            attrs["aria-disabled"] = "true"
            attrs["data-disabled"] = ""
          end
          attrs["data-text-value"] = @text_value
          merged = Poetry::Core::HTML::Attributes.merged(attrs, given)
          # data-value is RESERVED (the native-<select> mirror matches
          # options by it) - the value: argument beats any caller spelling.
          merged["data-value"] = @value
          content_tag(:div, merged) do
            safe_join([item_indicator,
                       content_tag(:span, label_html, "data-slot" => "select-item-text",
                                                      "class" => "cn-select-item-text shrink-0 whitespace-nowrap")])
          end
        end
      end

      # A dropdown: a button showing the committed value that opens a popup
      # listbox of options, with arrow-key navigation and typeahead. Reach
      # for it when a form field commits a value from a short, known list:
      # one value, or several with multiple: true (a list a person filters
      # by typing belongs to Combobox; 2-4 options read better as a
      # RadioGroup).
      #
      # With multiple: true, value: takes a list. A press, Enter or Space on
      # an option adds it or takes it out and the popup stays open (Escape,
      # a press outside or the trigger closes it); the trigger shows the
      # chosen labels in the value's order, joined by the translated
      # separator; the listbox says aria-multiselectable; and the native
      # control is a <select multiple> posting name[], as Rails reads a
      # list. A select that passes no multiple: renders as it always has.
      #
      # Form participation: a visually-hidden native <select> with real
      # server-rendered <option>s is the serialization truth - the initial
      # value posts before any JS runs, required: rides native constraint
      # validation, browser autofill lands on the native select and is
      # adopted into the UI, and committing an option dispatches native
      # change/input events so auto-submitting forms work unmodified. The
      # popup drops below the trigger by default. Every Select needs an
      # accessible name (a Field label via id:, or aria-label) or it
      # raises at render.
      #
      # @example A named form select
      #   render Poetry::Ui::Select::Component.new(name: "fruit", id: "fruit",
      #                                            placeholder: "Pick a fruit") do |select|
      #     select.with_item(value: "apple") { "Apple" }
      #     select.with_item(value: "banana") { "Banana" }
      #   end
      #
      # @example Several values
      #   render Poetry::Ui::Select::Component.new(name: "pets", id: "pets", multiple: true,
      #                                            value: %w[cat dog]) do |select|
      #     select.with_item(value: "cat") { "Cat" }
      #     select.with_item(value: "dog") { "Dog" }
      #   end
      class Component < Poetry::Core::Component
        include Helpers

        # The layers the JS activates on open: focus held inside, and
        # Escape or an outside press to close.
        use_behavior :focus_scope
        use_behavior :dismissable

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Use poetry_select (f.poetry_select in forms) - never hand-roll role=listbox popups, and never " \
          "fake a select with DropdownMenu radio items bound to a hidden field.",
          "Options are VALUES. If activating an option should DO something beyond setting a value, it's a " \
          "DropdownMenu item.",
          "In forms, ALWAYS go through f.poetry_select - it wires name/id/value/errors/required; bare " \
          "poetry_select in a form is a smell.",
          "Every Select MUST be named: a Field label (id: + label[for]) or aria-label. A bare unnamed " \
          "select fails at render - do not suppress it.",
          "NEVER write aria-selected without its data-selected twin, and NEVER write the display text without " \
          "writing the native select's value first - the controller does all three; agents patching DOM must too.",
          "Do not put interactive elements inside options (an option IS the interactive unit).",
          "Long/filterable/async lists -> Combobox, not a 50-option Select; 2-4 options -> RadioGroup.",
          "Several values from a short list -> multiple: true: value: takes a list, a press toggles an " \
          "option and the popup stays open, the trigger shows the chosen labels, and the native " \
          "<select multiple> posts name[] (the [] is added for you). A list a person types into to " \
          "filter is Combobox, with its own multiple:.",
          "The hidden native select is plumbing - never target it with styles, labels, or Capybara " \
          "selectors (drive the combobox like a user).",
          "The popup drops below the trigger by default. align_item_with_trigger: true opens it OVER the " \
          "trigger with the selected option on the trigger's text, as a native select does (open: true " \
          "too), and its exit plays where it sits; it falls back to below the trigger on touch, near the " \
          "viewport's edges, or when squeezed.",
          "Style the popup through content_class: - the open popup moves out of the select to the body, " \
          "so CSS scoped to the select's wrapper or its form never reaches it. class: styles the wrapper, " \
          "trigger_class: the trigger."
        ].freeze

        # The trigger-bound ARIA surface: Field's control_attributes (and
        # bare aria-label usage) land on the TRIGGER - the combobox is the
        # interactive control the label must reach - never on the root div.
        TRIGGER_ARIA_KEYS = %w[label labelledby describedby invalid required].freeze

        # The same facts the before_render raise enforces, stated statically
        # so static checks can flag a missing item without rendering.
        REQUIRED_SLOTS = { item: "at least one item" }.freeze

        renders_one :trigger, doc: "Optional custom trigger content rendered BEFORE the value span (rare); the " \
                                   "component owns role=combobox + the aria wiring + the chevron regardless, so " \
                                   "composition cannot drop the contract."

        renders_many :items,
                     doc: "The option UNION: item | group (label + items) | separator - one ordered collection " \
                          "(interleaving preserved; items and groups are part COMPONENTS so option registration " \
                          "follows render/DOM order). Scroll buttons, the viewport, and the native select are " \
                          "component-owned anatomy, never caller-placed.",
                     types: {
                       item: { renders: ->(**options) { item_component(**options) }, as: :item },
                       group: {
                         renders: lambda { |**options|
                           Group.new(option_set: option_set, selected_value: selected_value,
                                     item_wiring: item_wiring, **options)
                         },
                         as: :group
                       },
                       separator: { renders: ->(**options) { separator_part(**options) }, as: :separator }
                     }

        use_stimulus do
          on :root do
            controller :select do
              register
              value :open
              value :value, from: :value_payload
              value :multiple, if: :multiple
              value :modal
              value :loop
              value :align_item_with_trigger
            end
            behavior :popper, side: :option, align: :option, side_offset: :option, align_offset: :option,
                              avoid_collisions: :option
          end
          on :trigger do
            controller :select do
              action :toggle, on: :click
              action :trigger_keydown, on: :keydown
            end
            controller(:popper) { target :anchor }
          end
          on :content do
            controller(:popper) { target :content }
          end
          # Every option row (root-level and grouped) - the anatomy
          # classes receive it as item_wiring at construction.
          on :item do
            controller(:select) { action :commit, on: :click }
          end
          on :native do
            controller(:select) { action :native_changed, on: :change }
          end
          on :viewport do
            controller(:select) { action :sync_scroll_buttons, on: :scroll }
          end
          on :scroll_button do
            controller :select do
              action :scroll_hold_start, on: :pointerenter
              action :scroll_hold_stop, on: :pointerleave
            end
          end
        end

        option :value, :string,
               doc: "The committed option value - the item whose value: matches renders as selected and its label " \
                    "fills the trigger. With multiple:, a list of values."
        option :name, :string,
               doc: "The form field name, carried by the hidden native <select>; multiple: adds [] for you."
        option :placeholder, :string,
               doc: "Text shown in the trigger until an option is committed; also rendered as the blank native " \
                    "<option> (posts \"\" when untouched). With multiple: there is no blank option, and an " \
                    "empty select posts nothing."
        option :multiple, :boolean, default: false,
                                    doc: "Takes several values: value: is a list, a press toggles an option and " \
                                         "the popup stays open, the trigger shows the chosen labels joined by " \
                                         "the translated separator (poetry.select.separator), and the native " \
                                         "<select multiple> posts name[]."
        option :id, :string,
               doc: "The trigger's DOM id - what a Field label's for: must point at; giving one also satisfies the " \
                    "accessible-name requirement."
        option :open, :boolean, default: false, doc: "Server-renders the popup already open."
        option :required, :boolean, default: false,
                                    doc: "Marks the hidden native <select> required - native constraint validation " \
                                         "blocks submission while unset."
        option :disabled, :boolean, default: false, doc: "Disables the trigger and the hidden native <select>."
        option :modal, :boolean, default: true, doc: "While open, blocks pointer interaction outside the popup."
        option :side, :symbol, default: :bottom, doc: "Preferred popup side relative to the trigger."
        option :align, :symbol, default: :start, doc: "Popup alignment along the chosen side's edge."
        option :side_offset, :integer, default: 4, doc: "Gap in pixels between trigger and popup."
        option :align_offset, :integer, default: 0, doc: "Pixel shift along the alignment axis."
        option :avoid_collisions, :boolean, default: true, doc: "Flips/shifts the popup to keep it inside the viewport."
        option :loop, :boolean, default: false,
                                doc: "Arrow-key navigation wraps from the last option back to the first."
        option :align_item_with_trigger, :boolean, default: false,
                                                   doc: "Opens the popup OVER the trigger with the selected item " \
                                                        "aligned on it (native-select feel), a server-rendered " \
                                                        "open: true included, and closes it where it sits; falls " \
                                                        "back to regular below-the-trigger positioning on touch, " \
                                                        "viewport-edge triggers, or squeezed heights."
        option :dir, :symbol, doc: "Text direction for the select and its popup."
        option :size, :symbol, default: :default, doc: "The trigger size axis."
        option :trigger_class, :string,
               doc: "Extra classes merged onto the trigger button (e.g. w-full over the base w-fit); class: styles " \
                    "the root wrapper instead."
        option :content_class, :string,
               doc: "Extra classes merged onto the popup (select-content). The open popup moves out of the select " \
                    "to the body, so this is the hook a stylesheet scopes one select's popup look by; class: " \
                    "styles the root wrapper, trigger_class: the trigger."

        validates :size, inclusion: { in: SIZES }
        validates :side, inclusion: { in: SIDES }
        validates :align, inclusion: { in: ALIGNS }
        validates :dir, inclusion: { in: DIRS }, allow_nil: true

        part "select", "Root wrapper carrying both controllers (select + popper) and the " \
                       "optional dir attribute"
        part "select-native", "The visually-hidden native <select> - the serialization truth " \
                              "(name/required/disabled + every option; a <select multiple> named " \
                              "name[] with multiple:); plumbing, never styled or targeted"
        part "select-trigger", "The role=combobox button the field label reaches - the value " \
                               "display and chevron ride inside",
             states: {
               "data-size" => { condition: "always - the resolved size variant",
                                values: SIZES.map(&:to_s) },
               "data-placeholder" => "no option is committed (bare; the controller toggles it " \
                                     "on every commit)",
               "data-popup-open" => "the popup is open (bare while open, absent while closed - " \
                                    "the controller flips it with the open state)"
             }
        part "select-value", "The value display span - the selected option's label (with multiple:, " \
                             "the chosen labels joined by the separator), or the placeholder",
             states: {
               "data-placeholder" => "placeholder: is given - carries the placeholder text so a " \
                                     "later clear can restore it",
               "data-separator" => "multiple: is set - carries the translated separator the " \
                                   "controller joins the chosen labels with on every change"
             }
        part "select-content", "The popper-positioned popup shell (scroll buttons + viewport) - " \
                               "open/closed and the resolved placement ride here",
             states: {
               "data-open" => "popup is open (the controller flips the pair at runtime)",
               "data-closed" => "popup is closed or animating out (the server-rendered state)",
               "data-side" => { condition: "the placement side - server-rendered from side:, " \
                                           "rewritten to the resolved side by popper on open",
                                values: SIDES.map(&:to_s) },
               "data-align" => { condition: "the placement alignment - server-rendered from " \
                                            "align:, rewritten by popper on open",
                                 values: ALIGNS.map(&:to_s) }
             },
             vars: {
               "--transform-origin" => "popper - the animation origin matching the resolved placement",
               "--available-width" => "popper - viewport space available to the popup post-flip",
               "--available-height" => "popper - viewport space available to the popup post-flip",
               "--anchor-width" => "popper - the trigger's measured width",
               "--anchor-height" => "popper - the trigger's measured height",
               "--radix-select-trigger-width" => "the select controller measures the trigger on " \
                                                 "open - the viewport's min-width binding",
               "--radix-select-trigger-height" => "the select controller measures the trigger on " \
                                                  "open - the viewport's MINIMUM-height binding " \
                                                  "(a hard height collapses the popup to the " \
                                                  "trigger; the list grows past it)"
             }
        part "select-scroll-up-button", "Hover-scroll affordance above the viewport - rendered " \
                                        "always but hidden; the controller unhides it per scroll " \
                                        "extremes (aria-hidden)"
        part "select-scroll-down-button", "Hover-scroll affordance below the viewport (the same " \
                                          "contract as the up button)"
        part "select-viewport", "The role=listbox scroll container - the options' actual parent, " \
                                "named by the field's label as the trigger is (never by the value); " \
                                "aria-multiselectable with multiple:"
        part "select-group", "role=group wrapper labelled by its select-label heading"
        part "select-label", "The group heading - styled, no ARIA role (the group points at it " \
                             "via aria-labelledby)"
        part "select-item", "One role=option div - selection, disablement, and the committable " \
                            "value ride here",
             states: {
               "data-value" => "always - the option's committable value (the native <option> twin)",
               "data-selected" => "the option is committed, or with multiple: one of the chosen " \
                                  "(bare; absent while unselected - the controller twin-writes it " \
                                  "with aria-selected)",
               "data-disabled" => "disabled: is set (aria-disabled rides along)"
             }
        part "select-item-indicator", "The check gutter - server-rendered always; the parent " \
                                      "item's data-selected absence hides it"
        part "select-item-text", "The option's label span - the value display copies from it"
        part "select-separator", "Decorative divider between options (aria-hidden)"

        # A select from its attributes. With multiple:, value: is read as a
        # list and kept from the typed write, which holds one value: every
        # entry as text, blanks and repeats dropped, a single value as a
        # list of one. The caller's hash is left as it was. The trigger's
        # aria is pulled out of the root.
        # @api private
        def initialize(attributes = {})
          if attributes.values_at(:multiple, "multiple").any?
            given = attributes[:value] || attributes["value"]
            @list_value = Array(given).map(&:to_s).select(&:present?).uniq
            attributes = attributes.except(:value, "value")
          end

          super
          @trigger_aria = extract_trigger_aria!
        end

        # Raises without items or an accessible name.
        # @api private
        def before_render
          raise ArgumentError, "Select requires at least one item (with_item / with_group)" unless items?

          return if named?

          raise ArgumentError, "Select requires an accessible name - compose with a Field label " \
                               "(id: + label[for: id]) or pass 'aria-label'"
        end

        # The Field-targetable id lands on the TRIGGER (label[for=id]
        # click-focuses the combobox); content/native ids derive from it.
        # @api private
        def trigger_id
          @trigger_id ||= id.presence || poetry_instance_id("poetry-select")
        end

        # The popup's id.
        # @api private
        def content_id
          "#{trigger_id}-content"
        end

        # The native select's id.
        # @api private
        def native_id
          "#{trigger_id}-native"
        end

        # The shared option set.
        # @api private
        def option_set
          @option_set ||= OptionSet.new
        end

        # The selected value as text; with multiple:, the committed list.
        # @api private
        def selected_value
          @selected_value ||= multiple ? @list_value : value.to_s
        end

        # The selected option's label, or nil. No option's value is a list,
        # so a select that takes several finds none here.
        # @api private
        def selected_label
          option_set.label_for(selected_value)
        end

        # What the trigger shows of the value, or nil when nothing is
        # chosen: the selected option's label, or with multiple: the chosen
        # options' labels in the value's order, joined by the separator. A
        # value no option carries has no label and shows nothing.
        # @api private
        def value_text
          return selected_label unless multiple

          labels = selected_value.filter_map { |chosen| option_set.label_for(chosen) }
          labels.join(separator) if labels.any?
        end

        # What joins the chosen labels in the trigger (multiple:): the
        # translation, handed to the controller on the value display.
        # @api private
        def separator
          t("poetry.select.separator")
        end

        # The serialization truth: a real <select> carrying name/required/
        # disabled and ALL options with selected - visually hidden (sr-only,
        # painted) and out of both trees (aria-hidden + tabindex=-1). Its
        # change event is the autofill-adoption path. multiple: makes it a
        # <select multiple> under the name Rails reads a list from (name[],
        # the brackets added unless the name already ends with them).
        # @api private
        def native_select
          attrs = {
            "id" => native_id, "data-slot" => "select-native",
            "aria-hidden" => "true", "tabindex" => "-1", "class" => Style.css(:native)
          }
          attrs["name"] = native_name if name.present?
          attrs["multiple"] = true if multiple
          attrs["required"] = true if required
          attrs["disabled"] = true if disabled
          attrs.merge!(stimulus_attributes_for(:native))
          content_tag(:select, native_options, attrs)
        end

        # The trigger button: the combobox role, its open state, size and wiring.
        # @api private
        def trigger_button
          attrs = {
            "id" => trigger_id, "data-slot" => "select-trigger", "type" => "button",
            "role" => "combobox", "aria-expanded" => open.to_s, "aria-controls" => content_id,
            "aria-autocomplete" => "none", "data-size" => size.to_s,
            "class" => css(:trigger, class: trigger_class)
          }
          # Trigger open state: bare data-popup-open while open, no
          # attribute while closed (absence IS the state).
          attrs["data-popup-open"] = "" if open
          attrs["data-placeholder"] = "" unless value_text
          attrs["disabled"] = true if disabled
          attrs.merge!(stimulus_attributes_for(:trigger))
          attrs.merge!(trigger_aria_attributes)
          content_tag(:button, attrs) do
            safe_join([trigger, value_display, chevron].compact)
          end
        end

        # The popup's attributes: its open state, placement and wiring.
        # @api private
        def content_attributes
          # No widget role here: the popup shell holds scroll buttons too,
          # and role=listbox permits only option/group children (axe
          # aria-required-children) - the role lives on the
          # viewport, the options' actual parent.
          attrs = {
            "id" => content_id,
            "tabindex" => "-1", (open ? "data-open" : "data-closed") => "",
            # Initial placement, re-resolved live by popper on open.
            "data-side" => side, "data-align" => align,
            "class" => css(:content, class: content_class)
          }
          attrs = element_attributes(:content, attrs)
          attrs["hidden"] = true unless open
          attrs
        end

        # The viewport's attributes: the listbox, labelled by the caller's
        # aria-labelledby or by the trigger (whose aria-label then names it).
        # A trigger named by a label[for] is the controller's: it points the
        # listbox at the label once it connects, never at the trigger's text.
        # A listbox that takes several says so.
        # @api private
        def viewport_attributes
          attrs = {
            "data-slot" => "select-viewport", "role" => "listbox",
            "aria-labelledby" => @trigger_aria["labelledby"].presence || trigger_id,
            "class" => css(:viewport)
          }
          attrs["aria-multiselectable"] = "true" if multiple
          attrs.merge(stimulus_attributes_for(:viewport))
        end

        # Scroll affordances render ALWAYS but hidden - the controller owns
        # visibility per scroll extremes (syncScrollButtons) and runs the
        # rAF hover-scroll; aria-hidden throughout (keyboard scrolls via
        # focus + scroll-my-1).
        # @api private
        def scroll_button(direction)
          attrs = {
            "data-slot" => "select-scroll-#{direction}-button", "aria-hidden" => "true",
            "hidden" => true,
            "class" => Style.css(:scroll_button, class: "cn-select-scroll-#{direction}-button")
          }.merge(stimulus_attributes_for(:scroll_button))
          content_tag(:div, attrs) do
            render(Icon::Component.new(name: :"chevron-#{direction}", class: Style.css(:scroll_icon)))
          end
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          root = {}
          root["dir"] = dir.to_s if dir
          super(root)
        end

        private

        # Whether the select has an accessible name: an id or a trigger aria label.
        def named?
          id.present? || @trigger_aria["label"].present? || @trigger_aria["labelledby"].present?
        end

        # Pull the trigger-bound aria-* out of the root's html attributes
        # (both flat "aria-label" and nested aria: {label:} spellings) so
        # Field's control_attributes wire the combobox, not the wrapper.
        def extract_trigger_aria!
          aria = {}.with_indifferent_access
          nested = @html_attributes.delete("aria")
          nested.each { |nested_key, nested_value| aria[nested_key] = nested_value } if nested.is_a?(Hash)
          @html_attributes.keys.grep(/\Aaria-/).each do |flat|
            aria[flat.delete_prefix("aria-")] = @html_attributes.delete(flat)
          end
          aria
        end

        # The aria attributes pulled off the root for the trigger.
        def trigger_aria_attributes
          TRIGGER_ARIA_KEYS.to_h { |key| ["aria-#{key}", @trigger_aria[key]] }
        end

        # The value DISPLAY: server-rendered selected-option label (no
        # FOUC), or the placeholder text; data-placeholder on the span
        # carries the placeholder so a later clear can restore it. With
        # multiple: it shows the chosen labels joined, and data-separator
        # carries what joins them, for the controller to join with.
        def value_display
          attrs = { "data-slot" => "select-value", "class" => "cn-select-value" }
          attrs["data-placeholder"] = placeholder if placeholder.present?
          attrs["data-separator"] = separator if multiple
          content_tag(:span, value_text || placeholder, attrs)
        end

        # The trigger's chevron icon.
        def chevron
          render(Icon::Component.new(name: :"chevron-down", class: Style.css(:trigger_icon)))
        end

        # The blank option (Rails include_blank semantics, value="") rides
        # the placeholder - and is always present when no option matches,
        # so the native select never silently rests on the first option
        # while the trigger shows the placeholder. A select that takes
        # several has no blank option: with nothing chosen it posts
        # nothing, and every chosen option is selected.
        def native_options
          rendered = []
          if !multiple && (placeholder.present? || selected_label.nil?)
            rendered << tag.option(placeholder.to_s, value: "", selected: selected_label.nil?)
          end
          option_set.entries.each do |entry|
            rendered << tag.option(entry.label, value: entry.value,
                                                selected: chosen?(entry.value), disabled: entry.disabled)
          end
          safe_join(rendered)
        end

        # The native select's name: with multiple:, the brackets Rails
        # reads a list from are added unless the name already ends with them.
        def native_name
          return name unless multiple

          name.end_with?("[]") ? name : "#{name}[]"
        end

        # BOTH controllers build into ONE Attributes instance - a plain
        # Hash#merge of two would overwrite data-controller instead of
        # token-concatenating it. The value the controller is given is the
        # committed value as text, or with multiple: the committed list,
        # written as a JSON array.
        def value_payload = selected_value

        # The wiring every item carries, memoized.
        def item_wiring
          @item_wiring ||= stimulus_attributes_for(:item)
        end

        private :trigger_id, :content_id, :native_id, :option_set, :selected_value, :selected_label
        private :value_text, :separator
        private :native_select, :trigger_button, :content_attributes, :viewport_attributes, :scroll_button
      end

      # role=group with an optional heading label (aria-labelledby wired) -
      # the same item union one level down, registering its options into
      # the PARENT's option set so the native select and value display see
      # every option.
      #
      # @api private
      class Group < Poetry::Core::Component
        internal_component!
        include Helpers

        # The shared option set, the selected value and the item wiring.
        attr_reader :option_set, :selected_value, :item_wiring

        renders_many :items,
                     doc: "The same item | separator union as the root, one level down.",
                     types: {
                       item: { renders: ->(**options) { item_component(**options) }, as: :item },
                       separator: { renders: ->(**options) { separator_part(**options) }, as: :separator }
                     }

        # heading: is the canonical keyword; label: is accepted as an alias.
        def initialize(option_set:, selected_value:, heading: nil, label: nil, item_wiring: {}, **extra_attributes)
          super(extra_attributes)
          @item_wiring = item_wiring
          @option_set = option_set
          @selected_value = selected_value
          @label_text = heading || label
        end

        # Raises when the group has no items.
        def before_render
          raise ArgumentError, "Select group requires at least one item" unless items?
        end

        # Renders the group with its label and items.
        def call
          attrs = { "data-slot" => "select-group", "role" => "group", "class" => "cn-select-group" }
          attrs["aria-labelledby"] = label_id if @label_text.present?
          content_tag(:div, Poetry::Core::HTML::Attributes.merged(attrs, html_attributes)) do
            safe_join([label_part, *items].compact)
          end
        end

        private

        # The stable id the label id derives from.
        def group_id
          @group_id ||= poetry_instance_id("poetry-select-group")
        end

        # The label's id.
        def label_id
          "#{group_id}-label"
        end

        # A styled heading, no ARIA role - the group points at it via
        # aria-labelledby, and aria-hidden keeps the text from being read a
        # second time as a stray child of the listbox (the name still flows
        # through the reference).
        def label_part
          return if @label_text.blank?

          content_tag(:div, @label_text, "data-slot" => "select-label", "id" => label_id,
                                         "aria-hidden" => "true", "class" => Style.css(:label))
        end
      end
    end
  end
end
