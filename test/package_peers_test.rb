# frozen_string_literal: true

require "test_helper"
require_relative "../tools/releaser/lib/releaser"

# The JavaScript packages that import one another. Each names the others
# it imports as peers, at exactly its own version (the releaser stamps it
# with the versions), and every module it imports from one is there: so no
# range can admit a release that lacks a module, and a module renamed or
# removed in one package goes red here for the others.
class PackagePeersTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  # A module named in an import, an export from, or a dynamic import.
  NAMED = %r{(?:\bfrom|\bimport)\s*\(?\s*["'](@poetry/[^"']+)["']}

  Package = Struct.new(:dir, :json) do
    def name = json.fetch("name")

    def peers = json.fetch("peerDependencies", {})

    # Every family module this package's files name: [file, module].
    def named
      Dir.glob("app/javascript/**/*.js", base: dir).sort.flat_map do |file|
        File.read(File.join(dir, file)).scan(NAMED).map { |(specifier)| [file, specifier] }
      end.uniq
    end

    # Whether the package's exports serve a module it is asked for.
    def serves?(path)
      target = json.fetch("exports").filter_map do |key, file|
        next file if key == path

        before, after = key.split("*", 2)
        file.sub("*", path.delete_prefix(before).delete_suffix(after)) if after && path.start_with?(before)
      end.first
      !target.nil? && File.file?(File.join(dir, target))
    end
  end

  def packages
    @packages ||= Releaser::PACKAGES.map { |dir| File.join(ROOT, dir) }.map do |dir|
      Package.new(dir, JSON.parse(File.read(File.join(dir, "package.json"))))
    end
  end

  # What a package imports of the others: [package, file, module, the other].
  def crossings
    packages.flat_map do |package|
      package.named.filter_map do |file, specifier|
        other = specifier[%r{\A@poetry/[^/]+}]
        [package, file, specifier, other] unless other == package.name
      end
    end
  end

  def test_the_packages_that_import_the_controllers_are_read
    assert_equal %w[@poetry/agent @poetry/motion], crossings.map { |package, *| package.name }.uniq.sort
  end

  def test_a_package_names_each_one_it_imports_as_a_peer_at_its_own_version
    wrong = crossings.map { |package, _, _, other| [package, other] }.uniq.filter_map do |package, other|
      range = package.peers[other]
      "#{package.name} imports #{other} and asks for #{range.inspect}" unless range == package.json["version"]
    end

    assert_empty wrong, "the versions task in tools/releaser writes the range"
  end

  def test_every_module_a_package_imports_of_another_is_served_by_it
    missing = crossings.filter_map do |package, file, specifier, other|
      owner = packages.find { |each| each.name == other }
      "#{package.name}: #{file} imports #{specifier}" unless owner&.serves?(specifier.sub(other, "."))
    end

    assert_empty missing
  end
end
