# frozen_string_literal: true

module Poetry
  module Docs
    # The ⌘K palette's Reference group: a deep link to every heading on the
    # site, more than a thousand of them, served apart from the pages so a
    # page does not carry them. The docs-search controller loads it once a
    # page has loaded and the browser is idle, or as soon as the palette is
    # reached, and moves the group into the palette's list. The address
    # carries SearchIndex.reference_version, so a browser keeps it until the
    # index or Poetry's markup changes; any other version is not kept.
    class SearchController < ApplicationController
      def reference
        if params[:v] == SearchIndex.reference_version
          expires_in 1.year, public: true, immutable: true
        else
          expires_now
        end
        render layout: false
      end
    end
  end
end
