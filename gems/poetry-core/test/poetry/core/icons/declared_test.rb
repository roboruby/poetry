# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Poetry
  module Core
    module Icons
      # An app's icon sets as its files declare them: the active set read
      # from the configuration source, the sets the app registers itself,
      # and the icon gems of the bundle required so each registers its own.
      class DeclaredTest < Minitest::Test
        def setup
          @root = Pathname(Dir.mktmpdir("declared")).realpath
          @registered = Icons.registry.dup
        end

        def teardown
          Icons.registry.replace(@registered)
          FileUtils.remove_entry(@root)
        end

        def write(name, text)
          path = @root.join(name)
          path.dirname.mkpath
          path.write(text)
        end

        # --- the active set ---

        def test_an_app_that_names_no_library_is_on_the_default
          write("config/initializers/poetry.rb", "# Poetry::Core::Config.current.icon_library = :tabler\n")

          assert_equal Config::DEFAULT_ICON_LIBRARY, Declared.library(root: @root)
          assert_equal :lucide, Config.defaults.icon_library
        end

        def test_the_library_is_the_literal_the_configuration_writes
          write("config/initializers/poetry.rb", "Poetry::Core::Config.current.icon_library = :tabler\n")

          assert_equal :tabler, Declared.library(root: @root)
          write("config/initializers/poetry.rb", <<~RUBY)
            Rails.application.config.to_prepare do
              Poetry::Core::Config.current.icon_library = "phosphor"
            end
          RUBY

          assert_equal :phosphor, Declared.library(root: @root)
        end

        def test_a_library_that_is_computed_or_written_two_ways_is_unknown
          write("config/initializers/poetry.rb", %(Poetry::Core::Config.current.icon_library = ENV.fetch("ICONS")\n))

          assert_nil Declared.library(root: @root)
          write("config/initializers/poetry.rb", "Poetry::Core::Config.current.icon_library = :tabler\n")
          write("config/environments/test.rb", "Poetry::Core::Config.current.icon_library = :lucide\n")

          assert_nil Declared.library(root: @root)
        end

        def test_a_file_that_does_not_parse_is_read_past
          write("config/initializers/broken.rb", "def (\n")
          write("config/initializers/poetry.rb", "Poetry::Core::Config.current.icon_library = :tabler\n")

          assert_equal :tabler, Declared.library(root: @root)
        end

        # --- the sets the app registers ---

        def test_the_keys_an_app_registers_its_own_sets_under_are_read
          write("config/initializers/icons.rb", <<~RUBY)
            Poetry::Core::Icons.register(:brand, Poetry::Core::Icons::FileSet.new(dir: Rails.root.join("app/icons")))
            Icons.register("flags", flags)
            Registry.register(:not_icons, thing)
            Poetry::Core::Icons.register(computed_key, thing)
          RUBY

          assert_equal %i[brand flags], Declared.registered(root: @root)
        end

        # --- the bundle's icon gems ---

        def icon_gem(name, entry)
          root = Pathname(Dir.mktmpdir(name)).realpath
          root.join("icons").mkpath
          root.join("icons/star.svg").write("<path/>")
          root.join("lib/poetry").mkpath
          root.join("lib/poetry/#{name}.rb").write(entry)
          root
        end

        def test_an_icon_gem_is_required_so_its_set_is_registered
          entry = <<~RUBY
            Poetry::Core::Icons.register(:declared_probe,
                                         Poetry::Core::Icons::FileSet.new(dir: File.expand_path("../../icons", __dir__)))
          RUBY
          gem_root = icon_gem("declared_probe", entry)
          plain = Pathname(Dir.mktmpdir("no-icons")).realpath
          plain.join("lib/poetry").mkpath
          plain.join("lib/poetry/never.rb").write("raise 'a gem without icons was required'\n")
          broken = icon_gem("declared_broken", "raise LoadError, 'cannot load'\n")
          sets = Declared.load_bundled([gem_root, plain, broken])

          assert_equal ["star"], sets.fetch(:declared_probe).names.map(&:to_s)
        ensure
          [gem_root, plain, broken].compact.each { |dir| FileUtils.remove_entry(dir) }
        end

        # --- what a catalog is told ---

        def probe_set(names)
          Struct.new(:names, :aliases).new(names, { "old-star" => "star" })
        end

        def test_a_catalog_is_told_the_active_set_and_every_set_by_key
          Icons.registry.replace(lucide: probe_set(%w[star trash]), tabler: probe_set(%w[brand-github]))
          write("config/initializers/poetry.rb", "Poetry::Core::Config.current.icon_library = :tabler\n")
          told = Declared.catalog(root: @root, sets: Icons.registry)

          assert_equal %w[brand-github], told[:icon_names]
          assert_equal({ lucide: %w[star trash], tabler: %w[brand-github] }, told[:icon_libraries])
          assert_equal({ "old-star" => "star" }, told[:icon_aliases])
          assert_equal %i[lucide tabler], told[:icon_library_aliases].keys
        end

        def test_a_set_the_app_registers_or_selects_is_known_by_key_and_not_by_name
          Icons.registry.replace(lucide: probe_set(%w[star]))
          write("config/initializers/poetry.rb", <<~RUBY)
            Poetry::Core::Icons.register(:brand, set)
            Poetry::Core::Config.current.icon_library = :house
          RUBY
          told = Declared.catalog(root: @root, sets: Icons.registry)

          assert_nil told[:icon_names], "the active set is the app's own: its names are in the app's code"
          assert_nil told[:icon_finder]
          assert_equal({ lucide: %w[star], house: nil, brand: nil }, told[:icon_libraries])
          assert_empty told[:icon_aliases]
        end

        def test_with_no_app_the_default_set_answers
          Icons.registry.replace(lucide: probe_set(%w[star]))
          told = Declared.catalog(root: nil, sets: Icons.registry)

          assert_equal %w[star], told[:icon_names]
        end

        def test_the_advice_of_a_set_is_built_when_it_is_first_asked
          set = Struct.new(:names, :asked) do
            def tags
              self.asked += 1
              { "trash" => ["delete"] }
            end
          end.new(%w[trash], 0)
          advice = Declared::Advice.new(set)

          assert_equal 0, set.asked
          assert_includes advice.advice("delete"), "trash"
          advice.advice("remove")

          assert_equal 1, set.asked
        end

        # --- the check, told of them ---

        def test_a_call_naming_a_library_is_checked_against_that_set_and_an_unknown_one_for_shape_alone
          entry = { "options" => [{ "name" => "name", "type" => "symbol", "format" => "icon-name" },
                                  { "name" => "library", "type" => "symbol" }] }
          libraries = { lucide: %w[star], tabler: %w[brand-github], brand: nil }
          catalog = Check::Catalog.new({ "poetry/ui/icon" => entry }, icon_names: %w[star], icon_libraries: libraries)
          lint = ->(call) { Check.lint("<%= #{call} %>", catalog: catalog).map(&:message) }

          assert_empty lint.call("poetry_icon(name: :\"brand-github\", library: :tabler)")
          assert_includes lint.call("poetry_icon(name: :star, library: :tabler)").first, "is not in the tabler icon set"
          assert_empty lint.call("poetry_icon(name: :anything, library: :brand)")
          assert_includes lint.call("poetry_icon(name: :bad_shape, library: :brand)").first, "is not an icon name"
          assert_includes lint.call("poetry_icon(name: :star, library: :nowhere)").first, "is not a registered icon set"
        end
      end
    end
  end
end
