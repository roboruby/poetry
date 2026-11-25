# frozen_string_literal: true

require "test_helper"
require "open3"
require "json"
require "tmpdir"

module Poetry
  module Core
    # poetry-core standing alone: its own code under its loader, none of the
    # framework it renders through. Each case is a process of its own, since
    # this one loaded the framework to run the suite.
    class StandaloneTest < Minitest::Test
      HEAVY = %r{/(view_component|railties|actionpack|actionview|activemodel|tailwind_merge)-}

      def ruby(script)
        out, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => Poetry::Core.root.join("Gemfile").to_s },
                                          "ruby", "-e", "require 'bundler/setup'\nrequire 'json'\n#{script}",
                                          chdir: Poetry::Core.root.to_s)

        assert_predicate status, :success?, err
        JSON.parse(out)
      end

      def test_required_first_it_keeps_the_framework_out_of_every_later_require
        answer = ruby(<<~RUBY)
          require "poetry/core/standalone"
          require "poetry/core"
          require "poetry-core"
          roots = Poetry::Core::Registry.gem_roots(registry: false)
          internals = Poetry::Core::Registry.committed(Poetry::Core.root).internals
          library = Poetry::Core::Config::DEFAULT_ICON_LIBRARY
          finding = Poetry::Core::Check::Finding.new(rule: "probe", severity: :warning, message: "m")
          puts JSON.generate(
            "standalone" => Poetry::Core.standalone?, "framework" => Poetry::Core.framework?,
            "engine" => defined?(Poetry::Core::Engine) ? true : false, "rails" => defined?(Rails) ? true : false,
            "heavy" => $LOADED_FEATURES.grep(#{HEAVY.inspect}).size, "roots" => roots.size.positive?,
            "internals" => internals.size.positive?, "library" => library, "finding" => finding.to_h.size,
            "version" => Poetry::Core::VERSION
          )
        RUBY

        assert_equal [true, false, false, false, 0],
                     answer.values_at("standalone", "framework", "engine", "rails", "heavy")
        assert_equal [true, true, "lucide", 3, Poetry::Core::VERSION],
                     answer.values_at("roots", "internals", "library", "finding", "version")
      end

      def test_the_whole_gem_is_what_poetry_core_loads_and_asking_after_changes_nothing
        answer = ruby(<<~RUBY)
          require "poetry/core"
          Poetry::Core.standalone!
          asked = Poetry::Core.standalone?
          require "poetry/core/standalone"
          puts JSON.generate(
            "asked" => asked, "standalone" => Poetry::Core.standalone?, "framework" => Poetry::Core.framework?,
            "engine" => Poetry::Core::Engine.name, "component" => defined?(ViewComponent::Base) ? "ViewComponent::Base" : nil,
            "types" => ActiveModel::Type.lookup(:list).class.name
          )
        RUBY

        assert_equal [false, false, true], answer.values_at("asked", "standalone", "framework")
        assert_equal ["Poetry::Core::Engine", "ViewComponent::Base", "ActiveModel::Type::List"],
                     answer.values_at("engine", "component", "types")
      end

      # The one tier of the check that needs a piece of the framework loads
      # that piece itself: a template whose Ruby cannot run inside a
      # template's method is refused standing alone as it is in an app.
      def test_the_check_refuses_ruby_that_cannot_compile_in_a_template_standing_alone
        Dir.mktmpdir do |dir|
          template = File.join(dir, "page.html.erb")
          File.write(template, "<% LIMIT = 3 %>\n<p>x</p>\n")
          answer = ruby(<<~RUBY)
            require "poetry/core/standalone"
            catalog = Poetry::Core::Check::Catalog.new({})
            before = defined?(ActionView) ? true : false
            found = Poetry::Core::Check::Runner.new(catalog).run([#{template.inspect}])
            puts JSON.generate("before" => before, "rules" => found.map(&:rule), "messages" => found.map(&:message),
                               "view_component" => $LOADED_FEATURES.grep(%r{/view_component-}).size)
          RUBY

          assert_equal [false, ["parse-error"], 0], answer.values_at("before", "rules", "view_component")
          assert_includes answer.fetch("messages").first, "dynamic constant assignment"
        end
      end
    end
  end
end
