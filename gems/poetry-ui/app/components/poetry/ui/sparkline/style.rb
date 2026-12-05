# frozen_string_literal: true

module Poetry
  module Ui
    module Sparkline
      # Style dictionary for the Sparkline - structural utilities on
      # semantic tokens, written once for every theme: the line is the
      # element's text color, so a state's color is the token's, and cn
      # names arrive only when a theme wants to own this look. The
      # drawing stretches to its box (h-8 by default; pass a class for
      # another height).
      class Style < Poetry::Core::Style
        base "block h-8 w-full overflow-visible text-primary " \
             "data-[variant=success]:text-success data-[variant=warning]:text-warning " \
             "data-[variant=info]:text-info data-[variant=destructive]:text-destructive"

        element :line, ""
        element :area, ""
      end
    end
  end
end
