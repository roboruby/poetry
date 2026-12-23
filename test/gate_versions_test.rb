# frozen_string_literal: true

require "test_helper"
require "rbconfig"
require "tmpdir"
require_relative "support/gate_tree"
require_relative "../tools/gate/runner"

# The versions a pass is remembered for (versions.rb), asked of commands
# the test puts on the search path.
class GateVersionsTest < Minitest::Test
  include GateTree

  # Answers a version and counts that it was asked.
  COMMAND = "#!/bin/sh\necho asked >> \"$ASKED\"\necho \"%s\"\n"
  PLIST = "<dict>\n<key>CFBundleShortVersionString</key>\n\t<string>159.0.8154.59</string>\n</dict>\n"

  def test_the_ruby_and_the_node_are_the_ones_a_unit_s_folder_runs
    on_machine("ruby" => "ruby 4.0.9", "node" => "v26.15.0") do |root|
      versions = Gate::Versions.new(root)

      assert_equal ["v26.15.0", "v26.15.0"], [versions.node("."), versions.node("gems/poetry-core")]
      assert_equal 1, asked, "folders that share the file a version manager reads are asked once"
    end
  end

  def test_a_folder_that_names_its_own_version_is_asked_for_itself
    on_machine("ruby" => "ruby 4.0.9", "node" => "v26.15.0") do |root|
      write(root, "gems/poetry-figma/.tool-versions", "nodejs 24.0.0\n")
      versions = Gate::Versions.new(root)
      [".", "gems/poetry-core", "gems/poetry-figma", "gems/poetry-figma/plugin"].each { |dir| versions.node(dir) }

      assert_equal 2, asked
    end
  end

  def test_a_tool_the_machine_does_not_have_is_none
    on_machine("ruby" => "ruby 4.0.9") do |root|
      with_env("PATH" => File.join(root, "bin")) do
        assert_equal Gate::Versions::NONE, Gate::Versions.new(root).node(".")
      end
    end
  end

  def test_a_tool_that_fails_is_none
    on_machine("node" => "v26") do |root|
      write(root, "bin/node", "#!/bin/sh\nexit 1\n")

      assert_equal Gate::Versions::NONE, Gate::Versions.new(root).node(".")
    end
  end

  def test_the_browser_is_read_from_its_application_without_starting_it
    in_application do |binary|
      with_env("POETRY_CHROME" => binary) do
        assert_equal "#{binary} 159.0.8154.59", Gate::Versions.new(".").browser
      end
    end
  end

  def test_a_browser_that_names_no_version_is_its_size_and_time
    Dir.mktmpdir do |dir|
      binary = File.join(dir, "chromium")
      File.write(binary, "#!/bin/sh\n")
      FileUtils.chmod(0o755, binary)
      File.utime(Time.at(1_800_000_000), Time.at(1_800_000_000), binary)

      with_env("POETRY_CHROME" => binary) { assert_equal "#{binary} 10 1800000000", Gate::Versions.new(".").browser }
    end
  end

  # The real Ruby, once: the unit's own folder decides which it is.
  def test_the_ruby_is_the_running_one_s_description_when_the_folder_runs_it
    Dir.mktmpdir do |dir|
      with_env("PATH" => "#{RbConfig::CONFIG["bindir"]}#{File::PATH_SEPARATOR}#{ENV.fetch("PATH")}") do
        assert_equal RUBY_DESCRIPTION, Gate::Versions.new(dir, Gate::Run::CLEAN).ruby(".")
      end
    end
  end

  private

  # A folder whose bin holds the commands, first on the search path.
  def on_machine(commands)
    Dir.mktmpdir do |dir|
      commands.each do |name, version|
        write(dir, "bin/#{name}", format(COMMAND, version))
        FileUtils.chmod(0o755, File.join(dir, "bin", name))
      end
      FileUtils.mkdir_p(File.join(dir, "gems/poetry-core"))
      with_env("PATH" => "#{dir}/bin#{File::PATH_SEPARATOR}#{ENV.fetch("PATH")}", "ASKED" => "#{dir}/asked") { yield dir }
    end
  end

  def asked = File.readlines(ENV.fetch("ASKED")).size

  # An application as a Mac lays one out, its Info.plist two folders above the binary.
  def in_application
    Dir.mktmpdir do |dir|
      binary = File.join(dir, "Chrome.app/Contents/MacOS/Chrome")
      write(dir, "Chrome.app/Contents/MacOS/Chrome", "")
      write(dir, "Chrome.app/Contents/Info.plist", PLIST)
      FileUtils.chmod(0o755, binary)
      yield binary
    end
  end
end
