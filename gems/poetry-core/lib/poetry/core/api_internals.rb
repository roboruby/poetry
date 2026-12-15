# frozen_string_literal: true

module Poetry
  module Core
    # The namespaces a gem hides from its reference with `@api private`,
    # read from source without booting and without YARD. A class or module
    # whose leading docstring carries the tag is internal, and so is
    # everything nested under it; a constant assigned a `Struct.new`,
    # `Data.define`, `Class.new` or `Module.new` counts as a namespace too.
    # The registry writes the list beside the components (its "internals"
    # section) so `poetry check` can tell a host it reached past the
    # documented surface.
    module ApiInternals
      # The docstring line that hides a namespace from the reference.
      TAG = "# @api private"

      # The tagged namespaces under a gem root, top-most only (a namespace
      # nested under a tagged one is covered by the prefix), sorted.
      #
      # @param root [String, Pathname] the gem root (app/ and lib/ are read)
      # @return [Array<String>] fully qualified names
      def self.scan(root)
        require "prism"
        paths = Dir.glob(File.join(root.to_s, "{app,lib}", "**", "*.rb")).flat_map do |file|
          source = File.read(file)
          result = Prism.parse(source, filepath: file)
          next [] unless result.success?

          visitor = Visitor.new(own_line_comments(source, result.comments), blank_lines(source))
          result.value.accept(visitor)
          visitor.paths
        end
        paths = paths.uniq.sort
        paths.reject { |path| paths.any? { |other| other != path && path.start_with?("#{other}::") } }
      end

      # Each line a comment of its own covers, to the comment's text. A comment
      # after code on its line belongs to that code and is left out. Read from
      # the parse's comments, not from prism's attachment: prism 2 attaches a
      # comment above a class to the statements around it, and the host's
      # bundle decides which prism loads.
      #
      # @param source [String] the file's text
      # @param comments [Array<Prism::Comment>] every comment prism read from the file, after-code ones included
      # @return [Hash{Integer => String}] each line number to its comment, stripped
      # @api private
      def self.own_line_comments(source, comments)
        lines = source.lines
        comments.each_with_object({}) do |comment, found|
          at = comment.location
          next unless lines[at.start_line - 1].byteslice(0, at.start_column).strip.empty?

          (at.start_line..at.end_line).each { |line| found[line] = comment.slice.strip }
        end
      end

      # The numbers of the lines that hold nothing but whitespace.
      #
      # @param source [String] the file's text
      # @return [Set<Integer>]
      # @api private
      def self.blank_lines(source)
        source.lines.each_with_index.filter_map { |text, index| index + 1 if text.strip.empty? }.to_set
      end

      # Whether a written constant path is one of the internals or sits
      # under one.
      #
      # @param path [String] a fully qualified constant name as written
      # @param internals [Array<String>] the top-most internal namespaces
      # @return [Boolean]
      def self.internal?(path, internals)
        internals.any? { |namespace| path == namespace || path.start_with?("#{namespace}::") }
      end

      # Collects the tagged namespaces of one file, tracking the nesting.
      # @api private
      class Visitor < Prism::Visitor
        # The receivers whose new or define turns a constant into a namespace.
        NAMESPACE_FACTORIES = %w[Struct Data Class Module].freeze

        # The tagged namespaces found so far, in source order.
        attr_reader :paths

        # Starts with an empty nesting and no paths.
        #
        # @param comments [Hash{Integer => String}] the file's own-line comments by line
        # @param blank [Set<Integer>] the file's blank lines
        def initialize(comments, blank)
          @comments = comments
          @blank = blank
          @nesting = []
          @paths = []
          super()
        end

        # Tracks the module's name while its body is walked.
        def visit_module_node(node)
          with_namespace(node.constant_path.slice, node) { super }
        end

        # Tracks the class's name while its body is walked.
        def visit_class_node(node)
          with_namespace(node.constant_path.slice, node) { super }
        end

        # Records a tagged constant assigned through a namespace factory.
        def visit_constant_write_node(node)
          value = node.value
          if value.is_a?(Prism::CallNode) && %i[new define].include?(value.name) &&
             value.receiver.respond_to?(:slice) && NAMESPACE_FACTORIES.include?(value.receiver.slice) && tagged?(node)
            @paths << (@nesting + [node.name.to_s]).join("::")
          end
          super
        end

        private

        # Whether the node's leading comments carry the tag: the comments on
        # lines of their own between the node and the code before it, blank
        # lines among them.
        def tagged?(node)
          line = node.start_line - 1
          while @comments.key?(line) || @blank.include?(line)
            return true if @comments[line] == TAG

            line -= 1
          end
          false
        end

        # Nests the name for the block, recording the path when the node is tagged.
        def with_namespace(name, node)
          parts = name.split("::")
          @nesting.concat(parts)
          @paths << @nesting.join("::") if tagged?(node)
          yield
        ensure
          parts.size.times { @nesting.pop }
        end
      end
    end
  end
end
