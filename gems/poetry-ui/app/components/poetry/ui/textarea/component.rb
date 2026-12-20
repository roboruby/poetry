# frozen_string_literal: true

module Poetry
  module Ui
    # Multiline free-text inputs.
    module Textarea
      # A multiline free-text input: the native <textarea> with the
      # library's styling and zero JS. It auto-grows with its content via
      # CSS (the field-sizing-content property); browsers without support
      # keep the rows:/minimum-height sizing plus the native resize
      # handle. Label pairing, description wiring, and error state flow
      # in from the Field/FormBuilder layer - use Input for single-line
      # text.
      #
      # @example A free-text field
      #   render Poetry::Ui::Textarea::Component.new(name: "bio", rows: 4,
      #                                              placeholder: "Tell us about yourself")
      class Component < Poetry::Core::Component
        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Wire through Field/FormBuilder (control_attributes) - never hand-write the aria plumbing.",
          "Placeholder is NOT a label - pair with Label/Field always.",
          "Use Textarea for free text; Input for single-line; do not bolt a JS autosizer on " \
          "(auto-grow is CSS).",
          "Do not set native required - required flows as aria-required via Field."
        ].freeze

        option :name, :string, doc: "The submitted field name."
        option :value, :string, doc: "The initial text, rendered as the element's content."
        option :placeholder, :string, doc: "Hint text shown while empty - never a substitute for a label."
        option :rows, :integer,
               doc: "The visual rows in a browser without CSS auto-grow. Under auto-grow (field-sizing: " \
                    "content) the field sizes to its text and rows sets no height: give it a floor with " \
                    "class: \"min-h-24\"."
        option :disabled, :boolean, default: false, doc: "Disables the control and forwards to the native element."
        option :invalid, :boolean, default: false,
                                   doc: "Marks the field errored (aria-invalid + the destructive ring); set by " \
                                        "Field/FormBuilder from model errors."

        part "textarea", "The <textarea> element itself - value renders as content; " \
                         "auto-grow is the field-sizing-content CSS property, zero JS"

        # The problems a host can meet with it, on its docs page and in its full contract.
        troubleshoot "`rows: 4` still renders a one-line field.",
                     "The field grows with its text (CSS `field-sizing: content`), and under that `rows` sets no " \
                     "height. Give it a floor with a minimum height, `class: \"min-h-24\"`, and a ceiling with " \
                     "`max-h-*` when long text should scroll. `rows` still sizes the field in a browser without " \
                     "`field-sizing`."

        # Renders the textarea with its value as content.
        # @api private
        def call
          # value as CONTENT (escaped by content_tag - the </textarea>
          # injection surface).
          content_tag(:textarea, value, **root_attributes)
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          attrs = {}
          attrs["name"] = name if name.present?
          attrs["placeholder"] = placeholder if placeholder.present?
          attrs["rows"] = rows
          attrs["disabled"] = true if disabled
          attrs["aria-invalid"] = true if invalid
          super(attrs)
        end
      end
    end
  end
end
