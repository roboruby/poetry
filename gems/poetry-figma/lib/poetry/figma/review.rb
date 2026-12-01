# frozen_string_literal: true

require "fileutils"
require "json"

module Poetry
  module Figma
    # A designer's review from the plugin's Review panel, sent through the
    # bridge or copied, turned into what Poetry takes: the token file for
    # `bin/rails "poetry:figma:import[...]"` ({TokenPull}), and the component
    # overrides, their declarations and the change requests ({ComponentPull}).
    # The same work as `send pull-tokens` and `send pull-components`, without
    # Figma open: the review carries the file's tokens and its edited
    # variants as they stood when the designer sent it.
    #
    # @example
    #   review = Poetry::Figma::Review.new(JSON.parse(File.read(path)), plan: plan, sources: sources)
    #   puts review.write("tmp/figma-review")
    class Review
      # @return [TokenPull]
      attr_reader :tokens
      # @return [ComponentPull]
      attr_reader :components

      # @param review [Hash] the review file
      # @param plan [Hash] the plan the file was built from
      # @param sources [Hash] that plan's sources.json
      # @param host_css [String, nil] the app's design-overrides.css
      # @param force [Boolean] take the file's token values where the app changed them too
      # @raise [ArgumentError] when the file is not a review
      def initialize(review, plan:, sources:, host_css: nil, force: false)
        raise ArgumentError, "not a Poetry review" unless review["kind"] == "poetry-figma-review"

        @review = review
        @tokens = TokenPull.new(review.fetch("tokens"), host_css: host_css, force: force)
        @components = ComponentPull.new(plan: plan, sources: sources, edits: Array(review["components"]),
                                        library: review["library"])
      end

      # Writes the proposals into +out+ and returns the report.
      #
      # @param out [String] a directory
      # @return [String]
      def write(out)
        FileUtils.mkdir_p(out)
        lines = ["Review of #{@review["library"]} sent #{@review["at"]}.", ""]
        if @tokens.changes.empty?
          lines << "No token edits."
        else
          path = File.join(out, "figma-tokens.json")
          File.write(path, JSON.pretty_generate(@tokens.tokens))
          lines << @tokens.report(path)
        end
        lines << ""
        if @components.edits.empty? && @components.requests.empty?
          lines << "No component edits."
        else
          File.write(File.join(out, "figma-overrides.css"), @components.css)
          File.write(File.join(out, "overrides.yml"), @components.declarations)
          unless @components.requests.empty?
            File.write(File.join(out, "change-requests.md"),
                       @components.change_requests)
          end
          lines << @components.report
          lines << "Wrote #{out}: figma-overrides.css (for #{ComponentPull::OVERRIDES_FILE}, imported after the " \
                   "theme), overrides.yml (for config/poetry_components.yml)" \
                   "#{", change-requests.md" unless @components.requests.empty?}"
        end
        lines.join("\n")
      end
    end
  end
end
