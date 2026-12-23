# frozen_string_literal: true

module Poetry
  module Motion
    module WordRotate
      # A word that turns over into the next, in place: "Build faster",
      # "Build safer". The words are server-rendered and stacked in one cell
      # sized to the longest, so the line never reflows; the first shows,
      # and a screen reader hears only it. Hover and focus pause it, and it
      # stops after its rounds, back on the first word.
      #
      # A word can be more than text: with_word takes markup, an icon beside
      # the word or a styled part of it.
      #
      # The word leaving carries data-ending-style from its turn until its
      # transition ends, so a stylesheet can send it on its own path.
      #
      # @example
      #   Build <%= poetry_word_rotate(words: %w[faster safer together]) %>
      # @example Words that drop in from above
      #   Build <%= poetry_word_rotate(words: %w[faster safer together], direction: :down) %>
      # @example Words with an icon
      #   <%= poetry_word_rotate do |rotate| %>
      #     <% rotate.with_word { safe_join([poetry_icon(name: :zap), "faster"]) } %>
      #     <% rotate.with_word { safe_join([poetry_icon(name: :shield), "safer"]) } %>
      #   <% end %>
      class Component < Poetry::Core::Component
        include Poetry::Motion::Options

        # Which way the next word travels as it arrives.
        DIRECTIONS = %i[up down].freeze

        AGENT_RULES = [
          "The first word is the one that counts: it is what renders, what a screen reader hears and " \
          "where the rotation stops. Order the words so the sentence reads right with only it.",
          "Keep rounds: small. A rotation that runs past five seconds is auto-updating content and " \
          "needs a way to stop it (WCAG 2.2.2); rounds: 0 never stops.",
          "with_word is for how a word looks: it is drawn aria-hidden, so never put a link or a button in " \
          "it. Give the first one label: when its text alone does not read right."
        ].freeze

        renders_many :faces,
                     doc: "The words as markup, in place of words: with_word (label: what a screen reader hears, " \
                          "its own text when left out; other options ride onto the word's element).",
                     types: {
                       word: {
                         renders: lambda { |label: nil, **attrs, &block|
                           entries << { content: capture(&block), label: label, attrs: attrs }
                           nil
                         },
                         as: :word
                       }
                     }

        use_stimulus do
          on :root do
            controller :word_rotate, if: :animate do
              register
              value :interval
              value :rounds
            end
          end
          on :word do
            controller(:word_rotate, if: :animate) { target :word }
          end
        end

        motion_options
        option :words, :list, default: [],
                              doc: "The words, the first one first; or give each its markup using with_word."
        option :interval, :integer, default: 2500, doc: "Milliseconds each word shows."
        option :rounds, :integer, default: 1, doc: "How many times it goes through the words; 0 keeps going."
        option :direction, :symbol, default: :up,
                                    doc: "Which way the next word travels: up, rising from below, or down, " \
                                         "dropping in from above while the last one drops out below."

        validates :direction, inclusion: { in: DIRECTIONS }

        part "word-rotate", "The cell the words share, sized to the longest",
             states: {
               "data-direction" => { condition: "always - the way the next word travels",
                                     values: DIRECTIONS.map(&:to_s) }
             }
        part "word-rotate-word", "One word; the active one shows",
             states: { "data-active" => "the word showing",
                       "data-ending-style" => "the word leaving, from its turn until its transition ends" }

        def before_render
          raise ArgumentError, "word_rotate takes words: or with_word, not both" if words.any? && faces?
          raise ArgumentError, "word_rotate needs at least two words: (or two with_word)" if turning.size < 2

          ensure_within!(:interval, 500..20_000)
          ensure_within!(:rounds, 0..20)
        end

        def call
          tag.span(**root_attributes) do
            stack = turning.each_with_index.map { |entry, index| word(entry, active: index.zero?) }
            safe_join([content_tag(:span, spoken(turning.first), class: css(:reader)),
                       content_tag(:span, safe_join(stack), "aria-hidden" => "true", class: css(:stack))])
          end
        end

        def root_attributes
          super({ "data-direction" => direction })
        end

        private

        # What with_word gave, in order.
        def entries
          @entries ||= []
        end

        # The words to turn through: words:, or with_word's, which faces? has run.
        def turning
          return entries if faces?

          words.map { |word| { content: word, attrs: {} } }
        end

        # One word's element.
        def word(entry, active:)
          attrs = { "data-slot" => "word-rotate-word", class: css(:word, class: entry[:attrs][:class]),
                    **stimulus_attributes_for(:word) }
          attrs["data-active"] = "" if active
          content_tag(:span, entry[:content],
                      **Poetry::Core::HTML::Attributes.merged(attrs, entry[:attrs].except(:class)))
        end

        # The first word as a screen reader hears it.
        def spoken(entry)
          entry[:label].presence || strip_tags(entry[:content]).squish
        end
      end
    end
  end
end
