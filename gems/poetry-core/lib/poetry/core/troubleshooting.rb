# frozen_string_literal: true

module Poetry
  module Core
    # A registry entry's troubleshooting: the problems a host can meet with
    # the component, each a symptom as the person building the page sees
    # it and the fix. Components and behaviors declare them with
    # `troubleshoot`; a behavior's entries come first in every component
    # that uses it. Built and phrased once here for the registry, the full
    # contract agents read, the skill reference files, llms-full.txt and
    # the docs page.
    module Troubleshooting
      module_function

      # One entry, checked: both texts present, stripped and frozen.
      #
      # @param owner [Module] the component or behavior declaring it, for the error
      # @param symptom [String] what goes wrong, as it looks
      # @param fix [String] what to do about it
      # @return [Hash{String => String}] symptom and fix
      # @raise [ArgumentError] when either is blank
      def entry(owner, symptom, fix)
        symptom = symptom.to_s.strip
        fix = fix.to_s.strip
        raise ArgumentError, "#{owner}: troubleshoot needs a symptom and a fix" if symptom.empty? || fix.empty?

        { "symptom" => symptom, "fix" => fix }.freeze
      end

      # A registry entry's troubleshooting, read safely from its fact.
      #
      # @param entry [Hash] a registry entry
      # @return [Array<Hash{String => String}>]
      def of(entry)
        Array(entry["troubleshooting"]).select { |item| item.is_a?(Hash) && item["symptom"] && item["fix"] }
      end

      # The entries as plain lines for an agent's text, one a problem.
      #
      # @param entries [Array<Hash>]
      # @return [Array<String>] e.g. "- TROUBLE: The tooltip never opens. FIX: ..."
      def lines(entries)
        entries.map { |item| "- TROUBLE: #{item["symptom"]} FIX: #{item["fix"]}" }
      end
    end
  end
end
