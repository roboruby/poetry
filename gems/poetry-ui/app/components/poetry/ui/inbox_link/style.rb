# frozen_string_literal: true

module Poetry
  module Ui
    module InboxLink
      # Style dictionary for the InboxLink - structural utilities on
      # semantic tokens, written once for every theme. The link is a
      # Button or a Link and wears their theme's look; this dictionary
      # only lays the parts out: a column for a card, a wrapping row for
      # a banner, the link after the text.
      class Style < Poetry::Core::Style
        base "flex flex-col gap-3 data-[variant=inline]:flex-row data-[variant=inline]:flex-wrap " \
             "data-[variant=inline]:items-baseline data-[variant=inline]:gap-x-1.5 data-[variant=inline]:gap-y-2"

        element :action, "w-full"
        element :hint, "text-sm text-muted-foreground"
        element :fallback, "text-sm text-muted-foreground"
      end
    end
  end
end
