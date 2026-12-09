# frozen_string_literal: true

module Poetry
  module Ui
    # Removable-chip collections.
    module TagGroup
      # A collection of removable chips - recipients, filters, labels.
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
      # label: is required - it names the grid for assistive tech. Tags
      # here are removal-only: toggling fixed choices is ToggleGroup,
      # picking from options is Combobox multiple.
      #
      # @example Removable recipients that submit as recipients[]
      #   render Poetry::Ui::TagGroup::Component.new(label: "Recipients", name: "recipients") do |group|
      #     group.with_tag(value: "ada", label: "Ada")
      #     group.with_tag(value: "grace", label: "Grace")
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
          "Choosing from options is Combobox multiple; toggling fixed choices is ToggleGroup - " \
          "a TagGroup holds items that exist until removed.",
          "A tag that leads somewhere takes href: - its text renders as a link and Enter on the " \
          "focused tag follows it; never wrap a tag's block in your own <a>.",
          "with_empty is what the group shows with no tag (rendered always, shown only while " \
          "no tag remains, so a removal that empties the group shows it)."
        ].freeze

        renders_one :empty,
                    doc: "What the group shows while it holds no tag (\"No topics yet\"). Rendered whenever given " \
                         "and hidden while any tag remains, so it shows when the last tag is removed. Without it " \
                         "an empty group shows nothing."

        renders_many :tags,
                     doc: "Declares one chip. value: is its identity (and form value); label: is the accessible " \
                          "name and the visible text when no block is given; removable: false drops the remove " \
                          "button; href: makes it a link tag (its text is the link, Enter on the tag follows it).",
                     renders: lambda { |value:, label: nil, disabled: false, removable: true, **options, &block|
                       tag_row(value: value, label: label, disabled: disabled, removable: removable, **options, &block)
                     }

        # Both controllers declare on the grid element: roving-focus owns
        # the arrow keys, with the group's own keydown (removal keys)
        # layered on the same event.
        use_stimulus do
          on :grid do
            controller :tag_group do
              register
              action :keydown, on: :keydown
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

        part "tag-group", "The labelled wrapper - caption span + grid stack here"
        part "tag-group-label", "The caption span (label:), wired via aria-labelledby (a grid " \
                                "is not a labelable form control - never a <label>)"
        part "tag-group-grid", "The tag collection (role=grid; role=group + the tab stop when " \
                               "empty) - roving focus, removal keys, and the focus-scoped " \
                               "live region ride here",
             states: {
               "data-empty" => "no tags remain (controller-kept after removals)"
             }
        part "tag-group-tag", "One chip (role=row > gridcell): content, the remove button, " \
                              "and - in form mode - the hidden name[] input",
             states: {
               "data-disabled" => "the tag is disabled (skipped by arrows and removal; " \
                                  "aria-disabled is its twin for assistive technology)",
               "data-value" => { condition: "always - the tag's value (the remove event's " \
                                            "detail and the hidden input's value)" }
             }
        part "tag-group-remove", "The per-tag remove button - tabbable (Tab steps from the " \
                                 "row into it), removes exactly its own tag"
        part "tag-group-link", "A link tag's text (href:) - an <a> off the tab order: the tag " \
                               "is the stop and Enter on it follows the link; a disabled tag " \
                               "renders its text bare"
        part "tag-group-empty", "with_empty's content, inside the grid after the tags - hidden " \
                                "while the grid holds a tag (read from the rows with :has, so a " \
                                "removal or a streamed tag moves it)"

        # Raises without a label.
        # @api private
        def before_render
          raise ArgumentError, "TagGroup requires label: (the grid's accessible name)" if label.blank?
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
          element_attributes(attrs, stimulus: :grid)
        end

        # Built here (not in the template) so the slot lambda can compose
        # the full row - content, remove button, hidden input - around the
        # consumer's block. href: arrives among the slot's options.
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

          # Caller options ride along (they were silently discarded before);
          # data-value is RESERVED - the row's collection identity comes
          # from value:, written last, so any caller spelling loses.
          merged = Poetry::Core::HTML::Attributes.merged(attrs, options.except(:id))
          merged["data-value"] = value

          content_tag(:div, merged) do
            content_tag(:span, { "role" => "gridcell", "class" => css(:cell) }) do
              safe_join([
                tag_text(label: label, value: value, href: href, disabled: disabled, &),
                (remove_button(row_id, disabled: disabled) if removable),
                (hidden_input(value) if name.present?)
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

        private :instance_id, :label_id, :grid_attributes, :tag_row, :empty_part
      end
    end
  end
end
