# The blocks gallery: one page per vetted composed screen.
# The preview renders the REAL gem template inline; the code tab shows the
# exact source `describe_block` returns and `poetry:block` copies in - the
# shadcn model one altitude up: what you see is exactly what you'd own.
module Poetry
  module Docs
    class BlocksController < ApplicationController
      include MarkdownMirror

      def show
        @entry = DocsCatalog.find("blocks", params[:slug])
        raise ActionController::RoutingError, "unknown block #{params[:slug]}" unless @entry

        meta = DocsCatalog.block_meta(@entry.slug)
        @components = meta.fetch("components")
        @source = DocsMarkdown.block_source(meta)
        # The screen recipes that pull this block into a working slice.
        @recipes = Poetry::Ui::Recipes.definitions.select do |recipe|
          Array(recipe["registry_dependencies"]).include?(@entry.slug)
        end
        render template: "poetry/docs/docs/block_page"
      end

      private

      def markdown_mirror
        entry = DocsCatalog.find("blocks", params[:slug])
        raise ActionController::RoutingError, "unknown block #{params[:slug]}" unless entry

        DocsMarkdown.block(entry)
      end
    end
  end
end
