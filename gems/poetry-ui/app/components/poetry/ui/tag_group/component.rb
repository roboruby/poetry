# frozen_string_literal: true

module Poetry
  module Ui
    # Chip collections a person removes from, selects in, or both.
    module TagGroup
      # A collection of chips - recipients, filters, labels - that a
      # person removes, selects, or both.
      # The group is one Tab stop with grid semantics: arrow keys move
      # between tags, Delete/Backspace removes the focused tag, each
      # chip's remove button removes exactly its own, and focus recovers
      # to a neighbor after a removal. With name: the group is a form
      # value - one hidden name[] input submits per tag. Removal is
      # cancelable via the poetry:tag-group:remove event, so a server
      # (Turbo) re-render can own it instead. A tag with href: is a link
      # tag: its text is the link and Enter on the focused tag follows it.
      # with_empty is what the group shows while it holds no tag, the
      # moment the last one is removed included.
      #
      # selection_mode: :single or :multiple lets a person select tags: a
      # click, Space or Enter toggles the tag, and in :single a second
      # press clears it. selected: lists the values rendered selected, and
      # selection_name: posts them through one visually hidden native
      # checkbox per tag. Without it the selection lives in the rows'
      # data-selected and aria-selected, and the page hears
      # poetry:tag-group:selection-change. A link tag is never selected.
      #
      # label: is required - it names the grid for assistive tech. A
      # TagGroup's selection is a choice among items that exist, in a grid
      # a screen reader walks, and it can post. A row of pressed buttons
      # that holds interface state and posts nothing is ToggleGroup, and
      # picking from a list that is not all on screen is Combobox multiple.
      #
      # @example Removable recipients that submit as recipients[]
      #   render Poetry::Ui::TagGroup::Component.new(label: "Recipients", name: "recipients") do |group|
      #     group.with_tag(value: "ada", label: "Ada")
      #     group.with_tag(value: "grace", label: "Grace")
      #   end
      # @example Filter chips a person selects, posted as status[]
      #   render Poetry::Ui::TagGroup::Component.new(label: "Status", selection_mode: :multiple,
      #                                              selected: params[:status], selection_name: "status") do |group|
      #     group.with_tag(value: "open", label: "Open", removable: false)
      #     group.with_tag(value: "mine", label: "Assigned to me", removable: false)
      #   end
      class Component < Poetry::Core::Component
        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Removable chips are a TagGroup - never hand-rolled badges with x buttons; removal " \
          "keyboard (Delete/Backspace), focus recovery, and the live region ride the controller.",
          "label: is REQUIRED (the grid's accessible name, rendered as a caption span).",
          "name: turns the group into a form value - one hidden <name>[] input per tag " \
          "submits; removing a tag removes its input.",
          "Removal is cancelable: listen for poetry:tag-group:remove and preventDefault to " \
          "own the removal server-side (Turbo re-render).",
          "selection_mode: :single or :multiple makes the tags selectable - a click, Space or " \
          "Enter toggles a tag (:single keeps at most one, and pressing it again clears it), and " \
          "selected: lists the values rendered selected. Never set data-selected on a tag by hand: " \
          "nothing toggles it and assistive technology hears nothing.",
          "selection_name: posts the selection through one visually hidden native checkbox per tag " \
          "(selection_name, or selection_name[] with :multiple); nothing posts while no tag is " \
          "selected, and a disabled tag posts no selection. Without it the selection lives in the " \
          "rows' data-selected and aria-selected, and the page hears " \
          "poetry:tag-group:selection-change ({ values, selected, deselected }).",
          "A TagGroup's selection is a choice among items that exist, in a grid a screen reader " \
          "walks, and it can post. A ToggleGroup is a row of pressed buttons that holds interface " \
          "state and posts nothing; picking from a list that is not all on screen is still " \
          "Combobox multiple.",
          "A tag that leads somewhere takes href: - its text renders as a link and Enter on the " \
          "focused tag follows it; never wrap a tag's block in your own <a>. A link tag is never " \
          "selected.",
          "with_empty is what the group shows with no tag (rendered always, shown only while " \
          "no tag remains, so a removal that empties the group shows it)."
        ].freeze

        # The closed vocabulary of the selection mode.
        SELECTION_MODES = %i[none single multiple].freeze

        renders_one :empty,
                    doc: "What the group shows while it holds no tag (\"No topics yet\"). Rendered whenever given " \
                         "and hidden while any tag remains, so it shows when the last tag is removed. Without it " \
                         "an empty group shows nothing."

        renders_many :tags,
                     doc: "Declares one chip. value: is its identity (and form value); label: is the accessible " \
                          "name and the visible text when no block is given; removable: false drops the remove " \
                          "button, and Delete and Backspace then leave the tag; href: makes it a link tag (its " \
                          "text is the link, Enter on the tag follows it). " \
                          "In a group that selects, the group's selected: says which tags render selected; a " \
                          "link tag is never selected and a disabled tag cannot be toggled.",
                     renders: lambda { |value:, label: nil, disabled: false, removable: true, **options, &block|
                       tag_row(value: value, label: label, disabled: disabled, removable: removable, **options, &block)
                     }

        # Both controllers declare on the grid element: roving-focus owns
        # the arrow keys, with the group's own keydown (removal keys, and
        # Space and Enter in a group that selects) layered on the same
        # event. A group that selects also hears a click on the grid: one
        # action for every tag, so a tag streamed in needs no wiring.
        use_stimulus do
          on :grid do
            controller :tag_group do
              register
              value :selection_mode, if: :selectable?
              value :selected_label, from: :selected_count_label, if: :selectable?
              action :keydown, on: :keydown
              action :select, on: :click, if: :selectable?
            end
            behavior :roving_focus, orientation: :horizontal, loop: true
          end
          on :remove do
            controller(:tag_group) { action :remove, on: :click }
          end
        end

        option :name, :string, doc: "Makes the group a form value: one hidden <name>[] input submits per tag."
        option :label, :string, required: true, doc: "The grid's accessible name, rendered as a caption span. Required."
        option :described_by, :string,
               doc: "Space-separated hint/error ids for the GRID (the labelled element) - a raw aria-describedby in " \
                    "html_attributes would land on the outer wrapper div, unassociated for AT."
        option :selection_mode, :symbol, default: :none,
                                         doc: "Whether a person can select tags: :none (they cannot), :single (at " \
                                              "most one; pressing it again clears it) or :multiple (each tag " \
                                              "toggles on its own). A click, Space or Enter toggles a tag; a link " \
                                              "tag (href:) is never selected."
        option :selected, :list, default: -> { [] },
                                 doc: "The values of the tags rendered selected. :single reads the first. A value " \
                                      "that names no tag, or names a link tag, selects nothing. ArgumentError with " \
                                      "selection_mode: :none."
        option :selection_name, :string,
               doc: "Posts the selection: each tag that can be selected carries a visually hidden native checkbox, " \
                    "checked while the tag is selected, named selection_name (:single) or selection_name[] " \
                    "(:multiple). Nothing posts while no tag is selected. A disabled tag's checkbox is disabled, so " \
                    "a disabled tag rendered selected shows selected and posts nothing. ArgumentError with " \
                    "selection_mode: :none."

        validates :selection_mode, inclusion: { in: SELECTION_MODES }

        part "tag-group", "The labelled wrapper - caption span + grid stack here"
        part "tag-group-label", "The caption span (label:), wired via aria-labelledby (a grid " \
                                "is not a labelable form control - never a <label>)"
        part "tag-group-grid", "The tag collection (role=grid; role=group + the tab stop when " \
                               "empty) - roving focus, removal keys, the selection keys and click, " \
                               "and the focus-scoped live region ride here",
             states: {
               "data-empty" => "no tags remain (controller-kept after removals)"
             }
        part "tag-group-tag", "One chip (role=row > gridcell): content, the remove button, " \
                              "in form mode the hidden name[] input, and with selection_name: the " \
                              "checkbox that posts its selection",
             states: {
               "data-disabled" => "the tag is disabled (skipped by arrows, removal and selection; " \
                                  "aria-disabled is its twin for assistive technology)",
               "data-selected" => "the tag is selected (bare presence; aria-selected is its twin for " \
                                  "assistive technology) - in a group that selects",
               "data-value" => { condition: "always - the tag's value (the remove and selection events' " \
                                            "detail and the inputs' value)" }
             }
        part "tag-group-selection-input", "The visually hidden native checkbox that posts a tag's " \
                                          "selection (selection_name: only) - checked while the tag " \
                                          "is selected, disabled with its tag"
        part "tag-group-remove", "The per-tag remove button - tabbable (Tab steps from the " \
                                 "row into it), removes exactly its own tag"
        part "tag-group-link", "A link tag's text (href:) - an <a> off the tab order: the tag " \
                               "is the stop and Enter on it follows the link; a disabled tag " \
                               "renders its text bare"
        part "tag-group-empty", "with_empty's content, inside the grid after the tags - hidden " \
                                "while the grid holds a tag (read from the rows with :has, so a " \
                                "removal or a streamed tag moves it)"

        # Raises without a label, and for a selection handed to a group
        # that does not select.
        # @api private
        def before_render
          raise ArgumentError, "TagGroup requires label: (the grid's accessible name)" if label.blank?
          return if selectable?

          if selected.any?
            raise ArgumentError, "TagGroup selected: needs selection_mode: :single or :multiple - " \
                                 "there is no selection to render"
          end
          return if selection_name.blank?

          raise ArgumentError, "TagGroup selection_name: needs selection_mode: :single or :multiple - " \
                               "there is no selection to post"
        end

        # One instance id (ladder: caller id -> key -> random); every
        # inner id derives from it - so a keyed group's label AND rows are
        # all morph-stable, and rows never touch a group-level allocator.
        # @api private
        def instance_id
          @instance_id ||= poetry_instance_id("poetry-tag-group")
        end

        # The label's id.
        # @api private
        def label_id
          "#{instance_id}-label"
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          super({ "class" => css })
        end

        # The grid's attributes: its role, label, live region and wiring.
        # @api private
        def grid_attributes
          attrs = {
            "role" => tags.any? ? "grid" : "group",
            "aria-labelledby" => label_id,
            **(described_by.present? ? { "aria-describedby" => described_by } : {}),
            # Polite only while focus is within (controller-flipped): SRs
            # hear tags added mid-work without spam from elsewhere.
            "aria-live" => "off",
            "aria-atomic" => "false",
            "aria-relevant" => "additions"
          }
          attrs = element_attributes(:grid, attrs)
          attrs["data-empty"] = "" if tags.none?
          attrs["tabindex"] = "0" if tags.none?
          # A grid's attribute, never a group's: an empty grid is a group.
          attrs["aria-multiselectable"] = "true" if selection_mode == :multiple && tags.any?
          element_attributes(attrs, stimulus: :grid)
        end

        # Built here (not in the template) so the slot lambda can compose
        # the full row - content, remove button, hidden input, selection
        # checkbox - around the consumer's block. href: arrives among the
        # slot's options.
        # @api private
        def tag_row(value:, label:, disabled:, removable:, href: nil, **options, &)
          # Rows are the reorderable collection: identity derives from
          # value: (the collection contract - unique within the group),
          # namespaced under the group's instance id so two groups with
          # the same tag values never collide.
          row_id = options[:id].presence ||
                   "#{instance_id}-tag-#{Poetry::Core::StableId.key_token(value) || SecureRandom.hex(8)}"
          attrs = {
            "id" => row_id, "role" => "row", "data-slot" => "tag-group-tag",
            "data-value" => value, "data-poetry-collection-item" => "",
            "aria-label" => label || value.to_s,
            "tabindex" => "-1", "class" => css(:tag)
          }
          # A disabled tag says so to assistive technology as well as to
          # the controller and the theme (data-disabled).
          if disabled
            attrs["aria-disabled"] = "true"
            attrs["data-disabled"] = ""
          end
          # A tag that can be selected wears the selectable look on top of
          # the tag's own, so a group that does not select keeps the class
          # it always had. Whether selected: names the tag is read only
          # for a tag that takes part in the selection.
          selects = selects_tag?(href: href, disabled: disabled)
          named = selected_values.include?(value.to_s)
          posts = selects && selection_name.present?
          attrs["class"] = "#{css(:tag)} #{css(:selectable)}" if selects

          # Caller options ride along (they were silently discarded before);
          # data-value is RESERVED - the row's collection identity comes
          # from value:, written last, so any caller spelling loses. So is
          # the selection in a group that selects.
          merged = Poetry::Core::HTML::Attributes.merged(attrs, options.except(:id))
          merged["data-value"] = value
          mark_selection(merged, selects: selects, selected: named) if selectable?

          content_tag(:div, merged) do
            content_tag(:span, { "role" => "gridcell", "class" => css(:cell) }) do
              safe_join([
                tag_text(label: label, value: value, href: href, disabled: disabled, &),
                (remove_button(row_id, disabled: disabled) if removable),
                (hidden_input(value) if name.present?),
                (selection_input(value, selected: named, disabled: disabled) if posts)
              ].compact)
            end
          end
        end

        # What the grid shows while it holds no tag: rendered whenever
        # with_empty is given and hidden by its classes while any tag
        # remains, so it shows again when the last tag is removed. Nothing
        # without the slot.
        # @api private
        def empty_part
          return unless empty?

          content_tag(:div, empty, "data-slot" => "tag-group-empty", "class" => css(:empty))
        end

        private

        # A tag's visible text. label: doubles as the visible content when
        # no block is given (the builder's model-array path renders
        # text-only), and the value stands in for a label, as it does in
        # the row's accessible name. With href: the text is the tag's link,
        # off the tab order (the row is the stop, Enter on it follows the
        # link); a disabled tag keeps its text bare, as no link.
        def tag_text(label:, value:, href:, disabled:, &block)
          text = block ? capture(&block) : (label || value).to_s
          return text if href.blank? || disabled

          content_tag(:a, text, "href" => href, "tabindex" => "-1", "data-slot" => "tag-group-link",
                                "class" => css(:link))
        end

        # One tag's remove button, labelled by itself and its row.
        def remove_button(row_id, disabled:)
          button_id = "#{row_id}-remove"
          attrs = {
            "type" => "button", "id" => button_id,
            "data-slot" => "tag-group-remove", "class" => css(:remove),
            # labelledby chains button -> row: "Remove, <tag name>".
            "aria-label" => t("poetry.tag_group.remove"),
            "aria-labelledby" => "#{button_id} #{row_id}"
          }
          attrs["disabled"] = "" if disabled

          content_tag(:button, attrs.merge(stimulus_attributes_for(:remove))) do
            render(Icon::Component.new(name: :x))
          end
        end

        # A hidden input carrying one tag value.
        def hidden_input(value)
          tag.input(type: "hidden", name: "#{name}[]", value: value)
        end

        # Whether a person can select tags in this group.
        def selectable?
          %i[single multiple].include?(selection_mode)
        end

        # The values rendered selected: every one of selected: in
        # :multiple, the first alone in :single.
        def selected_values
          selection_mode == :single ? selected.first(1) : selected
        end

        # Whether a tag takes part in the selection: every tag of a group
        # that selects but a link tag, whose press follows its link. A
        # disabled tag renders its text bare, as no link, so it does.
        def selects_tag?(href:, disabled:)
          selectable? && (href.blank? || disabled)
        end

        # A row's selection in a group that selects is the group's word
        # (selected:), written after the caller's options as data-value
        # is: a caller's data-selected or aria-selected loses, and a link
        # tag carries neither.
        def mark_selection(attrs, selects:, selected:)
          attrs.delete("data-selected")
          attrs.delete("aria-selected")
          return unless selects

          attrs["aria-selected"] = selected.to_s
          attrs["data-selected"] = "" if selected
        end

        # The visually hidden native checkbox that posts one tag's
        # selection: checked while the tag is selected, and disabled with
        # its tag, so a disabled tag posts nothing. :multiple posts a list.
        def selection_input(value, selected:, disabled:)
          field = selection_mode == :multiple ? "#{selection_name}[]" : selection_name
          tag.input(type: "checkbox", name: field, value: value, checked: selected, disabled: disabled,
                    "data-slot": "tag-group-selection-input", "aria-hidden": true, tabindex: "-1",
                    class: css(:selection_input))
        end

        # The localized count-announcement template.
        def selected_count_label = t("poetry.tag_group.selected_count")

        private :instance_id, :label_id, :grid_attributes, :tag_row, :empty_part
      end
    end
  end
end
