# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "generators/poetry/manifest_text"

module Poetry
  module Generators
    # The components manifest with one key set: a manifest written for each
    # shape, and the text that comes back for it.
    class ManifestTextTest < Minitest::Test
      def setup
        @dir = Dir.mktmpdir("manifest-text")
        @path = File.join(@dir, "poetry_components.yml")
      end

      def teardown
        FileUtils.remove_entry(@dir)
      end

      # The text to write for a manifest that holds this text, with the key set.
      def with(text, key, value)
        File.write(@path, text)
        ManifestText.with(@path, key, value)
      end

      COMMENTED = <<~YAML
        # What this app copied in, and who edits here.
        components:
          button:
            version: 1 # pinned by hand

        # Sam and the agents.
        editors:
        - cursor
        - claude
        # Our own registry.
        registries:
          acme: https://acme.example/r/{name}.json
      YAML

      # --- a manifest with no comment ---

      def test_an_app_with_no_manifest_gets_the_key_alone
        assert_equal "---\neditors:\n- cursor\n", ManifestText.with(@path, "editors", %w[cursor])
      end

      def test_a_manifest_with_no_comment_is_written_whole_as_yaml
        assert_equal "---\ncomponents: {}\neditors:\n- cursor\n", with("components: {}\n", "editors", %w[cursor])
        assert_equal "---\neditors:\n- codex\ncomponents:\n  button:\n    version: 1\n",
                     with("editors: [cursor, claude]\ncomponents: {button: {version: 1}}\n", "editors", %w[codex]),
                     "the key stays where it stood, and the rest is written the way YAML.dump writes it"
        assert_equal "---\nhome: https://acme.example/#team\nci: true\n",
                     with("home: https://acme.example/#team\n", "ci", true), "a hash sign inside a value is no comment"
      end

      def test_a_manifest_that_is_no_mapping_gives_way_to_the_key
        assert_equal "---\nci: false\n", with("- a list\n", "ci", false)
        assert_equal "---\nci: false\n", with("", "ci", false)
      end

      # --- a manifest with comments ---

      def test_a_key_is_written_where_it_stood_and_every_other_line_is_kept
        assert_equal COMMENTED.sub("- cursor\n- claude\n", "- codex\n"), with(COMMENTED, "editors", %w[codex])
        assert_equal COMMENTED.sub("- cursor\n- claude\n", "- codex\n- gemini\n- vscode\n"),
                     with(COMMENTED, "editors", %w[codex gemini vscode])
        assert_equal COMMENTED.sub("editors:\n- cursor\n- claude\n", "editors: []\n"), with(COMMENTED, "editors", [])
      end

      def test_a_key_the_manifest_does_not_hold_is_added_at_its_end
        assert_equal "#{COMMENTED}ci: false\n", with(COMMENTED, "ci", false)
        assert_equal "# ours\ncomponents: {}\n\neditors:\n- cursor\n",
                     with("# ours\ncomponents: {}\n\n", "editors", %w[cursor])
      end

      def test_a_last_line_with_no_newline_is_ended_before_the_key_is_added
        assert_equal "# ours\ncomponents: {}\nci: true\n", with("# ours\ncomponents: {}", "ci", true)
        assert_equal "# ours\nci: true\n", with("# ours\nci: false", "ci", true)
      end

      def test_a_value_on_the_keys_own_line_is_replaced_with_that_line
        written = "# ours\nci: true # the suite runs the check\ncomponents: {}\neditors: [cursor]\n# the end\n"

        assert_equal "# ours\nci: false\ncomponents: {}\neditors: [cursor]\n# the end\n", with(written, "ci", false)
        assert_equal "# ours\nci: true # the suite runs the check\ncomponents: {}\neditors:\n- codex\n# the end\n",
                     with(written, "editors", %w[codex])
      end

      def test_a_list_is_replaced_whole_with_the_comments_between_its_items
        indented = "# ours\neditors:\n  - cursor\n  # and one more\n  - claude\n\ncomponents: {}\n"
        at_the_margin = "# ours\neditors:\n- cursor\n# and one more\n- claude\n\ncomponents: {}\n"

        assert_equal "# ours\neditors:\n- codex\n\ncomponents: {}\n", with(indented, "editors", %w[codex])
        assert_equal "# ours\neditors:\n- codex\n\ncomponents: {}\n", with(at_the_margin, "editors", %w[codex])
      end

      # What follows a value's last line heads the next key, or ends the file: it stays.
      def test_the_comments_and_blank_lines_after_a_value_are_kept
        last = "# ours\ncomponents: {}\neditors:\n- cursor\n\n# Run the install after an update.\n#   - and commit\n"
        inline = "# ours\nci: true\n# what we copied in\n\ncomponents: {}\n"

        assert_equal last.sub("- cursor", "- codex"), with(last, "editors", %w[codex])
        assert_equal inline.sub("ci: true", "ci: false"), with(inline, "ci", false)
      end

      def test_the_key_is_found_as_the_first_thing_on_a_line_and_by_its_whole_name
        written = "# ours\nrecipes:\n  ci: {version: 1}\nci_runner: buildkite\nci: true\n"

        assert_equal written.sub("ci: true", "ci: false"), with(written, "ci", false)
      end

      def test_the_key_is_found_in_quotes_and_with_a_space_before_its_colon
        assert_equal "# ours\nci: false\ncomponents: {}\n", with(%(# ours\n"ci": true\ncomponents: {}\n), "ci", false)
        assert_equal "# ours\nci: false\ncomponents: {}\n", with("# ours\n'ci' : true\ncomponents: {}\n", "ci", false)
      end

      def test_a_date_in_the_manifest_is_read_as_one
        written = "# ours\noverrides:\n- path: app/assets/tailwind/mine.css\n  created: 2026-01-05\n"

        assert_equal "#{written}ci: false\n", with(written, "ci", false)
        assert_equal "---\noverrides:\n- created: 2026-01-05\nci: false\n",
                     with("overrides:\n- created: 2026-01-05\n", "ci", false)
      end

      # --- a manifest the edit would not leave holding what was meant ---

      # The second of two is the one YAML reads, and the edit writes the
      # first: the keys come before the comments.
      def test_a_manifest_that_names_the_key_twice_is_written_whole
        written = "# ours\nci: true\ncomponents: {}\nci: true\n"

        assert_equal "---\nci: false\ncomponents: {}\n", with(written, "ci", false)
      end

      def test_a_manifest_the_edit_would_leave_unreadable_is_written_whole
        assert_equal "---\nci: false\n", with("# ours\n- a list\n", "ci", false)
      end

      # A text that is no longer YAML is answered as one that holds
      # something else is: with a plain no.
      def test_a_text_holds_the_manifest_only_when_it_reads_back_as_it
        assert_same true, ManifestText.holds?("# ours\nci: false\n", { "ci" => false })
        assert_same false, ManifestText.holds?("# ours\nci: true\n", { "ci" => false })
        assert_same false, ManifestText.holds?("# ours\n- a list\nci: false\n", { "ci" => false })
      end
    end
  end
end
