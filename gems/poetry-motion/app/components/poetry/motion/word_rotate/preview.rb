# frozen_string_literal: true

module Poetry
  module Motion
    module WordRotate
      # Word rotate previews: a headline with a turning word, rising from
      # below or dropping in from above.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(words: %w[faster safer together], class: "text-3xl font-semibold text-primary")
        end

        def from_above
          render_component(words: %w[faster safer together], direction: :down,
                           class: "text-3xl font-semibold text-primary")
        end
      end
    end
  end
end
