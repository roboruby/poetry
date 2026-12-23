# frozen_string_literal: true

require "test_helper"

module Poetry
  module Motion
    # The rank-six canvas effects render their canvas on the server and
    # wire their controllers.
    class CanvasEffectsTest < ViewComponent::TestCase
      def test_particles_put_an_aria_hidden_canvas_behind_the_content
        render_inline(Particles::Component.new(count: 40, link: 80)) { "<h2>Hi</h2>".html_safe }
        root = page.find("[data-slot=particles]")

        assert_equal "80", root["data-poetry--motion--particles-link-value"]
        canvas = page.find("canvas[data-slot=particles-canvas]", visible: :all)

        assert_equal "true", canvas["aria-hidden"]
        assert_equal "canvas", canvas["data-poetry--motion--particles-target"]
        assert_raises(ArgumentError) { render_inline(Particles::Component.new(count: 0)) }
      end

      def test_confetti_wraps_its_control_with_a_viewport_canvas
        render_inline(Confetti::Component.new(count: 200)) { "<button>Ship</button>".html_safe }
        root = page.find("[data-slot=confetti]")

        assert_equal "click", root["data-poetry--motion--confetti-trigger-value"]
        assert_selector "[data-slot=confetti] > button", text: "Ship"
        canvas = page.find("canvas[data-slot=confetti-canvas]", visible: :all)

        assert_includes canvas[:class], "pointer-events-none"
        assert_raises(ArgumentError) { render_inline(Confetti::Component.new(trigger: :hover)) { "x" } }
      end

      def test_globe_carries_its_markers_and_a_label
        render_inline(Globe::Component.new(markers: [[37.77, -122.42]], label: "Offices"))
        root = page.find("[data-slot=globe]")

        assert_equal "[[37.77,-122.42]]", root["data-poetry--motion--globe-markers-value"]
        canvas = page.find("canvas[data-slot=globe-canvas]", visible: :all)

        assert_equal %w[img Offices], [canvas[:role], canvas["aria-label"]]
        assert_raises(ArgumentError) { render_inline(Globe::Component.new(markers: [[1]])) }
      end

      def test_confetti_says_nothing_about_the_pieces_unless_told
        render_inline(Confetti::Component.new) { "x" }
        root = page.find("[data-slot=confetti]")

        %w[colors shapes origin z-index].each do |name|
          assert_nil root["data-poetry--motion--confetti-#{name}-value"], name
        end
      end

      def test_confetti_takes_its_pieces_and_where_they_start
        render_preview(:pieces, from: Confetti::Preview)
        root = page.find("[data-slot=confetti]")

        assert_equal "Ship it", root.find("button").text
        assert_equal %w[#f97316 #facc15 #fde68a], JSON.parse(root["data-poetry--motion--confetti-colors-value"])
        assert_equal %w[star circle], JSON.parse(root["data-poetry--motion--confetti-shapes-value"])
        assert_equal "center", root["data-poetry--motion--confetti-origin-value"]
        assert_equal "1.4", root["data-poetry--motion--confetti-scalar-value"]
        assert_equal "60", root["data-poetry--motion--confetti-angle-value"]
        assert_equal "60", root["data-poetry--motion--confetti-z-index-value"]

        render_inline(Confetti::Component.new(origin: { x: 0.5, y: 0.25 })) { "x" }

        assert_equal "0.5 0.25", page.find("[data-slot=confetti]")["data-poetry--motion--confetti-origin-value"]
      end

      def test_confetti_refuses_pieces_the_canvas_cannot_draw
        [{ colors: ["tomato"] }, { colors: ["#12345"] }, { shapes: [:triangle] }, { scalar: 0 }, { angle: 400 },
         { origin: :corner }, { origin: { x: 1 } }, { origin: { x: "1", y: 2 } }].each do |options|
          assert_raises(ArgumentError, options.inspect) { render_inline(Confetti::Component.new(**options)) { "x" } }
        end
      end

      def test_confetti_names_the_first_color_it_refuses
        error = assert_raises(ArgumentError) do
          render_inline(Confetti::Component.new(colors: %w[#f97316 tomato plum])) { "x" }
        end

        assert_equal "confetti colors: takes hex colors (got \"tomato\")", error.message
      end

      # Without motion no controller value is written, which is where the
      # origin is read otherwise.
      def test_confetti_refuses_a_wrong_origin_with_motion_off_too
        assert_raises(ArgumentError) do
          render_inline(Confetti::Component.new(origin: :corner, animate: false)) { "x" }
        end
      end

      def test_the_confetti_preview_bursts_from_a_button
        render_preview(:default, from: Confetti::Preview)

        assert_selector "[data-slot=confetti] > button", text: "Ship it"
      end

      def test_the_helpers_render_each_effect
        view = ApplicationController.new.view_context

        assert_includes view.poetry_particles, "data-slot=\"particles\""
        assert_includes view.poetry_confetti { "x" }, "data-slot=\"confetti\""
        assert_includes view.poetry_globe, "data-slot=\"globe\""
      end
    end
  end
end
