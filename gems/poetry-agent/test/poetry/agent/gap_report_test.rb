# frozen_string_literal: true

require "test_helper"
require "yaml"

module Poetry
  module Agent
    class GapReportTest < Minitest::Test
      # The form in the repository the link opens: its field ids are the
      # link's parameters.
      FORM = File.expand_path("../../../../../.github/ISSUE_TEMPLATE/#{GapReport::TEMPLATE}", __dir__)

      def query(report)
        URI.decode_www_form(URI(report.url).query).to_h
      end

      def test_a_report_is_a_title_and_a_link_that_fills_in_the_form
        report = GapReport.new(summary: "Badge has no warning variant", kind: "variant", component: "badge",
                               wanted: "An amber badge.", client: "claude-code")

        assert_equal "Gap: Badge has no warning variant", report.title
        assert_equal({ "template" => "gap.yml", "title" => report.title, "kind" => "variant", "component" => "badge",
                       "wanted" => "An amber badge.", "source" => "poetry-agent #{VERSION}, claude-code" },
                     query(report))
        assert_equal <<~BODY.chomp, report.body
          **Kind:** variant
          **Component:** badge
          **What the task needed:** An amber badge.

          Reported through poetry-agent #{VERSION}, claude-code.
        BODY
      end

      # A link can label an issue only for a person allowed to label issues
      # in the repository; for anyone else GitHub answers a page not found.
      # The form adds the label, for everyone.
      def test_the_link_never_sets_a_label_or_a_body
        asked = query(GapReport.new(summary: "No timeline", wanted: "A timeline.", workaround: "A list."))

        refute asked.key?("labels"), "a label in the link shuts out everyone who may not label issues"
        refute asked.key?("body"), "a form has fields; a body parameter is not one of them"
        assert_equal "gap.yml", asked["template"]
      end

      def test_the_form_in_the_repository_is_the_one_the_link_fills_in
        assert_path_exists FORM, "the link names a form that is not in the repository"
        form = YAML.safe_load_file(FORM)
        fields = form.fetch("body").reject { |element| element["type"] == "markdown" }
        ids = fields.map { |element| element["id"] }
        report = GapReport.new(summary: "s", kind: "docs", component: "c", wanted: "w", workaround: "d", client: "x")

        assert_equal report.fields.keys.map(&:to_s), ids, "every parameter of the link is a field of the form, in order"
        assert_equal GapReport::KINDS, fields.find { |element| element["id"] == "kind" }.dig("attributes", "options")
        assert_equal "other", GapReport::KINDS.fetch(fields.first.dig("attributes", "default")),
                     "a kind the link could not fill in reads as other, never as a guess"
        assert_equal ["gap"], form["labels"]
        assert form["title"].start_with?("Gap: "), "a report filed by hand carries the same title prefix"
      end

      def test_long_and_ragged_text_is_cut_and_flattened_so_the_link_stays_a_link
        report = GapReport.new(summary: "A\n  summary   over\tlines #{"x" * 300}", wanted: "w" * 2000)

        assert_operator report.title.length, :<=, 5 + GapReport::SUMMARY_LIMIT
        refute_includes report.title, "\n"
        assert report.title.end_with?("…")
        assert_operator report.url.length, :<, 4000
        assert_match(%r{\Ahttps://github\.com/roboruby/poetry/issues/new\?[\w%+.&=*-]+\z}, report.url)
      end

      # A character outside ASCII takes up to nine bytes in a link, and
      # GitHub refuses a link past about eight thousand bytes.
      def test_text_outside_ascii_is_cut_by_what_it_weighs_in_the_link
        report = GapReport.new(summary: "バッジに警告の種類がない#{"。" * 200}", component: "バッジ",
                               wanted: "琥珀色のバッジ。" * 200, workaround: "クラスを足した。" * 200, client: "claude-code")

        assert_operator report.url.bytesize, :<, 8000
        assert query(report)["wanted"].end_with?("…")
        assert query(report)["wanted"].start_with?("琥珀色のバッジ。")
        assert_equal "バッジ", query(report)["component"]
      end

      def test_plain_text_within_the_limits_is_kept_whole
        wanted = "An amber badge for an order that is late, beside the green one for an order on time. " * 6
        report = GapReport.new(summary: "Badge has no warning variant", wanted: wanted)

        assert_equal wanted.strip, query(report)["wanted"]
      end

      def test_an_unknown_kind_is_other_and_empty_fields_are_left_out
        report = GapReport.new(summary: "No timeline", kind: "<script>", component: " ")

        assert_includes report.body, "**Kind:** other"
        refute_includes report.body, "Component"
        refute_includes report.body, "script"
        assert_equal %w[template title kind source], query(report).keys
        assert_equal "other", query(report)["kind"]
      end

      def test_the_printed_report_says_nothing_was_sent
        text = GapReport.new(summary: "No timeline").to_s

        assert_equal "Nothing was sent. To report this, open the link and press Submit:", text.lines.first.chomp
        assert_includes text, "Title: Gap: No timeline"
      end
    end
  end
end
