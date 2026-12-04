# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Slider
      class ComponentTest < ViewComponent::TestCase
        def doc(html)
          Nokogiri::HTML5.fragment(html)
        end

        def render_slider(**)
          doc(render_inline(Component.new(name: "volume", label: "Volume", **)).to_html)
        end

        def test_the_slider_anatomy_renders_with_the_machine_on_the_root
          fragment = render_slider(value: 25)
          root = fragment.css('[data-slot="slider"]').first

          assert_equal "slider", root["data-component"]
          assert_equal "poetry--core--slider", root["data-controller"]
          assert_equal "pointerdown->poetry--core--slider#pointerdown", root["data-action"]
          assert_equal "horizontal", root["data-orientation"]
          %w[0 100 1].zip(%w[min max step]).each do |expected, key|
            assert_equal expected, root["data-poetry--core--slider-#{key}-value"]
          end
          assert_equal "[25]", root["data-poetry--core--slider-value-value"]
          assert_predicate fragment.css('[data-slot="slider-track"]'), :any?
          assert_predicate fragment.css('[data-slot="slider-range"]'), :any?
          assert_equal(%w[track range], %w[track range].map do |name|
            fragment.css(%([data-poetry--core--slider-target="#{name}"])).first["data-slot"].split("-").last
          end)
        end

        def test_a_single_thumb_carries_the_apg_surface_and_one_hidden_input
          fragment = render_slider(value: 25)
          thumbs = fragment.css('[data-slot="slider-thumb"]')

          assert_equal 1, thumbs.size
          thumb = thumbs.first

          assert_equal "slider", thumb["role"]
          assert_equal "0", thumb["tabindex"]
          assert_equal "0", thumb["aria-valuemin"]
          assert_equal "100", thumb["aria-valuemax"]
          assert_equal "25", thumb["aria-valuenow"]
          assert_equal "horizontal", thumb["aria-orientation"]
          assert_equal "Volume", thumb["aria-label"]
          assert_equal "keydown->poetry--core--slider#keydown", thumb["data-action"]
          inputs = fragment.css("input")

          assert_equal 1, inputs.size
          assert_equal "hidden", inputs.first["type"]
          assert_equal "volume", inputs.first["name"], "single mode: bare name"
          assert_equal "25", inputs.first["value"]
        end

        def test_the_server_renders_the_geometry_vars
          root = render_slider(value: 25).css('[data-slot="slider"]').first

          assert_includes root["style"], "--slider-start: 0%"
          assert_includes root["style"], "--slider-end: 25%"
        end

        def test_range_mode_renders_two_thumbs_with_array_params_and_neighbor_clamped_bounds
          fragment = render_slider(values: [200, 800], min: 0, max: 1000, step: 10,
                                   min_steps_between_thumbs: 5,
                                   label: ["Minimum price", "Maximum price"])
          thumbs = fragment.css('[data-slot="slider-thumb"]')

          assert_equal 2, thumbs.size
          assert_equal(%w[0 0], thumbs.map { |thumb| thumb["tabindex"] }, "each thumb is a Tab stop (no roving)")
          assert_equal(["Minimum price", "Maximum price"], thumbs.map { |thumb| thumb["aria-label"] })
          # APG multithumb: DYNAMIC neighbor-clamped bounds (gap = 5 steps
          # x 10 = 50).
          low, high = thumbs

          assert_equal %w[0 750], [low["aria-valuemin"], low["aria-valuemax"]]
          assert_equal %w[250 1000], [high["aria-valuemin"], high["aria-valuemax"]]
          # name[] per input - Rails array params: ["200", "800"].
          inputs = fragment.css("input")

          assert_equal(%w[volume[] volume[]], inputs.map { |input| input["name"] })
          assert_equal(%w[200 800], inputs.map { |input| input["value"] })
          # Geometry spans the two values.
          style = fragment.css('[data-slot="slider"]').first["style"]

          assert_includes style, "--slider-start: 20%"
          assert_includes style, "--slider-end: 80%"
        end

        def test_value_text_renders_aria_valuetext
          thumb = render_slider(value: 40, value_text: ->(value) { "$#{value}" })
                  .css('[data-slot="slider-thumb"]').first

          assert_equal "$40", thumb["aria-valuetext"]
        end

        def test_vertical_orientation_lands_on_every_part
          fragment = render_slider(value: 10, orientation: :vertical)

          %w[slider slider-track slider-range slider-thumb].each do |slot|
            assert_equal "vertical", fragment.css(%([data-slot="#{slot}"])).first["data-orientation"]
          end
          assert_equal "vertical", fragment.css('[data-slot="slider-thumb"]').first["aria-orientation"]
          assert_equal "vertical",
                       fragment.css('[data-slot="slider"]').first["data-poetry--core--slider-orientation-value"]
        end

        def test_disabled_drops_thumbs_from_the_tab_order_but_the_inputs_still_submit
          fragment = render_slider(value: 30, disabled: true)

          assert fragment.css('[data-slot="slider"]').first.key?("data-disabled")
          thumb = fragment.css('[data-slot="slider-thumb"]').first

          assert_equal "-1", thumb["tabindex"]
          assert thumb.key?("data-disabled")
          input = fragment.css("input").first

          refute input.key?("disabled"), "the server value still submits (the control is inert, the datum is not)"
          assert_equal "30", input["value"]
        end

        def test_the_argument_error_contract
          assert_raises(ArgumentError) { Component.new(name: "v", label: "V", value: 1, values: [1, 2]) }
          assert_raises(ArgumentError) { render_inline(Component.new(name: "v", label: %w[A B], values: [1, 2, 3])) }
          assert_raises(ArgumentError) { render_inline(Component.new(name: "v", label: %w[A B], values: [80, 20])) }
          assert_raises(ArgumentError) { render_inline(Component.new(name: "v", label: "V", value: 200)) }
          assert_raises(ArgumentError) { render_inline(Component.new(name: "v", label: "V", value: 5, step: 0)) }
          assert_raises(ArgumentError) { render_inline(Component.new(name: "v", label: "V", value: 5, min: 9, max: 1)) }
          assert_raises(ArgumentError) { render_inline(Component.new(name: "v", label: "V", value: "abc")) }
        end

        def test_missing_thumb_names_raise
          error = assert_raises(ArgumentError) { render_inline(Component.new(name: "v", value: 5)) }

          assert_includes error.message, "accessible name"
          assert_raises(ArgumentError) { render_inline(Component.new(name: "v", label: "One", values: [1, 2])) }
        end

        def test_labelled_by_satisfies_the_single_thumb_name
          thumb = render_slider(value: 5, label: nil, labelled_by: "volume-label")
                  .css('[data-slot="slider-thumb"]').first

          assert_equal "volume-label", thumb["aria-labelledby"]
        end

        def test_no_value_defaults_to_one_thumb_at_min
          fragment = render_slider(min: 10)
          thumb = fragment.css('[data-slot="slider-thumb"]').first

          assert_equal 1, fragment.css('[data-slot="slider-thumb"]').size,
                       "poetry diverges from shadcn's [min, max] two-thumb fallback (documented)"
          assert_equal "10", thumb["aria-valuenow"]
        end

        def test_decimal_values_render_without_float_noise
          fragment = render_slider(value: 0.5, min: 0, max: 1, step: 0.1)
          thumb = fragment.css('[data-slot="slider-thumb"]').first

          assert_equal "0.5", thumb["aria-valuenow"]
          assert_equal "0.1", fragment.css('[data-slot="slider"]').first["data-poetry--core--slider-step-value"]
          assert_equal "50%", fragment.css('[data-slot="slider"]').first["style"][/--slider-end: ([\d.]+%)/, 1]
        end

        def test_source_exact_classes_land_on_root_track_range_and_thumb
          fragment = render_slider(value: 25)

          %w[cn-slider relative flex w-full touch-none select-none
             data-[disabled]:opacity-50].each do |token|
            assert_includes fragment.css('[data-slot="slider"]').first["class"], token
          end
          %w[cn-slider-track grow overflow-hidden].each do |token|
            assert_includes fragment.css('[data-slot="slider-track"]').first["class"], token
          end
          assert_includes fragment.css('[data-slot="slider-range"]').first["class"], "cn-slider-range"
          thumb_class = fragment.css('[data-slot="slider-thumb"]').first["class"]

          # The RECORDED focus-ring exception (the source ring-4 swell, not
          # the suite 3px ring) rides .cn-slider-thumb in the theme.
          %w[cn-slider-thumb block shrink-0].each do |token|
            assert_includes thumb_class, token
          end
        end

        def test_described_by_lands_on_each_thumb
          thumbs = render_slider(values: [1, 2], label: %w[Low High], described_by: "hours-hint")
                   .css('[data-slot="slider-thumb"]')

          assert_equal(%w[hours-hint hours-hint], thumbs.map { |thumb| thumb["aria-describedby"] })
        end

        # -- what a slider is given -------------------------------------------------------

        def test_one_thumb_or_many_is_asked_for_one_way_at_a_time
          error = assert_raises(ArgumentError) { Component.new(name: "v", label: "V", value: 1, values: [1, 2]) }

          assert_equal "value: is the single-thumb API and values: the range API - pass one", error.message
          assert_equal 1, render_slider(value: 5).css('[data-slot="slider-thumb"]').size
        end

        def test_values_given_as_text_are_read_as_numbers
          thumbs = render_slider(values: %w[20 80.5], label: %w[Low High]).css('[data-slot="slider-thumb"]')

          assert_equal(%w[20 80.5], thumbs.map { |thumb| thumb["aria-valuenow"] })
        end

        def test_the_bounds_and_the_values_are_checked_by_name
          refusals = {
            { max: 0 } => "Slider max: must be greater than min:",
            { values: [5], label: %w[Low] } => "Slider values: takes two or more thumbs",
            { values: [80, 20], label: %w[Low High] } => "Slider values: must be sorted ascending",
            { values: [10, 50, 30], label: %w[A B C] } => "Slider values: must be sorted ascending",
            { values: [-5, 50], label: %w[Low High] } => "Slider value(s) [-5.0, 50.0] outside 0..100",
            { min: 10, max: 20, value: 25 } => "Slider value(s) [25.0] outside 10..20"
          }

          refusals.each do |given, message|
            error = assert_raises(ArgumentError, given.inspect) { Component.new(name: "v", label: "V", **given) }

            assert_equal message, error.message
          end
          assert_equal 2, render_slider(values: [20, 20], label: %w[Low High]).css('[data-slot="slider-thumb"]').size
        end

        def test_every_thumb_needs_a_name_that_is_not_blank
          one = "Slider requires an accessible name - label: (aria-label) or labelled_by: (aria-labelledby)"
          many = "a multi-thumb Slider requires one distinct name per thumb - label: ['Minimum price', 'Maximum price']"
          refusals = { { label: " " } => one, { label: [" ", "B"] } => one,
                       { values: [1, 2], label: ["Low", " "] } => many, { values: [1, 2], label: %w[Low] } => many }

          refusals.each do |given, message|
            error = assert_raises(ArgumentError, given.inspect) { Component.new(name: "v", **given) }

            assert_equal message, error.message
          end
        end

        # -- what a thumb says ---------------------------------------------------------------

        def test_a_thumb_between_two_others_may_move_no_nearer_to_them_than_the_gap
          thumbs = render_slider(values: [10, 50, 90], label: %w[A B C], step: 5, min_steps_between_thumbs: 2)
                   .css('[data-slot="slider-thumb"]')

          assert_equal([%w[0 40], %w[20 80], %w[60 100]],
                       thumbs.map { |thumb| thumb.to_h.values_at("aria-valuemin", "aria-valuemax") })
          assert_equal(%w[0 1 2], thumbs.map { |thumb| thumb["id"][/thumb-(\d)\z/, 1] })
        end

        def test_the_value_is_put_in_words_by_a_callable_or_by_a_translation_and_not_at_all_without_one
          I18n.backend.store_translations(:en, units: { percent: "%<value>s percent" })
          of_a_hundred = ->(value) { "#{value} of 100" }
          texts = [{ value_text: of_a_hundred }, { value_text: "units.percent" }, {}, { value_text: " " }]
          said = texts.map do |given|
            render_slider(value: 30, **given).css('[data-slot="slider-thumb"]').first["aria-valuetext"]
          end

          assert_equal ["30 of 100", "30 percent", nil, nil], said
          assert_equal(["20 of 100", "80 of 100"],
                       render_slider(values: [20, 80], label: %w[Low High], value_text: ->(value) { "#{value} of 100" })
                         .css('[data-slot="slider-thumb"]').map { |thumb| thumb["aria-valuetext"] })
        ensure
          I18n.reload!
        end

        def test_a_thumb_and_the_root_say_only_what_they_were_given
          plain = doc(render_inline(Component.new(name: "v", id: "vol", label: " ", labelled_by: "v-label",
                                                  described_by: " ")).to_html)
          thumb = plain.css('[data-slot="slider-thumb"]').first
          optional = %w[aria-valuetext aria-label aria-describedby data-disabled]

          assert_equal ["v-label", []], [thumb["aria-labelledby"], optional.select { |name| thumb.key?(name) }]
          assert_equal %w[vol vol-thumb-0], [plain.css('[data-slot="slider"]').first["id"], thumb["id"]]
          refute plain.css('[data-slot="slider"]').first.key?("data-disabled")
          refute render_slider(labelled_by: " ").css('[data-slot="slider-thumb"]').first.key?("aria-labelledby")
        end

        # -- where the thumbs sit ---------------------------------------------------------------

        def test_the_track_is_filled_from_its_start_or_between_the_outer_thumbs_whatever_the_bounds
          styles = [{ value: 75, min: 50, max: 150 }, { values: [60, 110, 140], label: %w[A B C], min: 50, max: 150 }]
                   .map { |given| render_slider(**given).css('[data-slot="slider"]').first["style"] }

          assert_equal ["--slider-start: 0%; --slider-end: 25%;", "--slider-start: 10%; --slider-end: 90%;"], styles
        end

        def test_each_thumb_is_anchored_by_where_it_stands_among_the_others
          kinds = %i[anchor_start anchor_mid anchor_end]
          anchors = lambda do |**given|
            render_slider(**given).css('[data-slot="slider-anchor"]').map do |anchor|
              [kinds.find { |name| (Style.css(name).split - anchor["class"].split).empty? }, anchor["style"]]
            end
          end

          assert_equal [[:anchor_end, nil]], anchors.call(value: 30)
          assert_equal [[:anchor_start, nil], [:anchor_end, nil]], anchors.call(values: [20, 80], label: %w[A B])
          assert_equal [[:anchor_start, nil], [:anchor_mid, "--slider-mid: 50%;"], [:anchor_end, nil]],
                       anchors.call(values: [20, 50, 80], label: %w[A B C])
        end

        def test_one_thumb_posts_under_the_name_and_many_post_a_list
          names = [{ value: 5 }, { values: [1, 2], label: %w[A B] }].map do |given|
            render_slider(**given).css('input[type="hidden"]').map { |input| input["name"] }
          end

          assert_equal [%w[volume], %w[volume[] volume[]]], names
        end
      end
    end
  end
end
