# frozen_string_literal: true

require "pathname"

module Poetry
  module Ui
    # A rake task's dry run: with `DRY_RUN=1` a task that writes a file
    # says what it would do to it and writes nothing. One wording for every
    # task, so a reader (and `bin/poetry <command> --dry-run`, which reads
    # these lines for its receipt) meets the same three verbs.
    #
    # @example In a task
    #   if Poetry::Ui::DryRun.on?
    #     puts Poetry::Ui::DryRun.line(path, content, root: Rails.root)
    #   else
    #     path.write(content)
    #   end
    #
    # @api private
    module DryRun
      # The switch a task reads.
      SWITCH = "DRY_RUN"

      module_function

      # Whether this run only says what it would write.
      #
      # @return [Boolean]
      def on?
        ENV[SWITCH] == "1"
      end

      # What writing this content to this path would do.
      #
      # @param path [String, Pathname] the file
      # @param content [String, nil] what would be written; nil where only
      #   the path is known, which counts as a change
      # @return [Symbol] :create, :update or :identical
      def state(path, content)
        path = Pathname.new(path)
        return :create unless path.exist?

        !content.nil? && path.read == content ? :identical : :update
      end

      # The line a dry run prints for one file: `would create <path>`,
      # `would update <path>` or `identical <path>`, the path from the app's root.
      #
      # @param path [String, Pathname] the file
      # @param content [String, nil] what would be written (see {.state})
      # @param root [String, Pathname] the app root
      # @return [String]
      def line(path, content, root:)
        relative = Pathname.new(path).expand_path.relative_path_from(Pathname.new(root).expand_path)
        state = state(path, content)
        state == :identical ? "identical #{relative}" : "would #{state} #{relative}"
      end
    end
  end
end
