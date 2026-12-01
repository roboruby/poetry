# frozen_string_literal: true

module Poetry
  module Ui
    module Dialog
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component do |dialog|
            dialog.with_trigger(variant: :outline) { "Edit profile" }
            dialog.with_title { "Edit profile" }
            dialog.with_description { "Make changes and save when done." }
            dialog.with_footer do
              embed(Poetry::Ui::Button::Component.new.with_content("Save changes"))
            end
            "Profile form goes here."
          end
        end

        def confirmation
          render_component(dismissible: false) do |dialog|
            dialog.with_trigger(variant: :destructive) { "Delete account" }
            dialog.with_title { "Are you absolutely sure?" }
            dialog.with_description { "This permanently deletes your account and all data." }
            dialog.with_footer do
              embed(Poetry::Ui::Button::Component.new(variant: :destructive).with_content("Delete"))
            end
            ""
          end
        end

        # open: true - the server decides the dialog is open, so it opens,
        # as a modal, when the page arrives. It needs no trigger.
        def opened_by_the_server
          render_component(open: true) do |dialog|
            dialog.with_title { "Edit profile" }
            dialog.with_description { "This page arrived with its dialog open." }
            dialog.with_footer do
              embed(Poetry::Ui::Button::Component.new.with_content("Save changes"))
            end
            "Profile form goes here."
          end
        end
      end
    end
  end
end
