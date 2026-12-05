# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Icon
      class ComponentTest < ViewComponent::TestCase
        def test_renders_the_vendored_path_with_lucide_attributes
          html = render_inline(Component.new(name: :plus)).to_html

          assert_includes html, "<svg"
          assert_includes html, 'viewBox="0 0 24 24"'
          assert_includes html, 'stroke="currentColor"'
          assert_includes html, '<path d="M5 12h14">'
          assert_includes html, 'data-component="icon"'
        end

        def test_standalone_icon_carries_lucide_intrinsic_box
          html = render_inline(Component.new(name: :rocket)).to_html

          # Without width/height a standalone icon fills its container
          # (a rocket once rendered 352px wide); [&_svg]:size-4
          # rules still win inside components.
          assert_includes html, 'width="24"'
          assert_includes html, 'height="24"'
        end

        def test_intrinsic_box_is_overridable
          html = render_inline(Component.new(name: :rocket, width: "48", height: "48")).to_html

          assert_includes html, 'width="48"'
          refute_includes html, 'width="24"'
        end

        def test_decorative_by_default
          html = render_inline(Component.new(name: :trash)).to_html

          assert_includes html, 'aria-hidden="true"'
          assert_includes html, 'focusable="false"'
          refute_includes html, "role="
        end

        def test_labeled_icon_is_standalone_with_an_accessible_name
          html = render_inline(Component.new(name: :trash, label: "Delete")).to_html

          assert_includes html, 'role="img"'
          assert_includes html, 'aria-label="Delete"'
          refute_includes html, "aria-hidden"
        end

        def test_unknown_icon_name_is_invalid
          refute_predicate Component.new(name: :"definitely-not-an-icon"), :valid?
        end

        def test_a_renamed_icon_renders_its_current_name
          assert_equal render_inline(Component.new(name: :trash)).to_html.sub("trash", ""),
                       render_inline(Component.new(name: :"trash-2")).to_html.sub("trash-2", "")
        end

        def test_the_invalid_message_names_the_closest_icon
          component = Component.new(name: :"circle-alrt")

          refute_predicate component, :valid?
          assert_includes component.errors[:name].first, %(did you mean :"circle-alert"?)
        end

        # --- the missing-icon policy ---

        def test_an_unknown_icon_raises_in_local_envs
          # Rails.env "test" is local - dev/test keep the raise, so bad
          # literals die loudly where they're written.
          error = assert_raises(Poetry::Core::IconNotFound) do
            render_inline(Component.new(name: :"definitely-not-an-icon"))
          end

          assert_includes error.message, "unknown icon"
        end

        def test_outside_local_envs_the_fallback_renders_and_the_hook_fires
          config = Poetry::Core::Config.current
          config.raise_on_missing_icon = false
          seen = nil
          config.on_missing_icon = ->(name:, library:, error:) { seen = [name, library, error.class] }

          html = render_inline(Component.new(name: :"definitely-not-an-icon")).to_html

          # The fallback's path data (render_inline normalizes self-closing
          # tags, so compare path geometry, not raw markup).
          assert_includes html, "M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3"
          assert_equal [:"definitely-not-an-icon", :lucide, Poetry::Core::IconNotFound], seen
        ensure
          config.raise_on_missing_icon = nil
          config.on_missing_icon = nil
        end

        def test_a_nil_fallback_reraises_the_original_error
          config = Poetry::Core::Config.current
          config.raise_on_missing_icon = false
          config.icon_fallback = nil

          error = assert_raises(Poetry::Core::IconNotFound) do
            render_inline(Component.new(name: :"definitely-not-an-icon"))
          end

          assert_includes error.message, "definitely-not-an-icon"
        ensure
          config.raise_on_missing_icon = nil
          config.icon_fallback = :"circle-question-mark"
        end

        def test_a_missing_fallback_reraises_the_original_error
          config = Poetry::Core::Config.current
          config.raise_on_missing_icon = false
          config.icon_fallback = :"also-not-an-icon"

          error = assert_raises(Poetry::Core::IconNotFound) do
            render_inline(Component.new(name: :"definitely-not-an-icon"))
          end

          assert_includes error.message, "definitely-not-an-icon"
        ensure
          config.raise_on_missing_icon = nil
          config.icon_fallback = :"circle-question-mark"
        end

        def test_the_full_lucide_set_is_available
          # M5: the real vendored set, not the M3.5 three-icon stub.
          html = render_inline(Component.new(name: :calendar)).to_html

          assert_includes html, "<path"
        end

        # Swap the icon set via config.
        def test_swapping_the_icon_set_via_config
          fake = Class.new do
            def include?(_name) = true
            def fetch(_name) = '<circle cx="12" cy="12" r="10"/>'
            def names = [:dot]
          end.new
          Poetry::Core::Icons.register(:fake_set, fake)
          Poetry::Core::Config.current.icon_library = :fake_set

          html = render_inline(Component.new(name: :anything)).to_html

          assert_includes html, "<circle"
        ensure
          Poetry::Core::Config.current.icon_library = :lucide
        end

        def test_per_render_library_override
          html = render_inline(Component.new(name: :plus, library: :lucide)).to_html

          assert_includes html, 'data-component="icon"'
        end

        def test_a_set_with_an_attribution_carries_it_inside_every_svg
          Dir.mktmpdir("icons") do |dir|
            path = File.join(dir, "credited.tsv")
            File.write(path, Poetry::Core::Icons::Vendor.packed("house" => %(<path d="M1 1"/>)))
            Poetry::Core::Icons.register(:credited_test, Poetry::Core::Icons::PackedSet.new(
                                                           path: path, attribution: "Set by Someone, CC BY 4.0"
                                                         ))

            html = render_inline(Component.new(name: :house, library: :credited_test)).to_html

            assert_includes html, %(<!-- Set by Someone, CC BY 4.0 --><path d="M1 1"></path>)
            refute_includes render_inline(Component.new(name: :plus)).to_html, "<!--"
          ensure
            Poetry::Core::Icons.registry.delete(:credited_test)
          end
        end

        def test_a_set_draws_with_its_own_svg_attributes
          Dir.mktmpdir("icons") do |dir|
            path = File.join(dir, "filled.tsv")
            File.write(path, Poetry::Core::Icons::Vendor.packed("house" => %(<path d="M1 1"/>)))
            Poetry::Core::Icons.register(
              :filled_test, Poetry::Core::Icons::PackedSet.new(path: path, svg_attributes: {
                                                                 "width" => "16", "height" => "16",
                                                                 "viewBox" => "0 0 256 256", "fill" => "currentColor"
                                                               })
            )

            svg = render_inline(Component.new(name: :house, library: :filled_test, class: "size-4")).at_css("svg")

            assert_equal "0 0 256 256", svg["viewBox"]
            assert_equal "currentColor", svg["fill"]
            assert_equal "16", svg["width"]
            assert_nil svg["stroke"]
            assert_equal "icon", svg["data-slot"]
            assert_equal "true", svg["aria-hidden"]
          ensure
            Poetry::Core::Icons.registry.delete(:filled_test)
          end
        end

        # -- the missing-icon policy, at its edges --------------------------------------

        # A set that holds one icon, and refuses a name of nil in a way of its own.
        def strict_set
          Class.new do
            def include?(name) = name.to_s == "dot"
            def names = [:dot]

            def fetch(name)
              raise KeyError, "no name given" if name.nil?
              raise Poetry::Core::IconNotFound.new("unknown icon #{name.inspect}", name: name) unless include?(name)

              '<circle cx="12" cy="12" r="10"/>'
            end
          end.new
        end

        def test_the_hook_is_told_the_set_the_icon_was_asked_from
          config = Poetry::Core::Config.current
          Poetry::Core::Icons.register(:strict, strict_set)
          config.raise_on_missing_icon = false
          config.icon_fallback = :dot
          seen = nil
          config.on_missing_icon = ->(name:, library:, error:) { seen = [name, library, error.class] }
          html = render_inline(Component.new(name: :nowhere, library: :strict)).to_html

          assert_includes html, "<circle"
          assert_equal [:nowhere, :strict, Poetry::Core::IconNotFound], seen
        ensure
          config.raise_on_missing_icon = nil
          config.on_missing_icon = nil
          config.icon_fallback = :"circle-question-mark"
        end

        def test_with_no_fallback_configured_the_set_is_not_asked_for_one
          config = Poetry::Core::Config.current
          Poetry::Core::Icons.register(:strict, strict_set)
          config.raise_on_missing_icon = false
          config.icon_fallback = nil

          assert_raises(Poetry::Core::IconNotFound) { render_inline(Component.new(name: :nowhere, library: :strict)) }
        ensure
          config.raise_on_missing_icon = nil
          config.icon_fallback = :"circle-question-mark"
        end

        def test_an_app_that_asks_for_the_raise_gets_it_whatever_the_environment
          config = Poetry::Core::Config.current
          environment = Rails.env
          config.raise_on_missing_icon = true
          Rails.env = "production"

          assert_raises(Poetry::Core::IconNotFound) { render_inline(Component.new(name: :"definitely-not-an-icon")) }
        ensure
          Rails.env = environment
          config.raise_on_missing_icon = nil
        end

        def test_with_nothing_configured_an_unknown_icon_draws_the_fallback_outside_a_local_environment
          environment = Rails.env
          Rails.env = "production"
          html = render_inline(Component.new(name: :"definitely-not-an-icon")).to_html

          assert_includes html, "M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3"
        ensure
          Rails.env = environment
        end

        # -- the validation, at its edges ----------------------------------------------------

        def test_a_known_icon_is_valid
          assert_empty Component.new(name: :check).tap(&:valid?).errors[:name]
        end

        def test_the_invalid_message_names_the_set_that_was_asked
          Poetry::Core::Icons.register(:strict, strict_set)
          message = lambda do |**given|
            Component.new(name: :"definitely-not-an-icon", **given).tap(&:valid?).errors[:name].first
          end

          assert_includes message.call, "in the lucide set"
          assert_includes message.call(library: :strict), "in the strict set"
        end
      end
    end
  end
end
