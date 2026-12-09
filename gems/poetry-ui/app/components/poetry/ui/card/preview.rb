# frozen_string_literal: true

module Poetry
  module Ui
    module Card
      # The Card preview: the title/description default, the full
      # header-action + footer composition, and media above the title.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component do |card|
            card.with_title { "Revenue" }
            card.with_description { "Last 30 days" }
            "$12,345"
          end
        end

        def with_action_and_footer
          render_component do |card|
            card.with_title { "Team" }
            card.with_description { "Active members" }
            card.with_action { embed(Poetry::Ui::Button::Component.new(size: :sm, variant: :outline).with_content("Invite")) }
            card.with_footer { "Updated hourly" }
            "24 members"
          end
        end

        # A visual heads the card above its title, inside the header; the
        # action moves down beside the title. The avatar takes no label:
        # the title beside it already names her.
        def with_media
          render_component do |card|
            card.with_media { embed(Poetry::Ui::Avatar::Component.new(size: :lg).with_content("AE")) }
            card.with_title { "Annie Easley" }
            card.with_description { "Propulsion systems" }
            card.with_action { embed(Poetry::Ui::Button::Component.new(size: :sm, variant: :outline).with_content("Follow")) }
            "Twelve papers and three patents on the Centaur stage."
          end
        end
      end
    end
  end
end
