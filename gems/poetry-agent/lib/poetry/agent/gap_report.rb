# frozen_string_literal: true

require "uri"

module Poetry
  module Agent
    # Something the library lacked for a task, written up so its owner can
    # hear of it: a component, a variant, an option or a block that was
    # missing, or documentation that was wrong. An agent that works around
    # a gap usually tells no one; this turns what it knows into an issue a
    # person can file with one click.
    #
    # Nothing is sent from here. The report is a title, a body and a link
    # that opens the repository's gap report form with its fields filled
    # in; the person the agent is working for reads it and decides.
    #
    # The link names a form, never a label. A link can label an issue only
    # for a person allowed to label issues there, and for anyone else
    # GitHub answers a page not found. The form (`.github/ISSUE_TEMPLATE`
    # in the repository) adds the label for every reporter, and a person
    # with no agent can open the same form by hand.
    #
    # @example
    #   report = GapReport.new(summary: "Badge has no warning variant", kind: "variant", component: "badge")
    #   report.url # => "https://github.com/roboruby/poetry/issues/new?template=gap.yml&title=Gap%3A+Badge+has+..."
    class GapReport
      # Where a report is filed.
      ISSUES = "https://github.com/roboruby/poetry/issues/new"
      # The form a report is filed through: a file under
      # `.github/ISSUE_TEMPLATE` on the repository's default branch, whose
      # field ids are this link's parameters.
      TEMPLATE = "gap.yml"
      # What a gap can be: the options of the form's kind field.
      KINDS = %w[component variant option block docs other].freeze
      # The most characters kept of the summary, and of each longer field:
      # the whole report has to fit in a link.
      SUMMARY_LIMIT = 120
      # The most characters kept of each longer field.
      FIELD_LIMIT = 600
      # The most bytes a short field may take in the link once encoded.
      # Text outside ASCII takes up to nine bytes a character there, and
      # GitHub refuses a link past about eight thousand bytes.
      SUMMARY_BYTES = 480
      # The most bytes each longer field may take in the link once encoded.
      FIELD_BYTES = 2400

      # A report of one gap; every field but the summary is optional.
      #
      # @param summary [String] the gap in one line
      # @param kind [String] one of {KINDS}; anything else reads as "other"
      # @param component [String, nil] the component or block it concerns
      # @param wanted [String, nil] what the task needed
      # @param workaround [String, nil] what was done instead
      # @param client [String, nil] the agent that met the gap, as it named itself
      def initialize(summary:, kind: "other", component: nil, wanted: nil, workaround: nil, client: nil)
        @summary = clip(summary, SUMMARY_LIMIT, SUMMARY_BYTES)
        @kind = KINDS.include?(kind.to_s) ? kind.to_s : "other"
        @component = clip(component, SUMMARY_LIMIT, SUMMARY_BYTES)
        @wanted = clip(wanted, FIELD_LIMIT, FIELD_BYTES)
        @workaround = clip(workaround, FIELD_LIMIT, FIELD_BYTES)
        @client = clip(client, SUMMARY_LIMIT, SUMMARY_BYTES)
      end

      # The issue's title.
      #
      # @return [String]
      def title
        "Gap: #{@summary}"
      end

      # Where the report came from: this gem's version and, when it named
      # itself, the agent that met the gap.
      #
      # @return [String]
      def source
        ["poetry-agent #{Poetry::Agent::VERSION}", (@client unless @client.empty?)].compact.join(", ")
      end

      # What the form's fields are filled with, by the field's id in the
      # form. A field with nothing to say is left out.
      #
      # @return [Hash{Symbol => String}]
      def fields
        { kind: @kind, component: @component, wanted: @wanted, workaround: @workaround, source: source }
          .reject { |_id, value| value.empty? }
      end

      # The report as text: one labelled line per thing known, then where
      # the report came from. What a person reads before opening the link.
      #
      # @return [String]
      def body
        lines = { "Kind" => @kind, "Component" => @component, "What the task needed" => @wanted,
                  "What was done instead" => @workaround }.filter_map do |label, value|
          "**#{label}:** #{value}" unless value.empty?
        end
        (lines + ["", "Reported through #{source}."]).join("\n")
      end

      # The link that opens the gap report form with the report filled in.
      # It sets no label: the form does that, for every reporter.
      #
      # @return [String]
      def url
        "#{ISSUES}?#{URI.encode_www_form({ template: TEMPLATE, title: title }.merge(fields))}"
      end

      # The report as an agent or a terminal shows it: that nothing was
      # sent, the link, then what the link holds.
      #
      # @return [String]
      def to_s
        ["Nothing was sent. To report this, open the link and press Submit:", url, "",
         "What it holds:", "Title: #{title}", body].join("\n")
      end

      private

      # A field as one clean run of text, cut to a length in characters and
      # then to a size in the link, where a character outside ASCII takes
      # several bytes.
      def clip(text, limit, bytes)
        text = text.to_s.gsub(/\s+/, " ").strip
        text = "#{text[0, limit - 1].rstrip}…" if text.length > limit
        text = "#{text[0, text.length - 2].rstrip}…" while URI.encode_www_form_component(text).bytesize > bytes
        text
      end
    end
  end
end
