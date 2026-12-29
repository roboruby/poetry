# frozen_string_literal: true

module Gate
  # The gems of the family, and what each one's chain reads of the tree:
  # its own folder, the gems in its bundle, and a few files outside both.
  #
  # A gem's bundle is read from the tree, never by starting Bundler: the
  # siblings its gemspec depends on, the ones its Gemfile names (a
  # dependency of the tests counts: only poetry-docs' bundle has
  # poetry-motion), the path gems its Gemfile.lock lists when it has one,
  # and what each of those depends on in turn through its gemspec.
  class Family
    # What a gem's chain reads outside its own folder and its bundle, as
    # patterns over paths from the repository's root. A path one of them
    # matches is that gem's too: a change to it reaches the gem, and its
    # content is part of what a pass of the gem is remembered for. Each
    # entry was found by reading the chain. test/gate_family_test.rb holds
    # the list against the siblings the gems name by path, which is as far
    # as a search goes: a chain that comes to read another file out there
    # owes a line here.
    READS = {
      # A test holds the feedback report to the repository's issue form, and
      # its package's tests hold the docs' controllers, which have no package.
      "poetry-agent" => [%r{\A\.github/ISSUE_TEMPLATE/}, %r{\Agems/poetry-docs/app/javascript/}],
      # Its changelog page is built from every gem's CHANGELOG.md and the
      # umbrella's, and a test holds the plugin the repository publishes to
      # its skill catalog.
      "poetry-docs" => [%r{\A(gems/[^/]+/)?CHANGELOG\.md\z}, %r{\A(plugins|\.claude-plugin|\.agents)/}],
      # A test of the eval holds its host's server to poetry-agent's bundle
      # and executable, and another the inbox providers to
      # poetry-simple_icons' brands.
      "poetry-ui" => [%r{\Agems/poetry-agent/(Gemfile\z|exe/)},
                      %r{\Agems/poetry-simple_icons/icons/brands\.tsv\z}]
    }.freeze
    # A path inside a gem, from the repository's root.
    INSIDE = %r{\Agems/([^/]+)/}
    # A sibling a gemspec depends on, and one a Gemfile names.
    DEPENDENCY = /^\s*\w+\.add(?:_runtime|_development)?_dependency\(?\s*["'](poetry-[\w-]+)["']/
    NAMED = /^\s*gem\s+["'](poetry-[\w-]+)["']/

    # @return [String] the repository's root
    attr_reader :root

    # @param root [String]
    def initialize(root)
      @root = root
      @bundles = {}
    end

    # @return [Array<String>] every folder under gems/
    def gems
      @gems ||= Dir.children(File.join(root, "gems")).select { |name| File.directory?(folder(name)) }.sort
    end

    # @param gem [String]
    # @return [Array<String>] the siblings in its bundle
    def bundle(gem)
      @bundles[gem] ||= begin
        direct = (depended(gem) | named(gem) | locked(gem)) & gems
        (direct | direct.flat_map { |sibling| runtime(sibling) }).sort - [gem]
      end
    end

    # @param path [String] from the repository's root
    # @return [Array<String>] the gems whose chain reads it: the one it is inside, and each that reads it from outside
    def owners(path)
      readers = READS.select { |_gem, patterns| patterns.any? { |pattern| pattern.match?(path) } }.keys
      [path[INSIDE, 1], *readers].compact.uniq
    end

    private

    def folder(gem) = File.join(root, "gems", gem)

    # @return [Array<String>] the siblings the gem's gemspec depends on
    def depended(gem)
      Dir.glob(File.join(folder(gem), "*.gemspec")).flat_map { |spec| File.read(spec).scan(DEPENDENCY).flatten }.uniq
    end

    # @return [Array<String>] the siblings the gem's Gemfile names
    def named(gem) = text(gem, "Gemfile").scan(NAMED).flatten.uniq

    # @return [Array<String>] the path gems the gem's Gemfile.lock lists
    def locked(gem)
      sections = text(gem, "Gemfile.lock").split(/\n{2,}/).select { |section| section.start_with?("PATH") }
      sections.flat_map { |section| section.scan(/^    (\S+) \(/).flatten }.uniq
    end

    # @return [Array<String>] the siblings a gem brings into any bundle that holds it
    def runtime(gem, seen = [gem])
      ((depended(gem) & gems) - seen).flat_map { |sibling| [sibling, *runtime(sibling, seen << sibling)] }.uniq
    end

    def text(gem, name)
      path = File.join(folder(gem), name)
      File.exist?(path) ? File.read(path) : ""
    end
  end
end
