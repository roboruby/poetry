# frozen_string_literal: true

require "test_helper"
require "rails/generators"
require "fileutils"
require "generators/poetry/editor/editor_generator"

module Poetry
  # What a run's choice of editors leaves in config/poetry_components.yml,
  # a file that is the app's: the choice where the last one stood, every
  # other line as the app wrote it, and nothing written by a run with
  # nothing new to record. These are in a file of their own, apart from
  # the editor generator's other tests, so a change to what is recorded is
  # judged in seconds and not behind every other run of the generator.
  class EditorChoiceTest < Rails::Generators::TestCase
    tests Poetry::EditorGenerator
    destination File.expand_path("../tmp/editor-choice-dest", __dir__)
    setup :prepare_destination
    # The generator reads the shell for the agent that runs it; a test run
    # has to see the same nothing wherever it is run from.
    setup { Poetry::Generators::EditorChoice.environment = {} }
    teardown { Poetry::Generators::EditorChoice.environment = nil }

    MANIFEST = "config/poetry_components.yml"

    # The app's manifest, written with this text.
    def write_manifest(text)
      path = File.join(destination_root, MANIFEST)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, text)
    end

    # The manifest as a run left it.
    def manifest_text
      File.read(File.join(destination_root, MANIFEST))
    end

    # A run whose choice is already written down writes nothing: the list
    # stays the way the app wrote it, with the comment on its line, and a
    # manifest with no comment is not written again as YAML either.
    def test_a_manifest_that_already_holds_the_choice_is_left_as_written
      write_manifest "# the editors we use\neditors: [cursor] # Sam's\n"
      output = run_generator %w[--editor cursor]

      assert_equal "# the editors we use\neditors: [cursor] # Sam's\n", manifest_text
      refute_includes output, MANIFEST

      write_manifest "editors: [cursor]\n"
      run_generator %w[--editor cursor]

      assert_equal "editors: [cursor]\n", manifest_text
    end

    # A new choice goes where the last one stood, or at the end of a
    # manifest that held none, and every other line of a manifest with
    # comments stays as the app wrote it.
    def test_a_new_choice_is_written_into_a_manifest_with_comments_and_every_other_line_is_kept
      written = <<~YAML
        # What we copied in, and who edits here.
        components:
          button:
            version: 1 # pinned by hand

        # Sam and the agents.
        editors:
        - cursor
        # Our own registry.
        registries: {}
      YAML
      write_manifest written
      output = run_generator %w[--editor vscode,codex]

      assert_match(%r{force\s+config/poetry_components\.yml}, output)
      assert_equal written.sub("- cursor\n", "- vscode\n- codex\n"), manifest_text

      write_manifest "# nothing copied in yet\ncomponents: {}\n"
      run_generator %w[--editor none]

      assert_equal "# nothing copied in yet\ncomponents: {}\neditors: []\n", manifest_text
    end

    # A manifest with no comment in it is written whole as YAML, as every
    # manifest was before.
    def test_a_new_choice_is_written_into_a_manifest_without_comments_as_yaml
      write_manifest "components: {button: {version: 1}}\neditors: [cursor]\n"
      run_generator %w[--editor vscode]

      assert_equal "---\ncomponents:\n  button:\n    version: 1\neditors:\n- vscode\n", manifest_text
    end
  end
end
