# frozen_string_literal: true

require "open3"

module Gate
  # What the gate cannot go on from: a ref git does not know, a unit nobody
  # declared, a workflow it cannot read. The command line ends with status 2.
  class Failure < StandardError; end

  # The gate's questions to git, each answered from one process.
  module Git
    module_function

    # @param root [String] the checkout
    # @param arguments [Array<String>] a git command
    # @return [String] what it printed
    # @raise [Failure] when git refuses
    def read(root, *arguments)
      out, err, status = Open3.capture3("git", "-C", root, *arguments)
      raise Failure, "git #{arguments.first}: #{err.lines.first.to_s.strip}" unless status.success?

      out
    end

    # The paths a git command lists, when it separates them with NUL (-z).
    #
    # @param root [String]
    # @return [Array<String>]
    def paths(root, *) = read(root, *).split("\0")

    # @param root [String]
    # @return [String] the commit checked out
    def head(root) = read(root, "rev-parse", "HEAD").strip
  end
end
