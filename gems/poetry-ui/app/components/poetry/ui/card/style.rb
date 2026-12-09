# frozen_string_literal: true

module Poetry
  module Ui
    module Card
      # Re-expressed through the cn-* theme layer: grid machinery
      # stays inline (upstream's split), the surface treatment + spacing
      # ride themes/default.css.
      class Style < Poetry::Core::Style
        base "cn-card flex flex-col group/card"

        element :header, "cn-card-header grid auto-rows-min items-start " \
                         "has-data-[slot=card-action]:grid-cols-[1fr_auto] @container/card-header " \
                         "group/card-header has-data-[slot=card-description]:grid-rows-[auto_auto]"
        # The media row above the title: across the header's columns, with
        # the room every theme gives a media well above its title (mb-2,
        # as the empty state's and the alert dialog's).
        element :media, "col-span-full mb-2"
        element :title, "cn-card-title"
        element :description, "cn-card-description"
        element :action, "col-start-2 row-span-2 row-start-1 self-start justify-self-end"
        # Below a media row the action starts on the title's row.
        element :action_below_media, "row-start-2"
        element :content, "cn-card-content"
        element :footer, "cn-card-footer flex items-center"
      end
    end
  end
end
