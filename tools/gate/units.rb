# frozen_string_literal: true

require "yaml"
require_relative "git"

module Gate
  # One thing the gate runs: a command, or a few in turn, in one folder.
  #
  # - name: what it is called in the plan, in the store and as its log;
  # - dir: its folder, from the repository's root;
  # - gem: the gem it belongs to, nil for the root's own chain;
  # - steps: its commands, run in turn while each succeeds;
  # - slots: the slots of the machine's pool it asks for (slots.rb);
  # - env: what it is started with, `{slots}` standing for the count granted;
  # - bundle, node, browser: whether it runs in the folder's bundle, starts
  #   Node, drives a browser when one is installed. A pass is remembered
  #   for the bundle's lock and for those versions (key.rb);
  # - outside: a variable that names a folder outside the tree which the
  #   unit reads when it is set. No pass is remembered then;
  # - from: the file that lists the unit, when one does. A change to it
  #   reaches the unit, which may be new there.
  Unit = Struct.new(:name, :dir, :gem, :steps, :slots, :env, :bundle, :node, :browser, :outside, :from,
                    keyword_init: true)

  # The units of the tree: `bundle exec rake` in every gem that has a
  # Rakefile and at the root, and `npm test` in each folder the CI
  # workflow's javascript job lists. Another kind of unit is another
  # constant here and another list in `all`.
  module Units
    # The root's own chain, by name.
    ROOT = "root"
    # The workflow whose javascript job names the folders with a package.
    CI = ".github/workflows/ci.yml"
    # A gem's default chain: one process, in the gem's bundle.
    RAKE = { steps: [%w[bundle exec rake]], slots: 1, env: {}, bundle: true, node: false, browser: false }.freeze
    # A package's tests. vitest starts a worker for nearly every processor
    # unless told a count, and reads one from VITEST_MAX_WORKERS (5.1.2,
    # the release every package here locks).
    NPM = { steps: [%w[npm test]], slots: 4, env: { "VITEST_MAX_WORKERS" => "{slots}" }, bundle: false, node: true,
            browser: false, from: CI }.freeze
    # What CI runs before the tests of a package it marks `typecheck`.
    TYPECHECK = %w[npm run typecheck].freeze
    # What a gem's chain takes beyond one processor and Ruby
    # (test/gate_units_test.rb holds the first three kinds to the tree):
    #
    # - poetry-core has a test that takes a picture in a browser when the
    #   machine has one;
    # - poetry-docs' tests fork a worker for every processor unless
    #   PARALLEL_WORKERS names a count, and its test host shows the
    #   community registry POETRY_COMMUNITY_REGISTRY names;
    # - poetry-island's and poetry-motion's chains end with `npm test`;
    # - poetry-jumpstart_pro's guards read a Jumpstart Pro checkout when
    #   JUMPSTART_PRO_PATH names one.
    CHAINS = {
      "poetry-core" => { browser: true },
      "poetry-docs" => { slots: 4, env: { "PARALLEL_WORKERS" => "{slots}" }, outside: "POETRY_COMMUNITY_REGISTRY" },
      "poetry-island" => { slots: 2, node: true, env: { "VITEST_MAX_WORKERS" => "{slots}" } },
      "poetry-jumpstart_pro" => { outside: "JUMPSTART_PRO_PATH" },
      "poetry-motion" => { slots: 2, node: true, env: { "VITEST_MAX_WORKERS" => "{slots}" } }
    }.freeze

    module_function

    # @param family [Family]
    # @return [Array<Unit>] every unit of the tree: the gems' chains, the root's, the packages' tests
    def all(family)
      chains(family) + [Unit.new(**RAKE, name: ROOT, dir: ".")] + packages(family.root)
    end

    # @param family [Family]
    # @return [Array<Unit>] the default chain of each gem that has a Rakefile
    def chains(family)
      with_tasks = family.gems.select { |gem| File.exist?(File.join(family.root, "gems", gem, "Rakefile")) }
      with_tasks.map { |gem| Unit.new(**RAKE, **CHAINS.fetch(gem, {}), name: gem, dir: "gems/#{gem}", gem: gem) }
    end

    # @param root [String]
    # @return [Array<Unit>] the tests of each package CI's javascript job lists
    def packages(root)
      javascript(root).map do |entry|
        name, dir = entry.values_at("name", "dir")
        steps = entry["typecheck"] ? [TYPECHECK, *NPM[:steps]] : NPM[:steps]
        Unit.new(**NPM, steps: steps, name: "npm-#{name}", dir: dir, gem: "#{dir}/"[Family::INSIDE, 1])
      end
    end

    # @param root [String]
    # @return [Array<Hash>] the javascript job's matrix: a name and a folder each
    # @raise [Failure] when the workflow has no such job
    def javascript(root)
      listed = YAML.safe_load_file(File.join(root, CI)).dig("jobs", "javascript", "strategy", "matrix", "gem")
      listed.is_a?(Array) ? listed : raise(Failure, "#{CI} lists no folder under jobs.javascript.strategy.matrix.gem")
    rescue Errno::ENOENT, Psych::SyntaxError => e
      raise Failure, "#{CI}: #{e.message}"
    end
  end
end
