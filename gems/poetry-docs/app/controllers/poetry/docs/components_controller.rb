module Poetry
  module Docs
    class ComponentsController < ApplicationController
      include MarkdownMirror

      def show
        @entry = DocsCatalog.find("components", params[:slug])
        raise ActionController::RoutingError, "unknown component #{params[:slug]}" unless @entry

        @examples = helpers.docs_examples_for("components", @entry.slug)
        render template: "poetry/docs/docs/page"
      end

      private

      # The markdown mirror (the append-.md contract): the same page
      # address serves the component's registry-derived contract section -
      # what an agent wants from the page, without the chrome. It is written
      # from the committed registry once (ComponentTwins), never from a
      # registry built for the request.
      def markdown_mirror
        ComponentTwins.text(params[:slug]) or
          raise ActionController::RoutingError, "unknown component #{params[:slug]}"
      end

      # Whether the page has a twin, for its head's link and Link header:
      # the slug's registry key, with nothing written.
      def markdown_mirror? = ComponentTwins.key(params[:slug]).present?
    end
  end
end
