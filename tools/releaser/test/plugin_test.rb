# frozen_string_literal: true

require "test_helper"

# Against the real tree: what poetry-figma needs of its plugin's build, the
# build itself, and the check that a built gem carries it.
class PluginTest < Minitest::Test
  ROOT = Releaser::ROOT
  Plugin = Releaser::Plugin

  def test_the_outputs_are_what_the_manifest_and_the_executable_read
    manifest = JSON.parse(File.read(File.join(ROOT, Plugin::DIR, "manifest.json")))
    executable = File.read(File.join(Releaser.gem_dir(Plugin::GEM, ROOT), "exe", "poetry-figma"))
    read = [manifest["main"], manifest["ui"]] + executable.scan(%r{plugin/(dist/[\w.]+)}).flatten

    assert_equal read.uniq.sort, Plugin::OUTPUTS.map { |file| "dist/#{file}" }.sort
  end

  def test_missing_names_the_outputs_a_gem_would_ship_without
    packed = Plugin::OUTPUTS.map { |file| "plugin/dist/#{file}" }

    assert_empty Plugin.missing(packed + ["lib/poetry/figma.rb"])
    assert_equal ["plugin/dist/code.js"], Plugin.missing(packed - ["plugin/dist/code.js"])
  end

  def test_the_build_writes_every_output_and_nothing_left_from_before
    skip "#{Plugin::DIR} needs `npm ci --ignore-scripts`" unless
      File.directory?(File.join(ROOT, Plugin::DIR, "node_modules", "esbuild"))
    FileUtils.mkdir_p(Plugin.dist(ROOT))
    File.write(File.join(Plugin.dist(ROOT), "stale.js"), "old")

    dist = Plugin.run(ROOT)

    assert_equal Plugin::OUTPUTS.sort, Dir.children(dist).sort
    Plugin::OUTPUTS.each { |file| refute_empty File.read(File.join(dist, file)), file }
  end
end
