# frozen_string_literal: true

require_relative "git"

module Gate
  # What a change reaches. A changed path under gems/<gem>/ reaches that
  # gem and every gem whose bundle holds it; a path some gem's chain reads
  # from outside its folder (Family::READS) reaches that gem the same way.
  # The root's own chain runs whenever anything changed: its tests read the
  # whole tree. A package's tests are reached when its gem is, and when the
  # workflow that lists the packages changed.
  #
  # A path outside gems/ that no gem reads reaches only the root when
  # ROOT_ONLY knows its kind, and everything otherwise: .tool-versions,
  # .ruby-version and VERSION, which every gem runs under, .gitignore,
  # which says what the tree is, a gem's folder that is gone, and any
  # file of a kind nobody has read yet. It errs toward running more.
  class Reach
    # The paths outside gems/ that only the root's own chain reads: the
    # umbrella's code, tests, tasks and bundle, the tools and commands
    # (tested by the root's chain; no gem's default chain loads one), the
    # root's own lint and documentation settings, the commit hook (a root
    # test), CI's files, and prose no chain reads. The umbrella's
    # CHANGELOG.md and the issue form are not here: a gem reads each.
    ROOT_ONLY = [
      %r{\A(bin|lib|rakelib|test|tools)/},
      /\A(Gemfile|Rakefile|poetry\.gemspec)\z/,
      /\A\.(rubocop-umbrella\.yml|yardopts|yard-lint\.yml|yard_coverage|yard_coverage_all)\z/,
      %r{\A\.git(hooks|hub)/},
      /\A(AGENTS\.md|README\.md|LICENSE\.txt)\z/
    ].freeze
    # Why the root's own chain is reached by any change.
    ANYTHING = "something changed, and the root's chain reads the whole tree"

    # The paths that differ between a ref and HEAD, with those not yet
    # committed and those git does not know and does not ignore. A file
    # moved is read as one removed and one added, so both ends count.
    #
    # @param root [String] the checkout
    # @param ref [String] a commit, a branch or a tag
    # @return [Array<String>] the paths, from the repository's root
    def self.changed(root, ref)
      committed = Git.paths(root, "diff", "--name-only", "--no-renames", "-z", ref, "HEAD")
      pending = Git.paths(root, "diff", "--name-only", "--no-renames", "-z", "HEAD")
      (committed | pending | Git.paths(root, "ls-files", "-z", "--others", "--exclude-standard")).sort
    end

    # @param path [String] from the repository's root, outside gems/
    # @return [Boolean] whether only the root's own chain reads it
    def self.root_only?(path) = ROOT_ONLY.any? { |pattern| pattern.match?(path) }

    # @param family [Family]
    # @param paths [Array<String>] the changed paths
    # @param whole [String, nil] why every unit is reached whatever changed, when one is
    def initialize(family, paths, whole: nil)
      @family = family
      @paths = paths
      @whole = whole
      @changed = {}
      @read = {}
      paths.each { |path| note(path) }
    end

    # @param family [Family]
    # @param why [String]
    # @return [Reach] every unit, for the one reason
    def self.everything(family, why) = new(family, [], whole: why)

    # @param unit [Unit]
    # @return [String, nil] why the unit is reached, nil when it is not
    def why(unit)
      return @whole if @whole
      return if @paths.empty?
      return ANYTHING if unit.gem.nil?

      nearest = [@changed[unit.gem], through(unit.gem)].compact
      nearest.empty? ? @read[unit.gem] || listed(unit) : nearest.join(", and ")
    end

    private

    def listed(unit)
      "#{unit.from} lists it, and changed" if unit.from && @paths.include?(unit.from)
    end

    # Reads one changed path: the gems it is theirs to read, or that it
    # reaches everything.
    def note(path)
      owners = @family.owners(path)
      return owners.each { |gem| own(gem, path) } if owners.any? && (owners - @family.gems).empty?

      @whole ||= "#{path} reaches every unit" unless owners.empty? && self.class.root_only?(path)
    end

    # A gem a path is inside has changed; one that reads the path from
    # outside its folder is reached for that file.
    def own(gem, path)
      return @changed[gem] ||= "#{gem} changed" if path.start_with?("gems/#{gem}/")

      @read[gem] ||= "it reads #{path}"
    end

    def through(gem)
      held = @family.bundle(gem) & (@changed.keys | @read.keys)
      "its bundle has #{held.join(" and ")}" if held.any?
    end
  end
end
