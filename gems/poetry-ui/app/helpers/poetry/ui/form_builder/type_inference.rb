# frozen_string_literal: true

module Poetry
  module Ui
    class FormBuilder < ActionView::Helpers::FormBuilder
      # The f.input inference pipeline,
      # vendored rather than integrated: `as:` wins,
      # then attachment duck-typing, AR enums, the model's attribute type,
      # and name heuristics on string columns. The resolver maps into
      # poetry's vocabulary (richer targets than the classic form DSLs
      # had: Combobox,
      # SensitiveInput, DatePicker), and the validator extractors turn
      # length/numericality/format validations into control attributes.
      module TypeInference
        # Name heuristics on string-typed attributes (the classic naming
        # regexes, trimmed to the ones poetry renders distinctly).
        STRING_HEURISTICS = {
          /password/ => :password,
          /email/ => :email,
          /\burl\b|_url\b|website|permalink/ => :url,
          /phone|\btel\b/ => :tel,
          /search|query/ => :search
        }.freeze

        # Model column type -> f.input control type.
        COLUMN_TYPES = {
          text: :text, boolean: :boolean, date: :date, time: :time,
          datetime: :datetime, integer: :number, float: :number,
          decimal: :number, string: :string
        }.freeze

        private

        # The input type for an attribute: a collection, attachment, enum, column type or name heuristic.
        def infer_input_type(method, collection: nil)
          return :select if collection
          return :file if attachment_attribute?(method)
          return :enum if enum_attribute?(method)

          column = column_type(method)
          if column == :string || column.nil?
            STRING_HEURISTICS.each { |pattern, type| return type if method.to_s.match?(pattern) }
          end
          COLUMN_TYPES.fetch(column, :string)
        end

        # has_one_attached answers to <name>_attachment, has_many_attached
        # to <name>_attachments; the other two are the classic uploaders.
        def attachment_attribute?(method)
          object.respond_to?("#{method}_attachment") || object.respond_to?("#{method}_attachments") ||
            object.respond_to?("#{method}_attacher") || object.respond_to?("remote_#{method}_url")
        end

        # Whether the attribute is a defined enum.
        def enum_attribute?(method)
          object.class.respond_to?(:defined_enums) && object.class.defined_enums.key?(method.to_s)
        end

        # The attribute's column type, or nil.
        def column_type(method)
          return nil unless object.class.respond_to?(:type_for_attribute)

          object.class.type_for_attribute(method.to_s)&.type
        end

        # -- validator extraction (the reflection tier) --------------------

        def validators_for(method)
          return [] unless object.class.respond_to?(:validators_on)

          object.class.validators_on(method)
        end

        # Length validation -> maxlength/minlength attributes. A bound the
        # model works out for each record (a Symbol or a Proc) is no
        # attribute: only a number is written.
        def length_attributes(method)
          validator = validators_for(method).find { |v| v.kind == :length }
          return {} unless validator

          bounds = validator.options
          { maxlength: bounds[:maximum] || bounds[:is], minlength: bounds[:minimum] || bounds[:is] }
            .select { |_name, bound| bound.is_a?(Integer) }
        end

        # A decimal or float column takes fractions, which a number field's
        # own step of 1 would refuse: the step that lets any through. An
        # integers-only validator's step of 1 takes its place.
        def fraction_step(method)
          %i[decimal float].include?(column_type(method)) ? { step: :any } : {}
        end

        # Numericality -> min/max/step. Where only integers pass,
        # greater_than and less_than fold to the next integer. A bound the
        # model works out for each record (a Symbol or a Proc) is no
        # attribute: only a number is written, and only_integer counts
        # only when it is true.
        def numeric_attributes(method)
          validator = validators_for(method).find { |v| v.kind == :numericality }
          return {} unless validator

          bounds = validator.options.select { |_name, bound| bound.is_a?(Numeric) }
          step = validator.options[:only_integer] == true ? 1 : nil
          gt = bounds[:greater_than]
          lt = bounds[:less_than]
          min = bounds[:greater_than_or_equal_to] || (gt && (gt + step.to_i))
          max = bounds[:less_than_or_equal_to] || (lt && (lt - step.to_i))
          { min: min, max: max, step: step }.compact
        end

        # -- i18n (Rails' helpers keys, then the poetry_form chain, reading simple_form keys too) ----

        # Rails' own helpers.label / helpers.placeholder lookup, the keys
        # f.label and placeholder: true read: scope.<object_name>.<method>
        # (nested-attributes indices fold as Rails folds them), then
        # scope.<model i18n key>.<method>. Nil without a translation.
        def rails_i18n(scope, method)
          return nil if object_name.blank?

          keys = [:"#{object_name.to_s.gsub(/\[(.*)_attributes\]\[\d+\]/, '.\1')}.#{method}"]
          keys << :"#{object.class.model_name.i18n_key}.#{method}" if object.class.respond_to?(:model_name)
          keys.each do |key|
            value = I18n.t(key, scope: scope, default: nil)
            return value if value.present?
          end
          nil
        end

        # poetry_form.{kind}.{model}.{attribute} -> simple_form.* fallback
        # (free migration win: existing simple_form locales keep working).
        def form_i18n(kind, method)
          return nil unless object.class.respond_to?(:model_name)

          model_key = object.class.model_name.i18n_key
          %i[poetry_form simple_form].each do |namespace|
            value = I18n.t("#{namespace}.#{kind}.#{model_key}.#{method}", default: nil)
            value ||= I18n.t("#{namespace}.#{kind}.defaults.#{method}", default: nil)
            return value if value
          end
          nil
        end
      end
    end
  end
end
