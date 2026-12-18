# frozen_string_literal: true

# The Shared Element page's live example: the second of its two pages.
# The example's card links here, and this page gives its own card the
# same name, so the Turbo visit between the two morphs one card into the
# other. Both pages carry the view-transition meta tag the morph needs.
#
# Nothing is stored: the page the card was opened on rides the address,
# and Back leads there.
module Poetry
  module Docs
    class SharedElementDemoController < ApplicationController
      layout "poetry/docs/example"

      # The gallery page at its example, so the card is on screen when
      # the visit back lands.
      GALLERY = "/motion/shared-element#default"
      # Where Back leads, by the page the card was opened on: the gallery
      # page or the example's standalone view.
      BACK = {
        "/motion/shared-element" => GALLERY,
        "/examples/motion/shared-element/default" => "/examples/motion/shared-element/default"
      }.freeze

      # GET: the detail page. An address that names neither page leads
      # back to the gallery page.
      def show
        @back = BACK.fetch(params[:page], GALLERY)
      end
    end
  end
end
