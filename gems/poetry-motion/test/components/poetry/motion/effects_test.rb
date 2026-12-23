# frozen_string_literal: true

require "test_helper"

module Poetry
  module Motion
    # The four effects render their finished state on the server, wire
    # their controllers, and validate their options against the tokens.
    class EffectsTest < ViewComponent::TestCase
      def test_marquee_renders_one_readable_copy_and_inert_copies_with_a_pause_control
        render_inline(Marquee::Component.new(label: "Customers", repeat: 3)) { "<span>Acme</span>".html_safe }
        root = page.find("[data-slot=marquee]")

        assert_equal "region", root["role"]
        assert_equal "Customers", root["aria-label"]
        assert_equal "poetry--motion--marquee", root["data-controller"]
        assert_includes root["style"], "--marquee-duration: 40s"
        tracks = page.all("[data-slot=marquee-track]", visible: :all)

        assert_equal 3, tracks.size
        assert_nil tracks.first["aria-hidden"]
        assert(tracks.drop(1).all? { |track| track["aria-hidden"] == "true" && track[:inert] })
        pause = page.find("button[data-slot=marquee-pause]")

        assert_equal "false", pause["aria-pressed"]
        assert_equal "click->poetry--motion--marquee#toggle", pause["data-action"]
        assert_equal "pause", pause["data-poetry--motion--marquee-target"]
      end

      def test_marquee_without_pause_or_motion
        render_inline(Marquee::Component.new(pausable: false, animate: false)) { "x" }

        assert_no_selector "[data-slot=marquee-pause]"
        assert_selector "[data-slot=marquee][data-animate=false]"
      end

      def test_marquee_validates_its_options
        assert_raises(ActiveModel::ValidationError, ArgumentError) do
          render_inline(Marquee::Component.new(direction: :sideways)) { "x" }
        end
        assert_raises(ActiveModel::ValidationError, ArgumentError) do
          render_inline(Marquee::Component.new(repeat: 1)) { "x" }
        end
      end

      def test_text_reveal_renders_the_text_for_readers_and_hidden_words
        render_inline(TextReveal::Component.new("Every word arrives", tag: :h2))
        root = page.find("h2[data-slot=text-reveal]")

        assert_includes root["style"], "--reveal-count: 3"
        assert_equal "poetry--motion--text-reveal", root["data-controller"]
        assert_selector "h2 > span.sr-only", text: "Every word arrives", visible: :all
        words = page.all("[aria-hidden=true] [data-slot=text-reveal-word]", visible: :all)

        assert_equal %w[Every word arrives], words.map(&:text)
        assert_equal "--word-index: 2", words.last["style"]
      end

      def test_text_reveal_without_motion_wires_nothing
        render_inline(TextReveal::Component.new("Still", animate: false))

        assert_nil page.find("[data-slot=text-reveal]")["data-controller"]
      end

      def test_number_ticker_renders_the_final_number_twice_and_its_count_values
        render_inline(NumberTicker::Component.new(value: 12_480, from: 100, delay: 200))
        root = page.find("[data-slot=number-ticker]")

        assert_selector ".sr-only", text: "12,480", visible: :all
        display = page.find("[data-slot=number-ticker-display]", visible: :all)

        assert_equal "12,480", display.text
        assert_equal "true", display["aria-hidden"]
        assert_equal "display", display["data-poetry--motion--number-ticker-target"]
        assert_equal "12480.0", root["data-poetry--motion--number-ticker-value-value"]
        assert_equal "100.0", root["data-poetry--motion--number-ticker-from-value"]
        assert_equal "gentle", root["data-poetry--motion--number-ticker-spring-value"]
        assert_equal "in_view", root["data-poetry--motion--number-ticker-trigger-value"]
        assert_equal "200", root["data-poetry--motion--number-ticker-delay-value"]
        assert_nil root["data-poetry--motion--number-ticker-animate-value"]
      end

      def test_number_ticker_formats_currency_and_percent_on_the_server
        render_inline(NumberTicker::Component.new(value: 48_250.5,
                                                  format: { style: "currency", currency: "USD",
                                                            minimumFractionDigits: 2 }))

        assert_equal "$48,250.50", page.find("[data-slot=number-ticker-display]", visible: :all).text
        assert_includes page.find("[data-slot=number-ticker]")["data-poetry--motion--number-ticker-format-value"],
                        "\"currency\":\"USD\""

        render_inline(NumberTicker::Component.new(value: 0.982, format: { style: "percent", maximumFractionDigits: 1 }))

        assert_equal "98.2%", page.find("[data-slot=number-ticker-display]", visible: :all).text
      end

      # Rails asks what it renders for `format` and reads the answer as the
      # format of the template. A render that goes through the renderer
      # asks, as a render from a controller does, so the option's Hash is
      # never what the component answers with.
      def test_number_ticker_with_a_format_renders_through_the_renderer
        component = NumberTicker::Component.new(value: 48_250.5, format: { style: "currency", currency: "USD" })

        html = vc_test_controller.view_context.render(renderable: component)

        assert_includes html, "$48,250.50"
        assert_includes html, "data-poetry--motion--number-ticker-format-value"
        assert_nil component.format, "Rails is left with its default"
        kept = component.number_format.to_h.transform_keys(&:to_s)

        assert_equal({ "style" => "currency", "currency" => "USD" }, kept)
      end

      # The controller keeps the screen reader's copy in step when the value
      # changes on the page.
      def test_number_ticker_targets_the_readers_number_and_the_digits
        render_inline(NumberTicker::Component.new(value: 12))

        assert_equal "reader", page.find(".sr-only", visible: :all)["data-poetry--motion--number-ticker-target"]
        assert_equal "display", page.find("[aria-hidden]", visible: :all)["data-poetry--motion--number-ticker-target"]
      end

      def test_number_ticker_rejects_tokens_it_does_not_know
        assert_raises(ActiveModel::ValidationError, ArgumentError) do
          render_inline(NumberTicker::Component.new(value: 1, spring: :limp))
        end
        assert_raises(ActiveModel::ValidationError, ArgumentError) do
          render_inline(NumberTicker::Component.new(value: 1, trigger: :hover))
        end
      end

      # A spring given as numbers reaches the controller in the token's own
      # shape, stiffness, damping and mass, which the policy reads as it
      # reads a token's value; mass is 1 when it is left out.
      def test_number_ticker_takes_a_spring_as_numbers
        render_inline(NumberTicker::Component.new(value: 12_480, spring: { stiffness: 100, damping: 60 }))

        assert_equal "100 60 1",
                     page.find("[data-slot=number-ticker]")["data-poetry--motion--number-ticker-spring-value"]

        render_inline(NumberTicker::Component.new(value: 1, spring: { "stiffness" => 100.0, "damping" => 10.5,
                                                                      "mass" => 2 }))

        assert_equal "100 10.5 2",
                     page.find("[data-slot=number-ticker]")["data-poetry--motion--number-ticker-spring-value"]

        render_inline(NumberTicker::Component.new(value: 1, spring: "bouncy"))

        assert_equal "bouncy", page.find("[data-slot=number-ticker]")["data-poetry--motion--number-ticker-spring-value"]
      end

      def test_every_spring_effect_takes_numbers
        numbers = { stiffness: 300, damping: 60, mass: 1 }
        render_inline(TiltCard::Component.new(spring: numbers)) { "Card" }

        assert_equal "300 60 1", page.find("[data-slot=tilt-card]")["data-poetry--motion--tilt-card-spring-value"]

        render_inline(Magnetic::Component.new(spring: numbers)) { "Go" }

        assert_equal "300 60 1", page.find("[data-slot=magnetic]")["data-poetry--motion--magnetic-spring-value"]

        render_inline(Draggable::Component.new(spring: numbers)) { "Drag" }

        assert_equal "300 60 1", page.find("[data-slot=draggable]")["data-poetry--motion--draggable-spring-value"]

        render_inline(Dock::Component.new(label: "Apps", spring: numbers)) { "<a href='/'>Home</a>".html_safe }

        assert_equal "300 60 1", page.find("[data-slot=dock]")["data-poetry--motion--dock-spring-value"]
      end

      # An effect given no spring writes none, so its controller keeps its
      # own default, as before a spring took numbers: an empty value is no
      # spring the policy can read.
      def test_an_effect_given_no_spring_leaves_the_controller_its_default
        render_inline(TiltCard::Component.new(spring: nil)) { "Card" }

        assert_nil page.find("[data-slot=tilt-card]")["data-poetry--motion--tilt-card-spring-value"]

        render_inline(NumberTicker::Component.new(value: 1, spring: nil))

        assert_nil page.find("[data-slot=number-ticker]")["data-poetry--motion--number-ticker-spring-value"]
      end

      # Stiffness and mass above 0, damping 0 or more (0 swings for ever),
      # and no key a spring does not have. The message names the number
      # and what it may be, or the keys a spring takes when one is missing
      # or unknown.
      def test_a_spring_given_as_numbers_is_checked
        {
          { stiffness: 0, damping: 10 } => "stiffness: 0 is not a number above 0",
          { stiffness: 100, damping: -1 } => "damping: -1 is not a number 0 or more",
          { stiffness: 100, damping: 10, mass: 0 } => "mass: 0 is not a number above 0",
          { stiffness: 100 } => "takes stiffness:, damping: and mass:",
          { stiffness: 100, damping: 10, bounce: 1 } => "takes stiffness:, damping: and mass:",
          { stiffness: "100", damping: 10 } => 'stiffness: "100" is not a number above 0',
          { stiffness: Float::INFINITY, damping: 10 } => "stiffness: Infinity is not a number above 0",
          { stiffness: Complex(100, 1), damping: 10 } => "stiffness: (100+1i) is not a number above 0"
        }.each do |spring, said|
          error = assert_raises(ArgumentError, spring.inspect) do
            render_inline(NumberTicker::Component.new(value: 1, spring: spring))
          end

          assert_includes error.message, "number_ticker spring: #{said}"
        end
        render_inline(NumberTicker::Component.new(value: 1, spring: { stiffness: 100, damping: 0 }))

        assert_equal "100 0 1",
                     page.find("[data-slot=number-ticker]")["data-poetry--motion--number-ticker-spring-value"]
      end

      # A number ticker checks its spring with its other options before it
      # renders: given a spring it cannot take and a negative delay, it
      # names the spring.
      def test_a_number_ticker_checks_its_spring_with_its_other_options
        delay = assert_raises(ArgumentError) { render_inline(NumberTicker::Component.new(value: 1, delay: -1)) }
        both = assert_raises(ArgumentError) do
          render_inline(NumberTicker::Component.new(value: 1, spring: { stiffness: 0, damping: 10 }, delay: -1))
        end

        assert_equal "number_ticker delay: must be zero or more milliseconds", delay.message
        assert_equal "number_ticker spring: stiffness: 0 is not a number above 0", both.message
      end

      # A spring that is neither shape is reported when the effect is
      # built, with the tokens and a did-you-mean, as an unknown token
      # always was.
      def test_a_spring_that_is_neither_a_token_nor_numbers_raises
        assert_raises(ArgumentError) { TiltCard::Component.new(spring: 400) }
        error = assert_raises(ArgumentError) { TiltCard::Component.new(spring: :snapy) }

        assert_match(/spring: :snapy is not one of :gentle, :snappy, :bouncy/, error.message)
        assert_match(/snappy/, error.message.split("bouncy").last)
      end

      # The tokens stay the option's enum for the registry and `poetry
      # check`; the description names the numbers.
      def test_the_registry_keeps_the_spring_tokens_and_names_the_numbers
        spring = NumberTicker::Component.prop_definitions[:options].find { |option| option[:name] == :spring }

        assert_equal %i[gentle snappy bouncy], spring[:variants]
        assert_equal :gentle, spring[:default]
        assert_match(/stiffness:, damping:, mass:/, spring[:description])
      end

      def test_tilt_card_renders_flat_with_a_layer_that_leans
        render_inline(TiltCard::Component.new(max: 12)) { "<p>Card</p>".html_safe }
        root = page.find("[data-slot=tilt-card]")

        assert_equal "poetry--motion--tilt-card", root["data-controller"]
        assert_equal "12", root["data-poetry--motion--tilt-card-max-value"]
        layer = root.find("[data-slot=tilt-card-layer]")

        assert_equal "layer", layer["data-poetry--motion--tilt-card-target"]
        assert_nil layer["style"]
        assert_selector "[data-slot=tilt-card-layer] > p", text: "Card"
      end

      def test_the_effects_list_their_motion_behaviors
        assert_equal(%w[animate spring], NumberTicker::Component.behavior_definitions.map { |b| b["name"] })
        assert_equal(%w[pointer spring], TiltCard::Component.behavior_definitions.map { |b| b["name"] })
        assert_equal(%w[scroll_value], TextReveal::Component.behavior_definitions.map { |b| b["name"] })
        assert_match(/decoration/, NumberTicker::Component.agent_rules.first)
      end

      def test_the_helpers_render_each_effect
        view = ApplicationController.new.view_context

        assert_includes view.poetry_marquee { "x" }, "data-slot=\"marquee\""
        assert_includes view.poetry_text_reveal("Hi"), "data-slot=\"text-reveal\""
        assert_includes view.poetry_number_ticker(value: 3), "data-slot=\"number-ticker\""
        assert_includes view.poetry_tilt_card { "x" }, "data-slot=\"tilt-card\""
      end
    end
  end
end
