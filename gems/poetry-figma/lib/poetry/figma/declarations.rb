# frozen_string_literal: true

require "date"
require "yaml"

module Poetry
  module Figma
    # The `overrides:` list of an app's config/poetry_components.yml, with a
    # pull's declarations in it (`bin/poetry figma pull --apply`): each rule a
    # pull writes to the overrides file is declared there, so the overrides
    # contract (`bin/poetry design overrides`) knows it. The entries an
    # earlier pull wrote (those naming only that file) give way to this
    # pull's; the app's own stay. Only the list is written again; the rest of
    # the file is left as it was.
    #
    # @example
    #   Poetry::Figma::Declarations.write(File.read(path), entries, file: ComponentPull::OVERRIDES_FILE)
    module Declarations
      module_function

      # The file's text with the list rewritten.
      #
      # @param text [String] the file as it is ("" when there is none)
      # @param entries [Array<Hash>] this pull's declarations
      # @param file [String] the overrides file a pull writes
      # @return [String]
      def write(text, entries, file:)
        config = YAML.safe_load(text, permitted_classes: [Date]) || {}
        kept = Array(config.is_a?(Hash) ? config["overrides"] : nil).reject do |entry|
          entry.is_a?(Hash) && Array(entry["files"]) == [file]
        end
        list = kept + entries
        block = list.empty? ? "overrides: []\n" : "overrides:\n#{YAML.dump(list).delete_prefix("---\n")}"
        lines = text.lines
        start = lines.index { |line| line.start_with?("overrides:") }
        return "#{text}#{"\n" unless text.empty? || text.end_with?("\n")}#{block}" unless start

        finish = ((start + 1)...lines.length).find { |index| lines[index].match?(/\A[^\s#-]/) } || lines.length
        # Comments at column 0 and blank lines after the list's last entry head
        # what follows, so they stay. The walk stops at the overrides: line itself.
        finish -= 1 while lines[finish - 1].match?(/\A(#|\s*\z)/)
        (lines[0...start] + [block] + lines[finish..]).join
      end

      # A pull's declarations (ComponentPull#declarations) as entries.
      #
      # @param yaml [String]
      # @return [Array<Hash>]
      def parse(yaml)
        Array(YAML.safe_load(yaml, permitted_classes: [Date]))
      end
    end
  end
end
