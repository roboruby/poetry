# frozen_string_literal: true

# poetry-core's own code under its loader, and nothing it renders through:
# the first half of `poetry/core`, and all of `poetry/core/standalone`.
# Everything in lib/ that reads and never renders loads from here on
# demand: the registries, the check, the icon sets, the controller
# manifests, the token and design readers.

require "pathname"
require "zeitwerk"

require_relative "version"

module Poetry
  # The framework layer of poetry: the Rails engine, the component DSL, and the
  # shared primitives. Concrete components live in poetry-ui.
  module Core
    class << self
      # Gem root (the directory containing lib/, app/, etc.).
      #
      # @return [Pathname]
      def root
        @root ||= Pathname.new(File.expand_path("../../..", __dir__))
      end

      # The JavaScript tree a family gem serves through Propshaft and the
      # importmap: the minified copy a released gem carries in
      # dist/javascript (built by the release, a source map beside each
      # file), else the source in app/javascript. Both trees hold the same
      # files under the same names, so the pins never change.
      #
      # @param gem_root [Pathname, String] the gem's root directory
      # @return [Pathname]
      def javascript_path(gem_root)
        minified = Pathname.new(gem_root).join("dist/javascript")
        minified.directory? ? minified : Pathname.new(gem_root).join("app/javascript")
      end

      # The dedicated Zeitwerk loader for poetry-core's lib/ tree.
      #
      # @return [Zeitwerk::Loader]
      def loader
        @loader ||= Zeitwerk::Loader.new.tap do |loader|
          loader.tag = "poetry-core"
          loader.inflector.inflect("css" => "CSS", "html" => "HTML")
          loader.push_dir("#{root}/lib")
          loader.ignore("#{root}/lib/poetry-core.rb") # hyphenated auto-require shim
          loader.ignore("#{root}/lib/active_model") # the option types, required by core/framework
          loader.ignore("#{root}/lib/poetry/core/version.rb") # required directly above
          loader.ignore("#{root}/lib/poetry/core/loader.rb")     # this file
          loader.ignore("#{root}/lib/poetry/core/standalone.rb") # an entry file
          loader.ignore("#{root}/lib/poetry/core/framework.rb")  # required by poetry/core
          loader.ignore("#{root}/lib/poetry/core/cli.rb")     # the command line, required by its executable
          loader.ignore("#{root}/lib/poetry/core/engine.rb")  # required by core/framework
          loader.ignore("#{root}/lib/poetry/core/errors.rb")  # required after setup
          loader.setup
        end
      end

      # Whether this process loads poetry-core standing alone: its own code
      # and none of the framework it renders through (see {standalone!}).
      #
      # @return [Boolean]
      def standalone?
        @standalone == true
      end

      # Whether the framework side is loaded: the option types,
      # ViewComponent and the Rails engine (core/framework).
      #
      # @return [Boolean]
      def framework?
        @framework == true
      end

      # Marks the framework side as loaded. Called by core/framework, once.
      #
      # @api private
      # @return [void]
      def framework!
        @framework = true
        @standalone = false
      end

      # Declares that this process reads and never renders, so
      # `require "poetry/core"` (and with it the entry file of every gem of
      # the family) loads poetry-core's own code and stops there: no Rails
      # engine, no ViewComponent, no option types. What `require
      # "poetry/core/standalone"` calls; a command of `bin/poetry` that
      # answers from the committed files is the caller it is for.
      #
      # It has to come before the first `require "poetry/core"`. Where the
      # framework side is loaded already (an app, a test suite) nothing
      # changes: ask {standalone?} for which it is.
      #
      # @return [void]
      # @example
      #   require "poetry/core/standalone"
      #   require "poetry/lucide"
      #   Poetry::Core::Icons.set(:lucide).names.size # => 1890
      def standalone!
        @standalone = true unless framework?
        nil
      end
    end
  end
end

Poetry::Core.loader

require_relative "errors"
