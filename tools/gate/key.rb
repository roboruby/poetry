# frozen_string_literal: true

require "digest"
require "json"

module Gate
  # What a pass is remembered for. A unit that passed is not run again
  # while everything its key is made of stands as it was:
  #
  # - the unit: its name, folder, commands and what it is started with;
  # - the Ruby its folder runs, the Node when it starts Node, the browser
  #   when a test of it drives one (versions.rb);
  # - the gems its bundle has locked, when it runs in a bundle: the
  #   folder's Gemfile.lock but for the family's own gems, whose content
  #   is counted below and whose paths differ from checkout to checkout;
  # - the variables that change what a chain runs (ENVIRONMENT);
  # - the content of its gem and of every gem in its bundle, with what
  #   their chains read outside them, and of the files that reach every
  #   unit (content.rb). The root's own chain reads the whole tree, and is
  #   keyed on all of it.
  #
  # FORMAT changes when a key comes to mean something else, which forgets
  # every pass remembered before.
  class Key
    FORMAT = 1
    # The variables a chain reads to decide what it runs.
    ENVIRONMENT = %w[CI COVERAGE POETRY_CHROME POETRY_COMMUNITY_DEMOS POETRY_CONTENT_SECURITY_POLICY POETRY_RAILS
                     POETRY_REACTIONVIEW POETRY_REACTIONVIEW_MODES POETRY_THEME].freeze
    # A gem of the family, as a lock lists it.
    OWN = /\A\s+poetry(-[\w-]+)? \(/

    # @param family [Family]
    # @param versions [Versions]
    def initialize(family, versions)
      @family = family
      @versions = versions
    end

    # @param unit [Unit]
    # @param digests [Content::Digests]
    # @return [String] the unit's key on that content
    def of(unit, digests)
      Digest::SHA256.hexdigest(JSON.generate(parts(unit).merge("content" => content(unit, digests))))
    end

    # @param unit [Unit]
    # @param digests [Content::Digests]
    # @return [Object] the digests of what the unit reads of the tree
    def content(unit, digests)
      return digests.whole unless unit.gem

      read = [unit.gem, *@family.bundle(unit.gem)].sort.to_h { |gem| [gem, digests.gems[gem]] }
      read.merge("shared" => digests.shared)
    end

    # @param lock [String] a Gemfile.lock's text
    # @return [String] a digest of the gems it locks from outside the family
    def self.locked(lock)
      sections = lock.split(/\n{2,}/).reject { |section| section.start_with?("PATH") }
      Digest::SHA256.hexdigest(sections.flat_map(&:lines).grep_v(OWN).join)
    end

    private

    # @return [Hash] everything but the content
    def parts(unit)
      { "format" => FORMAT, "unit" => unit.to_h.slice(:name, :dir, :steps, :env),
        "ruby" => @versions.ruby(unit.dir), "node" => (@versions.node(unit.dir) if unit.node),
        "browser" => (@versions.browser if unit.browser), "lock" => (lock(unit) if unit.bundle),
        "environment" => ENV.slice(*ENVIRONMENT) }
    end

    def lock(unit)
      path = File.join(@family.root, unit.dir, "Gemfile.lock")
      self.class.locked(File.read(path)) if File.exist?(path)
    end
  end
end
