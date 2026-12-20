# frozen_string_literal: true

module Poetry
  module Docs
    # The gallery indexes, /components, /charts, /motion and /blocks: a card
    # for every entry of the section, with a picture of its first example
    # (Gallery). Each answers its markdown twin at the same address with .md.
    class GalleryController < ApplicationController
      include MarkdownMirror

      def index
        @section = params.require(:section)
        @groups = Gallery.groups(@section)
        @count = @groups.values.sum(&:size)
      end

      private

      def markdown_mirror = Gallery.markdown(params[:section])
    end
  end
end
