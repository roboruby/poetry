# frozen_string_literal: true

require "pathname"
require "zeitwerk"
require "active_support/concern"
require "active_model/type/symbol"
require "active_model/type/list"
require "active_model/type/html_safe_string"

ActiveModel::Type.register(:symbol, ActiveModel::Type::Symbol)
ActiveModel::Type.register(:list, ActiveModel::Type::List)

require "view_component"
require "tailwind_merge"

require_relative "core/version"

module Poetry
  # The framework layer of poetry: the Rails engine, the component DSL, and the
  # shared primitives. Concrete components live in poetry-ui.
  module Core
    class << self
      # Gem root (the directory containing lib/, app/, etc.).
      #
      # @return [Pathname]
      def root
        @root ||= Pathname.new(File.expand_path("../..", __dir__))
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
          loader.ignore("#{root}/lib/active_model") # the option types, required directly above
          loader.ignore("#{root}/lib/poetry/core/version.rb") # required directly above
          loader.ignore("#{root}/lib/poetry/core/cli.rb")     # the command line, required by its executable
          loader.ignore("#{root}/lib/poetry/core/engine.rb")  # required after setup
          loader.ignore("#{root}/lib/poetry/core/errors.rb")  # required after setup
          loader.setup
        end
      end
    end
  end
end

Poetry::Core.loader

require_relative "core/errors"
require_relative "core/engine"
