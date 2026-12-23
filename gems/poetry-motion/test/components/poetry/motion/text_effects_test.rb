# frozen_string_literal: true

require "test_helper"

module Poetry
  module Motion
    # The rank-three text effects render the finished text for readers and
    # for the eye, and animate only an aria-hidden copy.
    class TextEffectsTest < ViewComponent::TestCase
      def test_typewriter_renders_the_whole_line_twice_with_a_caret
        render_inline(Typewriter::Component.new("Hello there", speed: 30))
        root = page.find("[data-slot=typewriter]")

        assert_selector ".sr-only", text: "Hello there", visible: :all
        display = page.find("[data-slot=typewriter-display]", visible: :all)

        assert_equal "Hello there", display.text
        assert_equal "true", display["aria-hidden"]
        assert root.matches_css?("[data-cursor]")
        assert_equal "30", root["data-poetry--motion--typewriter-speed-value"]
        assert_raises(ArgumentError) { render_inline(Typewriter::Component.new("x", speed: 1)) }
      end

      def test_scramble_renders_its_text_and_a_duration_in_milliseconds
        render_inline(Scramble::Component.new("ACCESS", duration: :fast))

        assert_equal "400", page.find("[data-slot=scramble]")["data-poetry--motion--scramble-duration-value"]
        assert_equal "ACCESS", page.find("[data-slot=scramble-display]", visible: :all).text
      end

      def test_word_rotate_stacks_the_words_with_the_first_active
        render_inline(WordRotate::Component.new(words: %w[faster safer], rounds: 2))
        root = page.find("[data-slot=word-rotate]")

        assert_selector ".sr-only", text: "faster", visible: :all
        words = page.all("[data-slot=word-rotate-word]", visible: :all)

        assert_equal %w[faster safer], words.map(&:text)
        assert words.first.matches_css?("[data-active]", visible: :all)
        refute words.last.matches_css?("[data-active]", visible: :all)
        assert_equal "2", root["data-poetry--motion--word-rotate-rounds-value"]
        assert_raises(ArgumentError) { render_inline(WordRotate::Component.new(words: %w[alone])) }
      end

      # The way the next word travels is on the root for the stylesheet:
      # up, as it always turned, unless direction: says down.
      def test_word_rotate_says_which_way_the_words_travel
        render_inline(WordRotate::Component.new(words: %w[faster safer]))

        assert_equal "up", page.find("[data-slot=word-rotate]")["data-direction"]

        render_inline(WordRotate::Component.new(words: %w[faster safer], direction: :down))

        assert_equal "down", page.find("[data-slot=word-rotate]")["data-direction"]
        assert_raises(ActiveModel::ValidationError, ArgumentError) do
          render_inline(WordRotate::Component.new(words: %w[faster safer], direction: :sideways))
        end
      end

      # The from_above preview shows the headline's words dropping in from
      # above.
      def test_the_from_above_preview_turns_its_words_downward
        render_preview(:from_above, from: WordRotate::Preview)
        root = page.find("[data-slot=word-rotate]")

        assert_equal "down", root["data-direction"]
        assert_equal %w[faster safer together], page.all("[data-slot=word-rotate-word]", visible: :all).map(&:text)
      end

      # The leaving word's state is part of the word's declared surface.
      def test_word_rotate_declares_the_leaving_state_and_the_direction
        states = WordRotate::Component.part_definitions.to_h do |part|
          [part["name"], part["states"].index_by { |state| state["attr"] }]
        end

        assert_includes states["word-rotate-word"].keys, "data-ending-style"
        assert_equal %w[up down], states["word-rotate"]["data-direction"]["values"]
      end

      # with_word takes markup; a screen reader hears the first one's text.
      def test_word_rotate_takes_words_with_markup
        render_preview(:markup, from: WordRotate::Preview)
        words = page.all("[data-slot=word-rotate-word]", visible: :all)

        assert_equal ["much faster", "far safer"], words.map(&:text)
        assert_selector "[data-slot=word-rotate-word] > em", text: "much", visible: :all
        assert_equal "much faster", page.find(".sr-only", visible: :all).text
        assert_no_selector ".sr-only em", visible: :all
        assert words.first.matches_css?("[data-active]", visible: :all)
        assert_includes words.last[:class], "text-primary"
        assert_equal "word", words.last["data-poetry--motion--word-rotate-target"]
      end

      # As a template writes it: through the helper, in a loop, each word an ERB block.
      def test_the_word_rotate_helper_passes_its_words_on
        html = ApplicationController.new.view_context.render(inline: <<~ERB)
          <%= poetry_word_rotate do |rotate| %>
            <% %w[faster safer].each do |word| %>
              <% rotate.with_word(class: "gap-2") do %><b><%= word %></b><% end %>
            <% end %>
          <% end %>
        ERB
        words = Capybara.string(html).all("[data-slot=word-rotate-word].gap-2 > b", visible: :all)

        assert_equal %w[faster safer], words.map(&:text)
      end

      def test_word_rotate_hears_a_words_label_and_wants_one_way_of_giving_words
        render_inline(WordRotate::Component.new) do |rotate|
          rotate.with_word(label: "faster") { "<svg></svg>".html_safe }
          rotate.with_word { "safer" }
        end

        assert_equal "faster", page.find(".sr-only", visible: :all).text
        assert_raises(ArgumentError) { render_inline(WordRotate::Component.new) }
        assert_raises(ArgumentError) { render_inline(WordRotate::Component.new) { |rotate| rotate.with_word { "alone" } } }
        both = assert_raises(ArgumentError) do
          render_inline(WordRotate::Component.new(words: %w[a b])) do |rotate|
            %w[c d].each { |word| rotate.with_word { word } }
          end
        end

        assert_equal "word_rotate takes words: or with_word, not both", both.message
      end

      def test_without_motion_nothing_is_wired
        render_inline(Typewriter::Component.new("Still", animate: false))

        assert_nil page.find("[data-slot=typewriter]")["data-controller"]
      end

      def test_the_helpers_render_each_effect
        view = ApplicationController.new.view_context

        assert_includes view.poetry_typewriter("Hi"), "data-slot=\"typewriter\""
        assert_includes view.poetry_scramble("Hi"), "data-slot=\"scramble\""
        assert_includes view.poetry_word_rotate(words: %w[a b]), "data-slot=\"word-rotate\""
      end
    end
  end
end
