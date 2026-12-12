# frozen_string_literal: true

module Poetry
  module Core
    module HTML
      # What a helper will not write as it is given: an inline event handler
      # (an on* attribute) and an address whose scheme is javascript:. Each
      # runs a script no Stimulus controller of the page knows of, and coming
      # from data, each is how a script gets in. A component raises on one in
      # development and test and leaves it out in production
      # (Component#guard_scripts), and `poetry check` flags one written in a
      # template. A host that means one says so at the call, with
      # `trusted_attributes:`.
      #
      # @api private
      module Scripts
        # The attributes an address is read from.
        ADDRESSES = %w[href src action formaction].freeze

        module_function

        # Whether an attribute's name is an inline event handler's: on and a
        # word, as onclick, onload and every other the browser runs.
        #
        # @param name [String] an attribute's name
        # @return [Boolean]
        def handler?(name)
          name.to_s.match?(/\Aon[a-z]+\z/i)
        end

        # Whether a browser would run the value as a script address. It is
        # read as a browser reads a scheme: with no regard to case, without
        # the tabs and newlines dropped anywhere in it, and without the spaces
        # and control characters dropped before it.
        #
        # @param value [Object] an address as given
        # @return [Boolean]
        def address?(value)
          value.is_a?(String) &&
            value.delete("\t\n\r").sub(/\A[\x00-\x20]+/, "").downcase.start_with?("javascript:")
        end

        # Whether an attribute, given this value, is one the guard refuses.
        #
        # @param name [String] the attribute's name
        # @param value [Object] its value
        # @return [Boolean]
        def refused?(name, value)
          handler?(name) || (ADDRESSES.include?(name.to_s) && address?(value))
        end
      end
    end
  end
end
