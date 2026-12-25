# frozen_string_literal: true

module Poetry
  module Ui
    # Gives a menu family (DropdownMenu, ContextMenu, Menubar) one shared
    # implementation of the menu item union and its anatomy classes.
    # Family identity - the data-slot prefix, the Style dictionary, the
    # error noun, the builder classes - resolves through the including
    # family's namespace at render time, never through constants named
    # here, so one implementation serves every family. Each family keeps
    # a thin ItemSlots module carrying its own SLOT_BUILDERS and, where
    # needed, a per-kind indicator override.
    module Menus
      # The closed vocabulary for the item variant axis.
      ITEM_VARIANTS = %i[default destructive].freeze

      # Shared attribute builders for the item union - mixed into every
      # menu level (the family roots and the nested Sub / Group /
      # RadioGroup parts) so the whole family renders the same anatomy
      # through the same Builder.
      module Helpers
        include FamilyIdentity

        private

        # menu items are role=menuitem DIVs (APG-exact) - no native
        # disabled, so aria-disabled and data-disabled are written TOGETHER
        # (the controller filters on either; CSS styles data-[disabled]).
        def apply_item_flags(attrs, inset: false, disabled: false, text_value: nil, close_on_select: nil)
          attrs["data-inset"] = "true" if inset
          if disabled
            attrs["aria-disabled"] = "true"
            attrs["data-disabled"] = ""
          end
          attrs["data-text-value"] = text_value
          attrs["data-close-on-select"] = close_on_select.to_s unless close_on_select.nil?
        end

        # Every menu item's activation, via the public escape hatch (each
        # family Component's :item declaration mirrors it; the contract
        # gate keeps the two in sync).
        def item_action_attributes
          stimulus_attributes(:menu) { |menu| menu.with_action(:activate, on: :click) }
        end

        # The named check/circle glyph wrapper (the source's two slots:
        # <family>-checkbox-item-indicator / <family>-radio-item-indicator).
        # State is carried by
        # the parent item's aria-checked/data-checked pair; the glyph
        # itself stays decorative (Icon defaults to aria-hidden).
        def item_indicator(icon, icon_class, kind)
          extra = [family_style.css(:item_indicator_state), indicator_extra_class(kind)].compact
          content_tag(:span, "data-slot" => "#{family_slot_prefix}-#{kind}-item-indicator",
                             "class" => family_style.css(:item_indicator, class: extra)) do
            render(Icon::Component.new(name: icon, class: icon_class))
          end
        end

        # The one substantive family fork: Menubar themes its checkbox and
        # radio indicators separately (a per-kind cn class rides along);
        # the siblings share one treatment.
        def indicator_extra_class(_kind)
          nil
        end

        # A VISUAL keybinding hint only - poetry does not bind the key
        # (family rule), so the span is aria-hidden presentation.
        def shortcut_span(text)
          return if text.blank?

          content_tag(:span, text, "data-slot" => "#{family_slot_prefix}-shortcut", "aria-hidden" => "true",
                                   "class" => family_style.css(:shortcut))
        end

        # What description: gives a row: its words and the ids of the two
        # parts that carry the row's label and those words. A row given
        # none, or a blank one, has no such thing and renders as it always
        # did. The ids hang from the level's own id and count the level's
        # described rows, so a keyed menu renders the same ids every time.
        def row_description(words)
          return if words.blank?

          @described_rows = @described_rows.to_i + 1
          stem = "#{level_id}-item-#{@described_rows}"
          { words: words, text_id: "#{stem}-text", description_id: "#{stem}-description" }
        end

        # The id a described row's ids hang from: the level's own.
        def level_id
          instance_id
        end

        # The classes a row wears over its kind's own: the described row's
        # layout, then the caller's.
        def row_class(described, *extra)
          layout = family_style.css(:item_described) if described
          [layout, *extra]
        end

        # A row's content: the block, then the shortcut. A described row
        # puts the block in a text part of its own, with the description
        # after it.
        def row_content(label, shortcut, described)
          parts = described ? described_parts(label, described) : [label]
          safe_join([*parts, shortcut_span(shortcut)])
        end

        # A described row's two parts. Spans, since a row is also a link or
        # a submit button.
        def described_parts(label, described)
          slot = "#{family_slot_prefix}-item"
          text = content_tag(:span, label, "data-slot" => "#{slot}-text", "id" => described[:text_id],
                                           "class" => family_style.css(:item_text))
          description = content_tag(:span, described[:words], "data-slot" => "#{slot}-description",
                                                              "id" => described[:description_id],
                                                              "class" => family_style.css(:item_description))
          [text, description]
        end

        # A row's attributes: the caller's merged over the menu's own. A
        # described row is then named by its text part and described by its
        # description part: read as one name, the description would be heard
        # twice. A name the caller gave the row stands, and the ids a caller
        # gave aria-describedby follow the description's.
        def row_attributes(attrs, options, described)
          merged = Poetry::Core::HTML::Attributes.merged(attrs, options)
          return merged unless described

          named = merged.key?("aria-label") || merged.key?("aria-labelledby")
          merged["aria-labelledby"] = described[:text_id] unless named
          others = merged["aria-describedby"]
          own = described[:description_id]
          merged["aria-describedby"] = others ? "#{own} #{others}" : own
          merged
        end
      end

      # The item UNION every menu level accepts: item | checkbox_item |
      # radio_group | label | separator | group | sub - one ordered
      # collection (interleaving preserved), polymorphic setters named per
      # part. Included (through each family's thin ItemSlots) by the family
      # roots, Sub (recursive submenus), and Group.
      module ItemSlots
        extend ActiveSupport::Concern
        include Helpers

        included do # rubocop:disable Metrics/BlockLength -- one declaration: the slot's doc and its seven kinds
          renders_many :items,
                       doc: "The menu composition API: one ordered items collection accepting seven kinds, " \
                            "interleaved in call order - with_item an action row (href: renders it as a real link; " \
                            "submit: as a real submit button) with_checkbox_item a toggleable checked/unchecked row " \
                            "with_radio_group a single-select scope; add rows inside it via with_radio_item(value:) " \
                            "with_label a non-interactive heading for a run of items with_separator a horizontal " \
                            "rule between runs with_group semantic grouping around the same union, one level down " \
                            "with_sub a nested submenu: its own with_trigger plus the same union, recursively. " \
                            "description: on with_item, with_checkbox_item or with_radio_item puts a line under " \
                            "the row's label: the row is named by the label and described by that line",
                       types: {
                         item: { renders: ->(**options, &block) { item_part(**options, &block) }, as: :item },
                         checkbox_item: {
                           renders: ->(**options, &block) { checkbox_item_part(**options, &block) }, as: :checkbox_item
                         },
                         radio_group: { renders: lambda { |**options|
                           family_namespace::RadioGroup.new(**options)
                         }, as: :radio_group },
                         label: { renders: ->(**options, &block) { label_part(**options, &block) }, as: :label },
                         separator: { renders: ->(**options) { separator_part(**options) }, as: :separator },
                         group: { renders: lambda { |**options|
                           family_namespace::Group.new(dir: menu_dir, **options)
                         }, as: :group },
                         sub: { renders: lambda { |**options|
                           family_namespace::Sub.new(dir: menu_dir, **options)
                         }, as: :sub }
                       }
        end

        private

        # Builds one action row - a role=menuitem div, or a real <a> /
        # submit <button> when href: / submit: is given.
        def item_part(**options, &)
          variant = (options.delete(:variant) || :default).to_sym
          unless ITEM_VARIANTS.include?(variant)
            raise ArgumentError,
                  "unknown #{family_name} item variant #{variant.inspect} - known: #{ITEM_VARIANTS.join(", ")}"
          end

          shortcut = options.delete(:shortcut)
          # A link/submit item IS the interactive element (role=menuitem on the
          # <a> or the <button>), never nested inside a menuitem div - one
          # interactive element, so it keeps the APG contract without tripping
          # nested-interactive a11y. A disabled link/submit drops its target and
          # renders as the plain div (anchors/submit-buttons have no menu meaning
          # once inert).
          href = options.delete(:href)
          external = options.delete(:external)
          submit = options.delete(:submit)
          method = options.delete(:method)
          disabled = options[:disabled]
          described = row_description(options.delete(:description))
          # A submit item is a <button>, which sizes to its label; the
          # item_submit element makes it fill the row like the others.
          submit_class = family_style.css(:item_submit) if submit && !disabled
          attrs = {
            "data-slot" => "#{family_slot_prefix}-item", "role" => "menuitem", "tabindex" => "-1",
            "data-poetry-collection-item" => "", "data-variant" => variant,
            "class" => family_style.css(:item, class: row_class(described, submit_class, options.delete(:class)))
          }.merge(item_action_attributes)
          apply_item_flags(attrs, **options.extract!(:inset, :disabled, :text_value, :close_on_select))
          content = row_content(capture(&), shortcut, described)

          if submit && !disabled
            # form: is RESERVED on submit items - the display:contents form
            # IS the a11y mechanism (the button is the menuitem).
            options.delete(:form)
            options.delete("form")
            # button_to's form is display:contents (transparent); the submit
            # button IS the menuitem, POSTing with CSRF + the method override -
            # the a11y-clean way to run a DELETE/POST action from a menu. The
            # block form renders a <button> (the string form renders an <input>).
            return helpers.button_to(submit,
                                     { method: method || :post, form: { class: "contents" } }
                                       .merge(row_attributes(attrs, options, described))) { content }
          end

          link = href && !disabled
          if link
            attrs["href"] = href
            if external
              attrs["target"] = "_blank"
              attrs["rel"] = "noopener noreferrer"
            end
          end
          content_tag(link ? :a : :div, row_attributes(attrs, options, described)) { content }
        end

        # Builds one role=menuitemcheckbox toggle row.
        def checkbox_item_part(**options, &)
          checked = options.delete(:checked) || false
          shortcut = options.delete(:shortcut)
          described = row_description(options.delete(:description))
          attrs = {
            "data-slot" => "#{family_slot_prefix}-checkbox-item", "role" => "menuitemcheckbox", "tabindex" => "-1",
            "data-poetry-collection-item" => "",
            # aria-checked and the data-checked/data-unchecked pair written
            # TOGETHER, never separately.
            "aria-checked" => checked.to_s, (checked ? "data-checked" : "data-unchecked") => "",
            "class" => family_style.css(:checkbox_item, class: row_class(described, options.delete(:class)))
          }.merge(item_action_attributes)
          apply_item_flags(attrs, **options.extract!(:disabled, :text_value, :close_on_select))
          content_tag(:div, row_attributes(attrs, options, described)) do
            safe_join([item_indicator(:check, family_style.css(:indicator_check), :checkbox),
                       row_content(capture(&), shortcut, described)])
          end
        end

        # Builds the non-interactive heading row.
        def label_part(inset: false, **options, &)
          attrs = {
            "data-slot" => "#{family_slot_prefix}-label",
            "class" => family_style.css(:label, class: options.delete(:class))
          }
          attrs["data-inset"] = "true" if inset
          content_tag(:div, Poetry::Core::HTML::Attributes.merged(attrs, options)) { capture(&) }
        end

        # Builds the role=separator rule.
        def separator_part(**options)
          attrs = {
            "data-slot" => "#{family_slot_prefix}-separator", "role" => "separator",
            "aria-orientation" => "horizontal",
            "class" => family_style.css(:separator, class: options.delete(:class))
          }
          content_tag(:div, nil, Poetry::Core::HTML::Attributes.merged(attrs, options))
        end
      end

      # role=group semantic grouping between separators - the same item
      # union, one level down.
      #
      # @api private
      class Group < Poetry::Core::Component
        internal_component!
        include ItemSlots

        # A group with its text direction.
        def initialize(dir: nil, **extra_attributes)
          super(extra_attributes)
          @dir = dir
        end

        # Raises when the group has no items.
        def before_render
          raise ArgumentError, "#{family_name} group requires at least one item" unless items?
        end

        # Renders the group with its items, labelled when it has a label.
        def call
          attrs = { "data-slot" => "#{family_slot_prefix}-group", "role" => "group" }
          attrs["aria-labelledby"] = label_id if @labelled
          content_tag(:div, Poetry::Core::HTML::Attributes.merged(attrs, html_attributes)) { safe_join(items) }
        end

        private

        # A label inside a group names the group (aria-labelledby) and is
        # aria-hidden, so its text is not read a second time as a stray child
        # of the menu; a label outside any group stays plain text.
        def label_part(**, &)
          @labelled = true
          super("id" => label_id, "aria-hidden" => "true", **, &)
        end

        # The stable id the label id derives from.
        def group_id
          @group_id ||= poetry_instance_id("poetry-#{family_slot_prefix}-group")
        end

        # The label's id.
        def label_id
          "#{group_id}-label"
        end

        # A described row's ids hang from the group's own id.
        def level_id
          group_id
        end

        # The menu's text direction.
        def menu_dir
          @dir
        end
      end

      # role=group scoping the single-select value for its radio items -
      # radio items exist only through this group; duplicate values raise.
      #
      # @api private
      class RadioGroup < Poetry::Core::Component
        internal_component!
        include Helpers

        # The group's selected value.
        attr_reader :group_value

        renders_many :radio_items,
                     doc: "One role=menuitemradio row; value: must be unique within the group. description: puts " \
                          "a line under the row's label, as on with_item.",
                     renders: lambda { |value:, disabled: false, text_value: nil, close_on_select: nil,
                                            shortcut: nil, description: nil, **options, &block|
                       key = value.to_s
                       unless @seen_values.add?(key)
                         raise ArgumentError, "duplicate #{family_name} radio value #{key.inspect} - values must be " \
                                              "unique within their radio group"
                       end

                       checked = !group_value.nil? && key == group_value
                       described = row_description(description)
                       row_classes = row_class(described, options.delete(:class))
                       attrs = {
                         "data-slot" => "#{family_slot_prefix}-radio-item", "role" => "menuitemradio",
                         "tabindex" => "-1", "data-poetry-collection-item" => "", "data-value" => key,
                         "aria-checked" => checked.to_s, (checked ? "data-checked" : "data-unchecked") => "",
                         "class" => family_style.css(:radio_item, class: row_classes)
                       }.merge(item_action_attributes)
                       apply_item_flags(attrs, disabled:, text_value:, close_on_select:)
                       content_tag(:div, row_attributes(attrs, options, described)) do
                         safe_join([item_indicator(:circle, family_style.css(:indicator_circle), :radio),
                                    row_content(capture(&block), shortcut, described)])
                       end
                     }

        # A radio group with its selected value.
        def initialize(value: nil, **extra_attributes)
          super(extra_attributes)
          @group_value = value&.to_s
          @seen_values = Set.new
        end

        # Raises when the group has no radio items.
        def before_render
          raise ArgumentError, "#{family_name} radio group requires at least one with_radio_item" unless radio_items?
        end

        # Renders the radio group with its items and value.
        def call
          attrs = { "data-slot" => "#{family_slot_prefix}-radio-group", "role" => "group", "data-value" => group_value }
          content_tag(:div, Poetry::Core::HTML::Attributes.merged(attrs, html_attributes)) { safe_join(radio_items) }
        end

        private

        # A described row's ids hang from an id of the radio group's own.
        def level_id
          @level_id ||= poetry_instance_id("poetry-#{family_slot_prefix}-radio-group")
        end

        private :group_value
      end

      # A submenu scope - its own positioning instance (trigger anchors
      # content; side flips under RTL) around the same item union, recursively.
      #
      # @api private
      class Sub < Poetry::Core::Component
        internal_component!
        include ItemSlots

        renders_one :trigger,
                    doc: "role=menuitem in the PARENT's collection + aria wiring to its own sub-content; the " \
                         "trailing chevron ships built in (flips via logical ml-auto under RTL).",
                    renders: lambda { |inset: false, disabled: false, text_value: nil, **options, &block|
                      # The submenu is labelled by its trigger's id, so an id
                      # the caller gives is taken here and both say it.
                      @trigger_id = (options.delete(:id) || options.delete("id")).presence
                      attrs = {
                        "id" => trigger_id, "data-slot" => "#{family_slot_prefix}-sub-trigger", "role" => "menuitem",
                        "tabindex" => "-1", "data-poetry-collection-item" => "",
                        "aria-haspopup" => "menu", "aria-expanded" => "false", "aria-controls" => content_id,
                        "class" => family_style.css(:sub_trigger, class: options.delete(:class))
                      }.merge(sub_trigger_stimulus_attributes)
                      apply_item_flags(attrs, inset:, disabled:, text_value:)
                      content_tag(:div, Poetry::Core::HTML::Attributes.merged(attrs, options)) do
                        safe_join([capture(&block), chevron])
                      end
                    }

        # content_class: is the sub-panel's class merge seam (with_sub(content_class: "w-40")).
        def initialize(dir: nil, content_class: nil, **extra_attributes)
          super(extra_attributes)
          @dir = dir
          @content_class = content_class
        end

        # Raises without a trigger or items.
        def before_render
          raise ArgumentError, "#{family_name} sub requires with_trigger (the sub-menu item)" unless trigger?
          raise ArgumentError, "#{family_name} sub requires at least one item" unless items?
        end

        # Renders the sub-menu: its trigger and content.
        def call
          content_tag(:div, sub_attributes) { safe_join([trigger, sub_content]) }
        end

        # The trigger's id, which the submenu is labelled by: the caller's
        # id: on with_trigger, else a server-stable one.
        def trigger_id
          @trigger_id ||= "#{instance_id}-trigger"
        end

        # The content's id.
        def content_id
          "#{instance_id}-content"
        end

        private

        # The menu's text direction.
        def menu_dir
          @dir
        end

        # Whether the text direction is right to left.
        def rtl?
          @dir == :rtl
        end

        # The server-stable id the trigger and content ids derive from.
        def instance_id
          @instance_id ||= poetry_instance_id("poetry-#{family_slot_prefix}-sub")
        end

        # The sub-menu wrapper's attributes with its popper wiring, opening to the reading side.
        def sub_attributes
          attrs = { "data-slot" => "#{family_slot_prefix}-sub" }.merge(
            stimulus_attributes(:popper) do |popper|
              popper.register_controller
              popper.with_value(:side, rtl? ? :left : :right)
              popper.with_value(:align, :start)
            end
          )
          Poetry::Core::HTML::Attributes.merged(attrs, html_attributes)
        end

        # The sub-menu's content: a hidden menu labelled by its trigger.
        def sub_content
          attrs = {
            "id" => content_id, "role" => "menu", "aria-orientation" => "vertical",
            "aria-labelledby" => trigger_id, "tabindex" => "-1",
            "data-slot" => "#{family_slot_prefix}-sub-content", "data-closed" => "", "hidden" => true,
            "class" => family_style.css(:sub_content, class: @content_class)
          }.merge(stimulus_attributes(:popper) { |popper| popper.with_target(:content) })
          content_tag(:div, attrs) { safe_join(items) }
        end

        # The sub-menu trigger's wiring: hover enter and leave, click open, and the popper anchor.
        def sub_trigger_stimulus_attributes
          stimulus_attributes(:menu, :popper) do |menu, popper|
            menu.with_action(:sub_enter, on: :pointerenter)
            menu.with_action(:sub_leave, on: :pointerleave)
            menu.with_action(:open_sub, on: :click)
            popper.with_target(:anchor)
          end
        end

        # The sub-menu's chevron icon.
        def chevron
          render(Icon::Component.new(name: :"chevron-right", class: family_style.css(:sub_indicator)))
        end
      end
    end
  end
end
