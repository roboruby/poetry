# frozen_string_literal: true

require "test_helper"
require "rake"

module Poetry
  module Agent
    # `bin/rails "poetry:feedback[...]"`: the report an agent gets from
    # report_feedback, printed for a person at a terminal.
    class FeedbackTaskTest < Minitest::Test
      def run_task(*)
        capture_io do
          Rake.with_application do |rake|
            load File.expand_path("../../../lib/tasks/poetry/feedback.rake", __dir__)
            rake["poetry:feedback"].invoke(*)
          end
        end
      ensure
        %w[KIND COMPONENT].each { |name| ENV.delete(name) }
      end

      def test_it_prints_the_link_and_what_it_holds
        ENV["KIND"] = "variant"
        ENV["COMPONENT"] = "badge"
        output, = run_task("Badge has no warning variant")

        assert_includes output, "Nothing was sent."
        assert_includes output, "https://github.com/roboruby/poetry/issues/new?template=feedback.yml&" \
                                "title=Feedback%3A+Badge+has+no+warning+variant&kind=variant&component=badge"
        refute_includes output, "labels="
        assert_includes output, "**Kind:** variant"
        assert_includes output, "**About:** badge"
        assert_includes output, "the rake task"
      end

      def test_a_kind_past_what_the_library_lacks_is_kept
        ENV["KIND"] = "check"
        output, = run_task("The check passed a page that raises")

        assert_includes output, "**Kind:** check"
        assert_includes output, "&kind=check&"
      end

      def test_a_comma_in_the_summary_is_kept_and_a_missing_one_stops_with_the_fix
        output, = run_task("No timeline", "no stepper either")

        assert_includes output, "Title: Feedback: No timeline, no stepper either"
        refute_predicate assert_raises(SystemExit) { run_task }, :success?
      end

      # Rails loads every .rake file under an engine's lib/tasks by itself.
      # Loaded a second time by the engine, the task had two bodies and
      # printed its report twice.
      def test_the_task_is_where_rails_loads_it_and_the_engine_does_not_load_it_again
        root = File.expand_path("../../..", __dir__)

        assert_equal ["lib/tasks/poetry/feedback.rake"], Dir.glob("lib/tasks/**/*.rake", base: root)
        refute_includes File.read(File.join(root, "lib/poetry/agent/engine.rb")), "rake_tasks"
      end
    end
  end
end
