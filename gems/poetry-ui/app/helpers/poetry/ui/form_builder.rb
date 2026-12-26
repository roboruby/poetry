# frozen_string_literal: true

module Poetry
  module Ui
    # The poetry FormBuilder - the model-truth end of the error
    # quartet: `form.field(:email)` renders a Field wrapping an Input with
    # everything derived from the object, never hand-wired:
    #
    #   label    from human_attribute_name (Rails i18n)
    #   value    from the object
    #   error    from object.errors (auto-flow)
    #   required from the model's presence validators (-> aria-required
    #            only - the label-station rule; never the native attribute)
    #   ids/aria field_id + aria-describedby via Field#control_attributes
    #
    # Usage: form_with(model:, builder: Poetry::Ui::FormBuilder).
    class FormBuilder < ActionView::Helpers::FormBuilder
      include TypeInference

      # The agent-facing rules: flow into the registry's form_builder
      # section and llms.txt's Forms section.
      AGENT_RULES = [
        "Model-bound forms use form_with(model:, builder: Poetry::Ui::FormBuilder) - inside " \
        "them, ALWAYS the builder methods, never bare components (the builder derives label/" \
        "value/error/required/aria from the object).",
        "f.input(:attribute) is the default call - the type is inferred (attachment -> file, " \
        "AR enum -> select, column type, name heuristics); as: overrides it.",
        "f.association(:company) reflects the association - belongs_to renders a Combobox on " \
        "the foreign key, has_many the select-all checkbox group on singular_ids.",
        "Validations become attributes: presence -> aria-required (NEVER native required), " \
        "length -> maxlength/minlength, numericality -> min/max/step; f.input(required: true/false) " \
        "overrides the presence inference (aria only). A decimal or float column's number field takes " \
        "any fraction (step: :any) unless its validator allows integers only.",
        "Labels resolve from Rails' helpers.label.* i18n, then poetry_form.labels/simple_form.labels, " \
        "then human_attribute_name (a model-less form humanizes the method); hints and placeholders " \
        "from helpers.placeholder.*, then poetry_form.*/simple_form.*. Pass label:/hint:/placeholder: " \
        "to override on any builder method, label: false to drop the visible label, aria_label: " \
        "for an accessible name alone.",
        "Model-less forms work: form_with(url:, scope:) renders every builder method with labels " \
        "from the scope's i18n or the method name and empty values; false and 0 survive as values " \
        "on a model (a tristate select shows No).",
        "Every builder field renders a Field, so wiring tests assert on its parts: the label is " \
        "data-slot=field-label, the hint data-slot=field-description, the error data-slot=field-error, " \
        "with the control inside (never a bare hint or description slot).",
        "f.submit renders a poetry Button named commit with its label as the value (params[:commit], " \
        "Rails' own name; f.button is named button); f.fieldset(legend:)/f.group lay out sections; " \
        "boolean f.input, f.check_box and f.switch render the horizontal Field with the visible " \
        "label (switch: true -> the setting row); f.file_input flips the form to multipart and " \
        "seats its block beside the control (the preview).",
        "Apps on simple_form: add poetry-simple_form instead of rewriting views - " \
        "Poetry::SimpleForm.activate! maps every simple_form type onto this builder (poetry-only " \
        "controls via as: :switch/:slider/:otp/:sensitive/:tag_group/:date_picker/:calendar/" \
        ":combobox/:autocomplete/:native_select; poetry: options merge last). The bridge is the " \
        "migration path, form_with(builder:) the end state."
      ].freeze

      # One-line summaries of the builder methods, projected into the
      # registry's form_builder section (keys group related methods). The
      # docblocks carry the fuller human reference for the same methods;
      # FormBuilderDocsTest gates the pair against drifting apart.
      METHOD_SUMMARIES = {
        "input" => "the inferred entrypoint: type from as:/attachments/enums/column/name",
        "association" => "reflection-derived: belongs_to -> Combobox(fk), has_many -> checkbox group(_ids)",
        "field" => "Field-wrapped Input/Textarea (as: :textarea; orientation:/hint_position: pass through)",
        "check_box / switch" => "toggles in the horizontal Field (Rails check_box arity; switch = role=switch)",
        "radio_group" => "collection_radio_buttons-equivalent on RadioGroup ([value, label] pairs, or a block " \
                         "of group.with_item calls for a description:, a disabled item or a choice card)",
        "checkbox_group" => "collection_check_boxes-equivalent on the select-all group (ONE clearing hidden; " \
                            "value_method:/label_method:/checked:; errors mark every box aria-invalid)",
        "poetry_select / poetry_combobox" => "the rich pickers (Rails choice shapes; multiple: takes a list - " \
                                             "select joins the labels, combobox shows chips)",
        "native_select" => "the styled native <select> (zero JS)",
        "slider / otp_field / number_field / date_field / time_field / file_input" =>
          "dedicated Field-wrapped controls (file_input: multipart form, block = the preview seat)",
        "search_field / sensitive_input / autocomplete / tag_group / date_picker / calendar" =>
          "the poetry-only control mappings",
        "submit / button" => "poetry Buttons (type submit; submit is named commit; loading: opt-in)",
        "fieldset / group" => "layout frames yielding the builder"
      }.freeze

      # The registry's form_builder section (consumed by LlmsText's Forms
      # section, the MCP server, and skills - boot-free from the committed
      # registry).
      def self.registry_section
        {
          "rules" => AGENT_RULES,
          "methods" => METHOD_SUMMARIES,
          "input_types" => (INPUT_DISPATCH.keys + TYPED_FIELDS + %i[boolean switch enum]).map(&:to_s)
        }
      end

      # One field entrypoint for field-shaped controls: as: :input (the
      # default, with type:) or as: :textarea (rows: passes through) -
      # Own-line controls slot in as as: values; group-shaped
      # controls get dedicated methods (radio_group, slider, otp_field).
      # label: overrides the Field label (false drops it), aria_label:
      # names the control alone, placeholder: overrides the i18n chain.
      def field(method, as: :input, hint: nil, **input_options)
        # tool_description: - the declarative WebMCP parameter override
        # (the label describes the parameter otherwise).
        if input_options.key?(:tool_description)
          input_options.merge!(Webmcp.param_attributes(input_options.delete(:tool_description)))
        end
        field_component = field_for(method, hint: hint,
                                            label: take_label!(input_options),
                                            orientation: input_options.delete(:orientation),
                                            hint_position: input_options.delete(:hint_position))
        resolve_placeholder!(method, input_options)
        control_options = {
          name: field_name(method),
          value: value_string(method),
          **input_options,
          **field_component.control_attributes.transform_keys(&:to_sym)
        }
        @template.render(field_component) do
          @template.render(
            if as == :textarea
              Textarea::Component.new(**control_options)
            else
              Input::Component.new(**control_options)
            end
          )
        end
      end

      # The f.check_box-equivalent (the toggle family's form story): name/id
      # derived, checked: from the object's attribute truthiness, "1"/"0"
      # plus the unchecked-hidden pair (ActionView::Helpers::Tags::CheckBox
      # parity incl. hidden-input-first ordering - the Checkbox component
      # renders the pair), inside the horizontal Field so the label is
      # visible (label: overrides it, label: false drops it, hint: and the
      # model's errors ride the Field) - the shape boolean f.input renders.
      def check_box(method, options = {}, checked_value = "1", unchecked_value = "0")
        boolean_input(method, checked_value: checked_value, unchecked_value: unchecked_value,
                              **options.transform_keys(&:to_sym))
      end

      # The same mapping wearing switch semantics (Rails has NO native
      # switch builder): role=switch announces on/off in the setting row;
      # use it for instant-effect settings, check_box for values staged
      # for submit.
      def switch(method, options = {}, checked_value = "1", unchecked_value = "0")
        boolean_input(method, switch: true, checked_value: checked_value, unchecked_value: unchecked_value,
                              **options.transform_keys(&:to_sym))
      end

      # The collection_radio_buttons-equivalent (the exclusive-choice
      # story): a Field wrapping a RadioGroup, items from the collection
      # ([[value, label], ...] pairs or bare values), value/label/error/
      # required derived from the object. Serialization is byte-identical
      # to collection_radio_buttons (one hidden native radio per item,
      # shared name; nothing submits when none is checked).
      #
      # A block of group.with_item calls gives an item what a pair cannot
      # say: its description:, disabled: or variant: :card. The collection
      # is then optional, and when both are given the block's items follow
      # the collection's.
      def radio_group(method, collection = nil, hint: nil, **options, &block)
        field_component = field_for(method, hint: hint, group: true, label: take_label!(options))
        @template.render(field_component) do
          @template.render RadioGroup::Component.new(
            name: field_name(method),
            value: value_string(method),
            required: required?(method),
            invalid: field_component.invalid?,
            # The group is named by the VISIBLE Field label via
            # aria-labelledby (in group_control_attributes) - never a
            # duplicated aria-label string that can drift from it.
            **group_control_attributes(field_component),
            **options.transform_keys(&:to_sym)
          ) do |group|
            collection&.each do |item|
              value, label = item.is_a?(Array) ? item : [item, item.to_s.humanize]
              group.with_item(value: value, label: label)
            end
            block&.call(group)
          end
        end
      end

      # The bounded-numeric story: form.slider(:volume) single (the Field
      # label names the thumb), form.slider(:price_range, range: true,
      # label: [...]) reads an Array[2] and submits name[] (params:
      # ["200", "800"] - Rails' own array convention); a String label:
      # is the Field label, an Array names the two thumbs. Field wraps for
      # hint/error; the describedby lands on each THUMB.
      def slider(method, range: false, hint: nil, **options)
        label = options.delete(:label)
        thumb_labels = label.is_a?(Array) ? label : nil
        field_component = field_for(method, hint: hint, group: true, label: thumb_labels ? nil : label)
        value = object_value(method)
        slider_options = {
          name: field_name(method),
          label: thumb_labels || options.delete(:aria_label) || field_component.label_text,
          invalid: field_component.invalid?,
          **group_control_attributes(field_component),
          **options.transform_keys(&:to_sym)
        }
        # The thumbs carry their own names (label: - a range REQUIRES two
        # distinct ones, which a group pointer would override); the Field
        # label is visual-only here, so drop the group aria-labelledby.
        slider_options.delete(:"aria-labelledby")
        describedby = slider_options.delete(:"aria-describedby")
        slider_options[:described_by] = describedby if describedby
        if range
          slider_options[:values] = Array(value).presence ||
                                    [slider_options.fetch(:min, 0), slider_options.fetch(:max, 100)]
        else
          slider_options[:value] = value
        end
        @template.render(field_component) do
          @template.render Slider::Component.new(**slider_options)
        end
      end

      # The verification-code story: form.otp_field(:code, length: 6) - a
      # Field wrapping an InputOTP, label/error/required from the object.
      # The value is deliberately NEVER round-tripped (a rejected code is
      # dead; re-rendering it invites resubmit-the-same-wrong-code loops)
      # - pass value: explicitly to override.
      def otp_field(method, length: 6, hint: nil, **options)
        field_component = field_for(method, hint: hint, label: take_label!(options))
        @template.render(field_component) do
          @template.render InputOtp::Component.new(
            name: field_name(method),
            length: length,
            required: required?(method),
            invalid: field_component.invalid?,
            **field_component.control_attributes.transform_keys(&:to_sym),
            **options.transform_keys(&:to_sym)
          )
        end
      end

      # form.number_field(:quantity, min: 0, max: 100) - a Field wrapping
      # a NumberField, label/error/required from the object. The
      # hidden <input type=number> submits the raw value; format: only
      # shapes the display.
      def number_field(method, hint: nil, **)
        control_field(method, NumberField::Component, hint: hint, **)
      end

      # form.date_field(:due_on) - a Field wrapping a DateField;
      # params arrive as ISO yyyy-mm-dd with or without JS. OVERRIDES
      # ActionView's date_field (the number_field precedent).
      def date_field(method, hint: nil, **)
        control_field(method, DateField::Component, hint: hint, **)
      end

      # form.time_field(:starts_at) - a Field wrapping a TimeField;
      # params arrive as HH:MM (HH:MM:SS with seconds: true).
      def time_field(method, hint: nil, **)
        control_field(method, TimeField::Component, hint: hint, **)
      end

      # A Field-wrapped DateTimeField (one control, one datetime-local value; seconds:/hour_cycle: pass through).
      #
      # @param method [Symbol] the model attribute
      # @param hint [String, nil] hint text
      # @param options [Hash] the DateTimeField's own options (seconds:, hour_cycle:)
      #   and HTML attributes, passed through to the control
      # @return [ActiveSupport::SafeBuffer]
      # rubocop:disable-next Style/ArgumentsForwarding -- the reference names the options hash
      def datetime_field(method, hint: nil, **options)
        control_field(method, DateTimeField::Component, hint: hint, **options)
      end

      # form.file_input(:document) / form.file_input(:photos, variant: :dropzone,
      # multiple: true) - a Field wrapping a FileInput; the native
      # input is the form value, so ActiveStorage attaches as usual, and
      # the form flips to multipart (Rails' own file_field line). A block
      # renders beside the control inside the Field - the seat for the
      # current attachments (poetry_attachments_for). With
      # active_storage_validations loaded, the attribute's content type,
      # size and limit validators set accept:, max_size:, min_size: and
      # max_files: unless the call passes its own.
      def file_input(method, hint: nil, **options, &block)
        self.multipart = true
        options = attachment_limits(method).merge(options.transform_keys(&:to_sym))
        field_component = field_for(method, hint: hint, label: take_label!(options))
        @template.render(field_component) do
          control = @template.render FileInput::Component.new(
            name: field_name(method, multiple: options[:multiple]),
            invalid: field_component.invalid?,
            id: field_component.control_attributes["id"],
            described_by: field_component.control_attributes["aria-describedby"],
            **options
          )
          block ? control + @template.capture(&block) : control
        end
      end

      # The FormBuilder#select-equivalent (the listbox capstone): a
      # Field wrapping a Select, everything derived from the object. The
      # hidden native <select> is the serialization truth (name/value/
      # required ride it), the Field's control_attributes land on the
      # TRIGGER (id + aria-describedby error-before-hint + aria-invalid),
      # and label[for: id] click-focuses the combobox.
      #
      # choices accept the Rails shapes: [["Label", value], ...] pairs,
      # flat %w[a b], grouped {"Group" => [["Label", value], ...]}, or nil
      # plus a block of select.with_item calls. include_blank: "Choose..."
      # doubles as the placeholder text (Rails include_blank semantics -
      # the blank option posts "" and fails native required validation,
      # which is the correct behavior).
      #
      # multiple: true takes several: the value is the model's list, the
      # native select posts name[] (Rails' own convention, the [] derived
      # for you), and a leading empty hidden field under the same name
      # comes first, so a select emptied of every value still clears the
      # list (Rails' array convention, as tag_group and checkbox_group
      # write it). A disabled select posts nothing, and its hidden field
      # is disabled with it, so the stored list is left as it is.
      # include_blank: is then the placeholder only.
      def poetry_select(method, choices = nil, include_blank: nil, hint: nil, **options, &block)
        multiple = options[:multiple]
        field_component = field_for(method, hint: hint, label: take_label!(options))
        placeholder = include_blank.is_a?(String) ? include_blank : placeholder_for(method)
        select_options = {
          name: field_name(method, multiple: multiple),
          value: multiple ? Array(object_value(method)) : value_string(method),
          placeholder: placeholder,
          required: required?(method),
          **options.transform_keys(&:to_sym),
          **field_component.control_attributes.transform_keys(&:to_sym)
        }
        field = @template.render(field_component) do
          @template.render(Select::Component.new(**select_options)) do |select|
            populate_choices(select, choices, named: :label) if choices
            block&.call(select)
          end
        end
        return field unless multiple

        @template.hidden_field_tag(field_name(method, multiple: true), "", id: nil, disabled: options[:disabled]) +
          field
      end

      # The poetry_select twin for the type-to-filter picker (the
      # combobox capstone): a Field wrapping a Combobox, everything
      # derived from the object. The hidden native <select> is the
      # serialization truth, the Field's control_attributes land on the
      # TRIGGER (id + aria-describedby error-before-hint + aria-invalid),
      # and label[for: id] click-focuses the combobox.
      #
      # choices accept the same Rails shapes as poetry_select:
      # [["Label", value], ...] pairs, flat %w[a b], grouped
      # {"Group" => [["Label", value], ...]} (group parts wear Command's
      # heading:), or nil plus a block of combobox.with_item calls.
      # include_blank: "Choose..." doubles as the placeholder text (the
      # blank option posts "" and fails native required validation -
      # deselection is a form affordance, never a re-click toggle).
      #
      # multiple: true is the chips mode: the value is the model's ARRAY
      # (params post name[] - Rails' own convention, the [] derived for
      # you) and the control_attributes land on the INLINE INPUT (the
      # chips field has no trigger); include_blank has no meaning there.
      def poetry_combobox(method, choices = nil, include_blank: nil, hint: nil, **options, &block)
        multiple = options[:multiple]
        field_component = field_for(method, hint: hint, label: take_label!(options))
        placeholder = include_blank.is_a?(String) ? include_blank : placeholder_for(method)
        combobox_options = {
          name: field_name(method, multiple: multiple),
          value: multiple ? Array(object_value(method)) : value_string(method),
          placeholder: placeholder,
          required: required?(method),
          **options.transform_keys(&:to_sym),
          **field_component.control_attributes.transform_keys(&:to_sym)
        }
        @template.render(field_component) do
          @template.render(Combobox::Component.new(**combobox_options)) do |combobox|
            populate_choices(combobox, choices, named: :heading) if choices
            block&.call(combobox)
          end
        end
      end

      # -- f.input: the inferred entrypoint ------------------------------
      # form.input(:email) - one call, everything derived: type from `as:`
      # -> attachment duck-typing -> AR enum -> attribute type -> name
      # heuristics; hint/placeholder from the poetry_form (or simple_form)
      # i18n chain when not passed; maxlength/min/max from validations.
      INPUT_DISPATCH = {
        string: :field, search: :search_field, password: :password_field,
        text: :text_area, number: :number_field, date: :date_field,
        time: :time_field, file: :file_input, sensitive: :sensitive_input,
        select: :poetry_select, combobox: :poetry_combobox,
        radio_group: :radio_group, autocomplete: :autocomplete,
        tag_group: :tag_group, date_picker: :date_picker, calendar: :calendar,
        slider: :slider, otp: :otp_field, native_select: :native_select, datetime: :datetime_field
      }.freeze
      # The as: values that answer with #field carrying a native input type.
      TYPED_FIELDS = %i[email url tel].freeze
      # The as: values whose dispatch method takes the collection as its
      # second positional argument.
      COLLECTION_ARGS = %i[select combobox radio_group autocomplete native_select].freeze

      # The inferred entrypoint: one call, everything derived from the
      # model. The control type comes from as: when given, otherwise from
      # attachment duck-typing, AR enums, the attribute/column type, and
      # name heuristics; hint/placeholder resolve from the poetry_form
      # (or simple_form) i18n chain when not passed; length and numeric
      # validations become maxlength/min/max/step attributes.
      #
      # @example
      #   <%= form_with(model: user, builder: Poetry::Ui::FormBuilder) do |f| %>
      #     <%= f.input :email %>
      #     <%= f.input :role, as: :select, collection: %w[admin member] %>
      #     <%= f.input :active, switch: true %>
      #     <%= f.submit %>
      #   <% end %>
      #
      # @param method [Symbol] the model attribute
      # @param as [Symbol, nil] explicit control type - an INPUT_DISPATCH
      #   key, :email/:url/:tel, :boolean, :switch, or :enum (overrides inference)
      # @param collection [Enumerable, nil] choices for collection-shaped
      #   types (:select, :combobox, :radio_group, :autocomplete, :native_select)
      # @param hint [String, nil] hint text (overrides the i18n chain)
      # @param required [Boolean, nil] overrides the presence-validator inference for this
      #   call (aria-required only, never the native attribute)
      # @param options [Hash] passed through to the control the type resolves to
      #   (placeholder:, HTML attributes, the control's own options)
      # @return [ActiveSupport::SafeBuffer] the rendered Field
      def input(method, as: nil, collection: nil, hint: nil, required: nil, **options)
        unless required.nil?
          return with_required_override(method, required) do
            input(method, as: as, collection: collection, hint: hint, **options)
          end
        end

        type = as || infer_input_type(method, collection: collection)
        resolve_placeholder!(method, options)

        return boolean_input(method, hint: hint, **options) if type == :boolean
        return boolean_input(method, hint: hint, switch: true, **options) if type == :switch
        return enum_input(method, hint: hint, **options) if type == :enum
        if TYPED_FIELDS.include?(type)
          return field(method, hint: hint, type: type, **length_attributes(method),
                               **options)
        end

        options = length_attributes(method).merge(options) if %i[string password text].include?(type)
        options = fraction_step(method).merge(numeric_attributes(method), options) if type == :number
        dispatch = INPUT_DISPATCH.fetch(type) do
          raise ArgumentError, "f.input does not know as: #{type.inspect} " \
                               "(one of #{INPUT_DISPATCH.keys.inspect}, :email, :url, :tel, :boolean, :switch, :enum)"
        end
        args = COLLECTION_ARGS.include?(type) ? [method, collection] : [method]
        send(dispatch, *args, hint: hint, **options)
      end

      # form.association(:company) - reflection-derived: belongs_to ->
      # company_id + Combobox, has_many/HABTM -> singular_ids + the
      # checkbox group; collection from the association klass, label
      # method auto-detected (to_label/name/title/to_s, the conventional
      # chain). as: overrides (:select, :combobox, :checkbox_group).
      def association(method, as: nil, collection: nil, hint: nil, **)
        reflection = object.class.respond_to?(:reflect_on_association) &&
                     object.class.reflect_on_association(method)
        raise ArgumentError, "no association #{method.inspect} on #{object.class}" unless reflection
        if reflection.macro == :has_one
          raise ArgumentError, "has_one associations have no form control (build the record and use fields_for)"
        end

        collection ||= reflection.klass.all
        pairs = collection.map { |item| [association_label(item), item.id] }

        if reflection.macro == :belongs_to
          attribute = association_attribute(reflection, method)
          # radio_group items read [value, label] - the inverse of the
          # select/combobox [label, value] pairs.
          if as == :radio_group
            radio_group(attribute, pairs.map { |label, value| [value, label] }, hint: hint, **)
          else
            send(INPUT_DISPATCH.fetch(as || :combobox), attribute, pairs, hint: hint, **)
          end
        else
          collection_association(method, pairs, as, hint: hint, **)
        end
      end

      # -- Rails-parity typed inputs -------------------------------------
      # The stock helper names answer with poetry Fields: text_field ->
      # field(type: :text) etc. password_field NEVER round-trips the value
      # (Rails' own behavior); revealable SECRETS (API keys) are
      # sensitive_input, login passwords stay type=password here.
      #
      # @!method text_field(method, hint: nil, **options)
      #   form.text_field(:name) - a Field-wrapped Input (type: :text).
      #   @return [ActiveSupport::SafeBuffer]
      # @!method email_field(method, hint: nil, **options)
      #   form.email_field(:email) - a Field-wrapped Input (type: :email).
      #   @return [ActiveSupport::SafeBuffer]
      # @!method url_field(method, hint: nil, **options)
      #   form.url_field(:website) - a Field-wrapped Input (type: :url).
      #   @return [ActiveSupport::SafeBuffer]
      # @!method telephone_field(method, hint: nil, **options)
      #   form.telephone_field(:phone) - a Field-wrapped Input (type: :tel).
      #   @return [ActiveSupport::SafeBuffer]
      { text_field: :text, email_field: :email, url_field: :url,
        telephone_field: :tel }.each do |helper, type|
        define_method(helper) do |method, hint: nil, **options|
          field(method, hint: hint, type: type, **options)
        end
      end
      # The Rails alias for telephone_field.
      alias phone_field telephone_field

      # form.password_field(:password) - a Field-wrapped Input
      # (type: :password); the value NEVER round-trips (Rails' own
      # behavior). Revealable secrets are #sensitive_input.
      def password_field(method, hint: nil, **)
        field(method, hint: hint, type: :password, value: nil, **)
      end

      # form.text_area(:bio) - a Field-wrapped Textarea (rows: passes
      # through; auto-grow is CSS, never a JS autosizer).
      def text_area(method, hint: nil, **)
        field(method, as: :textarea, hint: hint, **)
      end

      # Rails' range_field IS poetry's Slider (a naked native range would
      # silently bypass the Field quartet).
      def range_field(method, hint: nil, **)
        slider(method, hint: hint, **)
      end

      # form.search_field(:query) - a Field wrapping the SearchField
      # (native type=search + the clear affordance).
      def search_field(method, hint: nil, **options)
        field_component = field_for(method, hint: hint, label: take_label!(options))
        resolve_placeholder!(method, options)
        @template.render(field_component) do
          @template.render SearchField::Component.new(
            name: field_name(method),
            value: value_string(method),
            invalid: field_component.invalid?,
            id: field_component.control_attributes["id"],
            described_by: field_component.control_attributes["aria-describedby"],
            **options.transform_keys(&:to_sym)
          )
        end
      end

      # form.sensitive_input(:api_key) - the revealable-secret story
      # : masked at rest, reveal + optional copy:.
      def sensitive_input(method, hint: nil, **options)
        field_component = field_for(method, hint: hint, label: take_label!(options))
        resolve_placeholder!(method, options)
        @template.render(field_component) do
          @template.render SensitiveInput::Component.new(
            name: field_name(method),
            value: value_string(method),
            invalid: field_component.invalid?,
            id: field_component.control_attributes["id"],
            described_by: field_component.control_attributes["aria-describedby"],
            **options.transform_keys(&:to_sym)
          )
        end
      end

      # form.autocomplete(:city, %w[...]) - the input IS the value
      # (suggestions are conveniences, not constraints); items from the
      # suggestions array ([label, value] pairs or bare strings) or a
      # block of auto.with_item calls.
      def autocomplete(method, suggestions = nil, hint: nil, **options, &block)
        field_component = field_for(method, hint: hint, label: take_label!(options))
        resolve_placeholder!(method, options)
        control = {
          name: field_name(method),
          value: value_string(method),
          **options.transform_keys(&:to_sym),
          **field_component.control_attributes.transform_keys(&:to_sym)
        }
        @template.render(field_component) do
          @template.render(Autocomplete::Component.new(**control)) do |auto|
            Array(suggestions).each { |label, value| auto.with_item(label: label.to_s, value: value) }
            block&.call(auto)
          end
        end
      end

      # form.native_select(:country, [["USA", "us"], ...]) - the styled
      # NATIVE <select> (zero JS); poetry_select/poetry_combobox stay the
      # rich paths. include_blank: posts "" (Rails semantics).
      def native_select(method, choices = nil, include_blank: nil, hint: nil, **options)
        field_component = field_for(method, hint: hint, label: take_label!(options))
        pairs = Array(choices)
        pairs = [[include_blank.is_a?(String) ? include_blank : "", ""], *pairs] if include_blank
        @template.render(field_component) do
          # The quartet lands on the <select> itself (id, aria-describedby,
          # aria-invalid, aria-required) - NativeSelect routes aria-* there.
          @template.render NativeSelect::Component.new(
            name: field_name(method),
            options: pairs,
            selected: value_string(method),
            invalid: field_component.invalid?,
            **field_component.control_attributes.transform_keys(&:to_sym),
            **options.transform_keys(&:to_sym)
          )
        end
      end

      # form.tag_group(:topics) - the removable-chips story for an ARRAY
      # attribute: one hidden name[] per tag, plus the leading empty
      # hidden (Rails array convention: removing every tag still clears).
      def tag_group(method, hint: nil, **options)
        # The Field renders NO label here: TagGroup's own caption span is the
        # grid's accessible name - a Field label too would render the text
        # twice under one duplicated DOM id.
        caption = label_for(method, options.delete(:label)) || human_name(method)
        field_component = field_for(method, hint: hint, label: false)
        values = Array(object_value(method))
        @template.hidden_field_tag(field_name(method, multiple: true), "", id: nil) +
          @template.render(field_component) do
            @template.render(TagGroup::Component.new(
                               name: field_name(method),
                               label: caption,
                               id: field_component.control_attributes["id"],
                               described_by: field_component.control_attributes["aria-describedby"],
                               **options.transform_keys(&:to_sym)
                             )) do |group|
              values.each { |value| group.with_tag(value: value, label: value) }
            end
          end
      end

      # The collection_check_boxes-equivalent: a Field(group) wrapping the
      # APG select-all group (DD sweep) - items post name[] and the
      # leading empty hidden clears when none are checked. select_all:
      # true (or a label string) adds the mixed-state parent checkbox.
      # The collection is [value, label] pairs or bare values; records map
      # through value_method:/label_method: (a symbol sent to the item, or
      # a callable). checked: is the explicit checked list (a virtual
      # collection with no reader); otherwise the object's array decides.
      # disabled: true disables every box, the select-all parent and the
      # clearing hidden with them: a disabled group posts nothing, so the
      # stored list is left as it is (a live hidden would post "" and
      # clear it). disabled: with a value or a list disables those boxes
      # only. An attribute with errors marks every box aria-invalid (as
      # the radio group marks its radios); invalid: says so explicitly.
      def checkbox_group(method, collection, hint: nil, select_all: false,
                         value_method: nil, label_method: nil, checked: nil, disabled: false, **options)
        field_component = field_for(method, hint: hint, group: true, label: take_label!(options))
        chosen = Array(checked.nil? ? object_value(method) : checked).map(&:to_s)
        base_id = field_id(method)
        whole = disabled == true
        @template.hidden_field_tag(field_name(method, multiple: true), "", id: nil, disabled: whole) +
          @template.render(field_component) do
            @template.poetry_checkbox_group(
              class: "flex flex-col gap-2",
              invalid: field_component.invalid?,
              **group_control_attributes(field_component).slice(:id, :"aria-labelledby", :"aria-describedby"),
              **(whole ? { "aria-disabled": "true", "data-disabled": "" } : {}),
              **options.transform_keys(&:to_sym)
            ) do
              rows = []
              rows << checkbox_group_all_row(base_id, select_all, disabled: whole) if select_all
              pairs = collection.map { |item| choice_pair(item, value_method, label_method) }
              rows.concat(checkbox_group_item_rows(method, pairs, chosen, base_id, disabled: disabled))
              @template.safe_join(rows)
            end
          end
      end

      # form.date_picker(:due_on) - the calendar-popup pick; value posts
      # ISO like date_field. The model's value goes over as it is: the
      # picker reads a date, or in mode: :range both ends, itself. The
      # Field's label names the trigger together with the date it shows,
      # or the typed field (labelled_by:), as it names a radio group. The
      # Field's id lands on the picker's root; its error and hint describe
      # what a screen reader lands on (described_by:), the trigger or the
      # typed field and the calendar's grid, never the root, which has no
      # role.
      def date_picker(method, hint: nil, **options)
        field_component = field_for(method, hint: hint, group: true, label: take_label!(options))
        @template.render(field_component) do
          @template.render DatePicker::Component.new(
            name: field_name(method),
            value: object_value(method),
            id: field_component.control_attributes["id"],
            labelled_by: field_component.control_attributes["aria-labelledby"],
            described_by: field_component.control_attributes["aria-describedby"],
            **options.transform_keys(&:to_sym)
          )
        end
      end

      # form.calendar(:starts_on) - the always-visible month grid as a
      # form participant. The model's value goes over as it is, as to
      # form.date_picker (mode: :range reads both ends, from a Range, an
      # Array or {start:, end:}, and posts name[start] and name[end]).
      # The Field's label names each month's grid together with the month
      # it shows (labelled_by:), as it names a radio group.
      # The Field's id lands on the calendar's root; its error and hint
      # describe each month's grid (described_by:), which a screen reader
      # lands on, never the root, which has no role.
      def calendar(method, hint: nil, **options)
        field_component = field_for(method, hint: hint, group: true, label: take_label!(options))
        @template.render(field_component) do
          @template.render Calendar::Component.new(
            name: field_name(method),
            # Calendar's keyword is selected:, not value: - value: would fall
            # into html_attributes and the model's date silently never lands.
            selected: object_value(method),
            id: field_component.control_attributes["id"],
            labelled_by: field_component.control_attributes["aria-labelledby"],
            described_by: field_component.control_attributes["aria-describedby"],
            **options.transform_keys(&:to_sym)
          )
        end
      end

      # -- Rails-arity adapters ------------------------------------------

      # ActionView's select arity adapted onto poetry_select.
      def select(method, choices = nil, options = {}, html_options = {}, &)
        poetry_select(method, choices,
                      include_blank: options[:include_blank] || options[:prompt],
                      **html_options.transform_keys(&:to_sym), &)
      end

      # ActionView's collection_select arity, verbatim, adapted onto
      # poetry_select (value_method/text_method read off each item).
      def collection_select(method, collection, value_method, text_method, # rubocop:disable Metrics/ParameterLists
                            options = {}, html_options = {})
        pairs = collection.map { |item| [item.public_send(text_method), item.public_send(value_method)] }
        poetry_select(method, pairs,
                      include_blank: options[:include_blank] || options[:prompt],
                      **html_options.transform_keys(&:to_sym))
      end

      # ActionView's collection_radio_buttons arity adapted onto
      # radio_group (one hidden native radio per item, same serialization).
      def collection_radio_buttons(method, collection, value_method, text_method, **)
        pairs = collection.map { |item| [item.public_send(value_method), item.public_send(text_method)] }
        radio_group(method, pairs, **)
      end

      # ActionView's collection_check_boxes arity adapted onto
      # checkbox_group (name[] items plus the leading clearing hidden).
      def collection_check_boxes(method, collection, value_method, text_method, **)
        pairs = collection.map { |item| [item.public_send(value_method), item.public_send(text_method)] }
        checkbox_group(method, pairs, **)
      end

      # -- Actions -------------------------------------------------------

      # form.submit -> a poetry Button (type submit); label from Rails'
      # own i18n default ("Create Model" / "Update Model"), named commit
      # with the label as its value so params[:commit] reads as it does
      # under Rails' own submit (name:/value: override). loading: true
      # opts into the Button loading treatment.
      def submit(value = nil, **options)
        value ||= submit_default_value
        @template.render(Button::Component.new(type: :submit, name: "commit", value: value,
                                               **options.transform_keys(&:to_sym))) { value }
      end

      # form.button - #submit with block/content support: the block (or
      # value) is the Button's content, type stays submit, and the name is
      # button (Rails' own for f.button; name: overrides).
      def button(value = nil, **options, &block)
        content = block ? @template.capture(&block) : value || submit_default_value
        @template.render(Button::Component.new(type: :submit, name: "button",
                                               **options.transform_keys(&:to_sym))) { content }
      end

      # -- Layout --------------------------------------------------------

      # form.fieldset(legend: "Shipping") { |f| ... } - the grouped-fields
      # frame; yields the builder for nesting.
      def fieldset(legend:, hint: nil, **options, &)
        @template.render(Fieldset::Component.new(legend: legend, hint: hint,
                                                 **options.transform_keys(&:to_sym))) do
          @template.capture(self, &)
        end
      end

      # form.group { |f| ... } - the FieldGroup stack (the @container the
      # responsive Field orientation measures against).
      def group(**options, &)
        @template.render(FieldGroup::Component.new(**options.transform_keys(&:to_sym))) do
          @template.capture(self, &)
        end
      end

      private

      # Rails choice shapes -> Select or Combobox parts: a Hash groups (one
      # group part per key, which a Select names with label: and a
      # Combobox with the embedded Command's heading:), arrays are
      # ["Label", value] pairs (options_for_select-exact) or bare values
      # (value doubles as the label).
      def populate_choices(owner, choices, named:)
        return choices.each { |choice| add_select_item(owner, choice) } unless choices.is_a?(Hash)

        choices.each do |name, group_choices|
          owner.with_group(named => name.to_s) do |group|
            group_choices.each { |choice| add_select_item(group, choice) }
          end
        end
      end

      # Adds one choice to a select or group as an item.
      def add_select_item(owner, choice)
        label, value = choice.is_a?(Array) ? choice : [choice.to_s, choice]
        owner.with_item(value: value.to_s) { label.to_s }
      end

      # Group-shaped controls take the id (item ids derive from it) and
      # the describedby wiring from the Field; invalid/required ride the
      # component's own options, which put aria-invalid where the role
      # takes it (a radiogroup and its radios, a checkbox group's boxes).
      def group_control_attributes(field_component)
        field_component.control_attributes
                       .slice("id", "aria-describedby", "aria-labelledby")
                       .transform_keys(&:to_sym)
      end

      # A Field wrapping one value control (NumberField, DateField, TimeField,
      # DateTimeField): name, value and required from the object, the Field's
      # control id, invalid state and aria-describedby handed to the control,
      # the caller's options last.
      def control_field(method, component, hint:, **options)
        field_component = field_for(method, hint: hint, label: take_label!(options))
        @template.render(field_component) do
          @template.render component.new(
            name: field_name(method),
            value: object_value(method),
            required: required?(method),
            invalid: field_component.invalid?,
            id: field_component.control_attributes["id"],
            described_by: field_component.control_attributes["aria-describedby"],
            **options.transform_keys(&:to_sym)
          )
        end
      end

      # -- one keyword per Field surface
      # label: false suppresses the Field label entirely - for controls that
      # render their own accessible name (TagGroup's caption span); nil
      # resolves it (#label_for), as a nil hint resolves the i18n chain.
      def field_for(method, hint: nil, group: false, orientation: nil, hint_position: nil, label: nil)
        extras = { orientation: orientation, hint_position: hint_position }.compact
        Field::Component.new(
          id: field_id(method),
          label_text: label_for(method, label),
          hint: hint || form_i18n(:hints, method),
          error: error_for(method),
          required: required?(method),
          group: group,
          **extras
        )
      end

      # The object's value for a method, or nil without an object or a
      # reader (a model-less form_with(url:, scope:), a virtual attribute):
      # false and 0 survive, so a tristate select shows No and a zero
      # count shows 0.
      def object_value(method)
        return nil unless object.respond_to?(method)

        object.public_send(method)
      end

      # The object's value as the string a control compares option values
      # against: nil for nil or blank, "false" for false, "0" for 0.
      def value_string(method)
        value = object_value(method)
        return nil if value.nil? || (value.respond_to?(:empty?) && value.empty?)

        value.to_s
      end

      # Pulls the Field keywords out of a control call's options: label:
      # comes out for the Field (false drops the visible label; nil
      # resolves it), aria_label: becomes the control's own aria-label.
      def take_label!(options)
        options[:"aria-label"] = options.delete(:aria_label) if options.key?(:aria_label)
        options.delete(:label)
      end

      # The Field label: the given label (false is none), else Rails'
      # helpers.label.<object_name>.<method> key, the poetry_form /
      # simple_form labels chain, then the object's human_attribute_name
      # or the humanized method (a model-less form).
      def label_for(method, label)
        return nil if label == false
        return label if label

        rails_i18n("helpers.label", method) || form_i18n(:labels, method) || human_name(method)
      end

      # The attribute's human name from the model, or the humanized method
      # without one.
      def human_name(method)
        if object.class.respond_to?(:human_attribute_name)
          object.class.human_attribute_name(method)
        else
          method.to_s.humanize
        end
      end

      # The placeholder from i18n: Rails' helpers.placeholder key first,
      # then the poetry_form / simple_form placeholders chain.
      def placeholder_for(method)
        rails_i18n("helpers.placeholder", method) || form_i18n(:placeholders, method)
      end

      # Resolves a control call's placeholder from i18n when the call
      # carries none (an explicit nil or false silences it) and leaves it
      # in the options. With none anywhere the options hold no placeholder,
      # so a control with a placeholder of its own keeps it.
      def resolve_placeholder!(method, options)
        return if options.key?(:placeholder)

        found = placeholder_for(method)
        options[:placeholder] = found if found
      end

      # One checkbox-group choice as [value, label]: a [value, label] pair
      # or bare value as given, or a record read through value_method: /
      # label_method: (a symbol sent to it, or a callable).
      def choice_pair(item, value_method, label_method)
        return item.is_a?(Array) ? item : [item, item.to_s.humanize] unless value_method || label_method

        value = value_method ? read_choice(item, value_method) : item
        label = label_method ? read_choice(item, label_method) : value.to_s.humanize
        [value, label]
      end

      # A record's value or label through a symbol (sent) or a callable (called).
      def read_choice(item, reader)
        reader.respond_to?(:call) ? reader.call(item) : item.public_send(reader)
      end

      # Shared derivation for the toggle-family builder methods: everything
      # from the object, never hand-wired. required maps to aria-required
      # only (the label lock - the components never render native required).
      def toggle_options(method, options, checked_value, unchecked_value)
        {
          name: field_name(method),
          id: field_id(method),
          checked: ActiveModel::Type::Boolean.new.cast(object_value(method)),
          value: checked_value,
          unchecked_value: unchecked_value,
          required: required?(method),
          **options.transform_keys(&:to_sym)
        }
      end

      # f.input's boolean story, and check_box's and switch's: the
      # horizontal boolean-control layout (checkbox on the label line);
      # switch: true renders the setting row (label + hint left, switch
      # right).
      def boolean_input(method, hint: nil, switch: false, checked_value: "1", unchecked_value: "0", **options)
        orientation = switch ? :setting : :horizontal
        field_component = field_for(method, hint: hint, orientation: orientation, label: take_label!(options))
        control = toggle_options(method, options, checked_value, unchecked_value)
                  .merge(field_component.control_attributes.transform_keys(&:to_sym))
        @template.render(field_component) do
          @template.render((switch ? Switch::Component : Checkbox::Component).new(**control))
        end
      end

      # AR enums: humanized keys as a select (as: :radio_group lays a
      # small set flat).
      def enum_input(method, hint: nil, **)
        unless enum_attribute?(method)
          raise ArgumentError, "as: :enum needs a model with an enum named #{method.inspect}"
        end

        pairs = object.class.defined_enums.fetch(method.to_s).keys.map { |key| [key.humanize, key] }
        poetry_select(method, pairs, hint: hint, **)
      end

      # An item's label: its to_label, name or title, else its text.
      def association_label(item)
        %i[to_label name title].each do |candidate|
          return item.public_send(candidate) if item.respond_to?(candidate)
        end
        item.to_s
      end

      # The foreign key attribute for an association.
      def association_attribute(reflection, method)
        attribute = (reflection.respond_to?(:foreign_key) && reflection.foreign_key) || "#{method}_id"
        attribute.to_sym
      end

      # A collection association as a multi-value control; raises for single-value ones.
      def collection_association(method, pairs, as, hint: nil, **)
        attribute = :"#{method.to_s.singularize}_ids"
        case as
        when :combobox
          poetry_combobox(attribute, pairs, hint: hint, multiple: true, **)
        when :select, :radio_group
          raise ArgumentError, "collection associations need a multi-value control (:checkbox_group or :combobox)"
        else
          checkbox_group(attribute, pairs.map { |label, value| [value, label] }, hint: hint, **)
        end
      end

      # The checkbox-group rows (extracted for the coverage the builder
      # method reads better without).
      def checkbox_group_all_row(base_id, select_all, disabled: false)
        all_id = "#{base_id}_all"
        @template.content_tag(:div, class: "flex items-center gap-2") do
          @template.poetry_checkbox_group_all(id: all_id, disabled: disabled) +
            @template.poetry_label(for_id: all_id) do
              select_all.is_a?(String) ? select_all : "All"
            end
        end
      end

      # One checkbox row per [value, label] pair, checked when chosen and
      # disabled when the group is, or when its value is among the
      # disabled ones.
      def checkbox_group_item_rows(method, pairs, chosen, base_id, disabled: false)
        off = disabled ? Array(disabled).map(&:to_s) : []
        pairs.map do |value, label|
          item_id = "#{base_id}_#{value.to_s.parameterize(separator: "_")}"
          @template.content_tag(:div, class: "flex items-center gap-2") do
            @template.poetry_checkbox_group_item(
              name: field_name(method, multiple: true), value: value.to_s,
              checked: chosen.include?(value.to_s), unchecked_value: nil, id: item_id,
              disabled: disabled == true || off.include?(value.to_s)
            ) + @template.poetry_label(for_id: item_id) { label.to_s }
          end
        end
      end

      # The limits active_storage_validations declares on the attribute,
      # as FileInput options: a content type validator's types as accept:
      # (the gem's own reading: a type as is, an extension or symbol through
      # Marcel, a `\Aimage/.*\z` pattern as image/*), a size validator's
      # bounds as max_size: and min_size:, a limit validator's max as
      # max_files:. Empty without a model or validators; a Proc bound is
      # left alone.
      def attachment_limits(method)
        validators_for(method).each_with_object({}) do |validator, limits|
          case validator.class.name
          when "ActiveStorageValidations::ContentTypeValidator"
            limits[:accept] ||= accept_from_validator(validator).presence
          when "ActiveStorageValidations::SizeValidator"
            limits.merge!(size_limits_from_validator(validator)) { |_key, mine, _theirs| mine }
          when "ActiveStorageValidations::LimitValidator"
            limits[:max_files] ||= validator.options[:max] if validator.options[:max].is_a?(Integer)
          end
        end.compact
      end

      # The accept list a content type validator implies.
      def accept_from_validator(validator)
        types = Array(validator.options[:with]) + Array(validator.options[:in])
        types.filter_map do |type|
          case type
          when String, Symbol then marcel_type(type.to_s)
          when Regexp
            match = type.source.match(%r{\A\\A([a-z]+)/\.\*\\z\z})
            "#{match[1]}/*" if match
          end
        end.uniq.join(",")
      end

      # A content type as Marcel reads it: a full type as it is, an
      # extension as the type it names. Marcel comes with Active Storage,
      # which the validators that lead here need.
      def marcel_type(type)
        require "marcel"
        ::Marcel::MimeType.for(declared_type: type, extension: type)
      end

      # The byte bounds a size validator implies, exclusive bounds moved by one.
      def size_limits_from_validator(validator)
        bounds = validator.options
        limits = {}
        limits[:max_size] = bounds[:less_than_or_equal_to] if bounds[:less_than_or_equal_to].is_a?(Integer)
        limits[:max_size] = bounds[:less_than] - 1 if bounds[:less_than].is_a?(Integer)
        limits[:min_size] = bounds[:greater_than_or_equal_to] if bounds[:greater_than_or_equal_to].is_a?(Integer)
        limits[:min_size] = bounds[:greater_than] + 1 if bounds[:greater_than].is_a?(Integer)
        if bounds[:between].is_a?(Range) && bounds[:between].begin.is_a?(Integer) && bounds[:between].end.is_a?(Integer)
          limits[:min_size] = bounds[:between].begin
          limits[:max_size] = bounds[:between].exclude_end? ? bounds[:between].end - 1 : bounds[:between].end
        end
        limits
      end

      # The dual-key error read: company_id also reads errors on :company
      # (validates :company, presence: true is the Rails idiom, but the
      # form field is the _id attribute).
      def error_for(method)
        return nil unless object.respond_to?(:errors)

        message = object.errors.full_messages_for(method).first
        if message.nil? && (base = method.to_s[/\A(.+?)_ids?\z/, 1])
          message = object.errors.full_messages_for(base.to_sym).first ||
                    object.errors.full_messages_for(base.pluralize.to_sym).first
        end
        message
      end

      # Presence -> required, with the necessary filtering: conditional
      # validators (:if/:unless) never claim required, and :on contexts
      # must match the record's persistence.
      def required?(method)
        return @required_overrides[method] if @required_overrides&.key?(method)

        context = object.respond_to?(:persisted?) && object.persisted? ? :update : :create
        validators_for(method).any? do |validator|
          next false unless validator.kind == :presence
          next false if validator.options[:if] || validator.options[:unless]

          on = Array(validator.options[:on])
          on.empty? || on.include?(context)
        end
      end

      # Pins required?(method) for the duration of one render (f.input's
      # required: keyword) - every Field-wrapped path reads required? through
      # field_for, so the override reaches aria-required and nothing else.
      def with_required_override(method, value)
        (@required_overrides ||= {})[method] = value
        yield
      ensure
        @required_overrides.delete(method)
      end

      # The Rails 8 respellings: ActionView 8
      # aliases textarea/checkbox at ITS class body, so a subclass override
      # of the old name never reaches them - define both, version-gated.
      if ActionView::VERSION::MAJOR >= 8

        public

        # The Rails 8 spelling of #text_area.
        def textarea(method, hint: nil, **) = text_area(method, hint: hint, **)

        # The Rails 8 spelling of #check_box.
        def checkbox(method, options = {}, checked_value = "1", unchecked_value = "0")
          check_box(method, options, checked_value, unchecked_value)
        end

        # The Rails 8 spelling of #collection_check_boxes.
        def collection_checkboxes(method, collection, value_method, text_method, **)
          collection_check_boxes(method, collection, value_method, text_method, **)
        end
      end
    end
  end
end
