# frozen_string_literal: true

# active_storage_validations is not in the bundle: the validator classes
# the form builder looks for by name stand in here, with the option shapes
# the gem documents.
unless defined?(ActiveStorageValidations)
  module ActiveStorageValidations
    class ContentTypeValidator < ActiveModel::EachValidator
      def validate_each(*) = nil
    end

    class SizeValidator < ActiveModel::EachValidator
      def validate_each(*) = nil
    end

    class LimitValidator < ActiveModel::EachValidator
      def validate_each(*) = nil
    end
  end
end
