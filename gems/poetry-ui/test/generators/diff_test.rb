# frozen_string_literal: true

require "test_helper"
require "rails/generators"
require "generators/poetry/diff/diff_generator"
require "generators/poetry/add/add_generator"
require "generators/poetry/block/block_generator"

module Poetry
  # poetry:diff - the copy-in drift report. Read-only by contract:
  # every test asserts on the printed report and that nothing was written.
  class DiffGeneratorTest < Rails::Generators::TestCase
    tests Poetry::DiffGenerator
    destination File.expand_path("../tmp/diff-dest", __dir__)
    setup :prepare_destination

    def test_no_manifest_reports_nothing_to_diff
      output = run_generator

      assert_match(/no copy-ins recorded/, output)
    end

    def test_pristine_copy_reports_all_files_match
      add %w[Icon]

      output = run_generator

      assert_match(/same.*icon - copied at #{Regexp.escape(Poetry::Ui::VERSION)}, gem ships/o, output)
      assert_match(/all files match/, output)
    end

    # The overrides ledger beside the components writes `created:` as a
    # bare YAML date; the manifest still loads.
    def test_manifest_with_a_dated_overrides_ledger_still_diffs
      add %w[Icon]
      manifest = File.join(destination_root, "config/poetry_components.yml")
      ledger = "overrides:\n  - cn: cn-button\n    files: [app/assets/tailwind/brand.css]\n    " \
               "reason: brand\n    created: 2026-09-24\n"
      File.write(manifest, "#{File.read(manifest)}#{ledger}")

      output = run_generator

      assert_match(/all files match/, output)
    end

    def test_edited_copy_reports_the_differing_file_with_line_counts
      add %w[Icon]
      component = File.join(destination_root, "app/components/poetry/ui/icon/component.rb")
      File.write(component, "#{File.read(component)}\n# local tweak\n")

      output = run_generator

      assert_match(/drift.*icon - copied at/, output)
      assert_match(/component\.rb: differs \(app \d+ lines, gem \d+ lines\)/, output)
    end

    def test_missing_file_points_at_poetry_add
      add %w[Icon]
      FileUtils.rm(File.join(destination_root, "app/components/poetry/ui/icon/preview.rb"))

      output = run_generator

      assert_match(/preview\.rb: not copied locally/, output)
      assert_match(/poetry:add icon/, output)
    end

    def test_local_only_file_is_reported_as_yours
      add %w[Icon]
      File.write(File.join(destination_root, "app/components/poetry/ui/icon/notes.md"), "mine\n")

      output = run_generator

      assert_match(/notes\.md: local-only \(yours\)/, output)
    end

    def test_remote_entries_report_their_source_address
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/poetry_components.yml"),
                 { "components" => { "fancy-chart" => { "source" => "@acme/fancy-chart" } } }.to_yaml)

      output = run_generator

      assert_match(%r{remote\s+fancy-chart - installed from @acme/fancy-chart, with no file digests on record}, output)
      assert_match(%r{poetry:add @acme/fancy-chart}, output)
    end

    def test_blocks_report_matches_and_edits_with_the_app_owned_caveat
      block "stepper"
      block "top-nav"
      edited = File.join(destination_root, "app/views/blocks/_top_nav.html.erb")
      File.write(edited, File.read(edited).sub("<%", "<!-- edited -->\n<%"))

      output = run_generator

      assert_match(/app-owned starting points/, output)
      assert_match(/same.*stepper - matches the gem's current template/, output)
      assert_match(/edited.*top-nav - differs from the gem's current template/, output)
    end

    # A copy the gem no longer ships is reported gone, with the version it
    # was copied at.
    def test_a_component_the_gem_no_longer_ships_is_reported_gone
      write_manifest("retired-widget" => { "version" => "0.1.0" })

      output = run_generator

      assert_match(/gone\s+retired-widget - copied at 0\.1\.0, no longer shipped by poetry-ui/, output)
    end

    # A record that says nothing of its version reads as copied at an
    # unknown one.
    def test_a_record_with_no_version_reads_as_copied_at_an_unknown_one
      add %w[Icon]
      write_manifest("icon" => nil)

      output = run_generator

      assert_match(/same\s+icon - copied at unknown, gem ships #{Regexp.escape(Poetry::Ui::VERSION)}: all files match/o,
                   output)
    end

    def test_without_copied_blocks_there_is_no_blocks_caveat
      add %w[Icon]

      refute_match(/app-owned starting points/, run_generator)
    end

    # A component that ships a folder of its own is compared file by file.
    def test_a_component_with_a_folder_of_its_own_compares_its_files
      add %w[Tooltip]

      assert_match(/same\s+tooltip - copied at .*: all files match/, run_generator)
    end

    # The app's own files are listed in path order, and only files.
    def test_local_only_files_are_listed_in_path_order
      add %w[Icon]
      dir = File.join(destination_root, "app/components/poetry/ui/icon")
      FileUtils.mkdir_p(File.join(dir, "notes"))
      %w[notes/a.md notes-b.md notes.md].each { |name| File.write(File.join(dir, name), "mine\n") }

      local = run_generator.scan(/^\s+(\S+): local-only \(yours\)$/).flatten

      assert_equal %w[notes-b.md notes.md notes/a.md], local
    end

    def test_diff_never_writes
      add %w[Icon]
      component = File.join(destination_root, "app/components/poetry/ui/icon/component.rb")
      File.write(component, "# gutted\n")
      before = snapshot(destination_root)

      run_generator

      assert_equal before, snapshot(destination_root), "poetry:diff must be read-only"
    end

    private

    def add(names)
      AddGenerator.new(names, [], destination_root: destination_root).invoke_all
    end

    def block(name)
      BlockGenerator.new([name], [], destination_root: destination_root).invoke_all
    end

    def write_manifest(components)
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/poetry_components.yml"), { "components" => components }.to_yaml)
    end

    def snapshot(root)
      Dir[File.join(root, "**/*")].select { |f| File.file?(f) }.sort.to_h { |f| [f, File.read(f)] }
    end
  end
end
