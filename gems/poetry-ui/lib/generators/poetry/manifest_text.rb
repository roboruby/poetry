# frozen_string_literal: true

require "yaml"
require "date"

module Poetry
  module Generators
    # The components manifest's text with one top-level key set: how the
    # installer writes the keys it keeps there (`editors:`, `ci:`) into a
    # file that is the app's.
    #
    # A manifest that holds a comment is edited as text. The key's own
    # lines are written again where they stand, or at the file's end when
    # the key is new, and every other line stays as the app wrote it. A
    # manifest with no comment is written whole as YAML, which is how every
    # manifest was written before, so such a file comes out as it always
    # did. So is one the edit would not leave holding what was meant (a
    # key the file names twice, say): the keys come before the comments.
    #
    # @example
    #   Poetry::Generators::ManifestText.with("config/poetry_components.yml", "editors", %w[claude])
    #
    # @api private
    module ManifestText
      # A comment, anywhere in a file: a hash sign that starts a line or follows a space.
      COMMENT = /(?:\A|\s)#/
      # A line that is not the next key: an indented one, an item of a list
      # written at the margin, a comment, a blank one.
      INSIDE = /\A(?:\s|#|-\s)/
      # A comment at the margin or a blank line. After a value's last line
      # it heads what follows, so it is none of the value's.
      BETWEEN = /\A(?:#|\s*\z)/

      module_function

      # The text to write so the manifest holds the key with this value.
      #
      # @param path [String] the manifest, which need not exist yet
      # @param key [String] a top-level key
      # @param value [Object] what the key is to hold
      # @return [String]
      def with(path, key, value)
        text = File.exist?(path) ? File.read(path) : ""
        held = YAML.safe_load(text, permitted_classes: [Date])
        whole = (held.is_a?(Hash) ? held : {}).merge(key => value)
        return YAML.dump(whole) unless text.match?(COMMENT)

        edited = edit(text, key, YAML.dump(key => value).delete_prefix("---\n"))
        holds?(edited, whole) ? edited : YAML.dump(whole)
      end

      # The text with the entry in the place of the key's own lines, or at
      # the end of a text that has no such key. The key's lines run to the
      # next key at the margin, less the comments and blank lines that head it.
      #
      # @param text [String] the manifest as written
      # @param key [String] a top-level key
      # @param entry [String] the key and its value as YAML, a line or several
      # @return [String]
      def edit(text, key, entry)
        lines = text.sub(/(?<!\n)\z/, "\n").lines
        first = lines.index { |line| line.match?(/\A(["']?)#{key}\1\s*:\s/) } || lines.size
        rest = lines.drop(first + 1).take_while { |line| line.match?(INSIDE) }
        rest = rest.reverse.drop_while { |line| line.match?(BETWEEN) }
        lines[first, rest.size + 1] = entry
        lines.join
      end

      # Whether a text reads back as the manifest that was meant. One that
      # is no longer YAML does not.
      #
      # @param text [String] the edited manifest
      # @param whole [Hash] what the manifest is to hold
      # @return [Boolean]
      def holds?(text, whole)
        YAML.safe_load(text, permitted_classes: [Date]) == whole
      rescue Psych::SyntaxError
        false
      end
    end
  end
end
