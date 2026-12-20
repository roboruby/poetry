# frozen_string_literal: true

module Poetry
  module Docs
    # /themes, the theme builder (ThemeBuilder): the choices ride the query
    # string, so a theme's address is the theme. /themes.md is its markdown
    # twin with the same query, and /themes/DESIGN.md downloads the theme's
    # DESIGN.md, the file `bin/rails poetry:design:import` reads.
    #
    # The page renders under its base theme's style class (@docs_style,
    # which the layout pins against the stored choice), and Turbo Drive
    # sits it out: Turbo never rewrites <html>, so a visit in or out has to
    # be a whole page.
    class ThemesController < ApplicationController
      include MarkdownMirror

      # The download is itself a .md address, and its own file, not a twin.
      skip_before_action :serve_markdown_mirror, only: :design
      skip_after_action :advertise_markdown_mirror, only: :design

      # The query parameters a theme is made of.
      CHOICES = %i[base neutral primary color radius keep].freeze

      # A submitted form names every choice; it lands on the theme's own
      # address, defaults left out, unless a choice was not understood (the
      # page then shows the error and keeps what was typed).
      def show
        @builder = builder
        given = request.query_parameters.slice(*CHOICES.map(&:to_s))
        return redirect_to(themes_path(@builder.query)) if @builder.errors.empty? && given != @builder.query

        @docs_style = @builder.base
      end

      def design
        send_data builder.design_md, filename: ThemeBuilder::SOURCE, type: "text/markdown; charset=utf-8",
                                     disposition: "attachment"
      end

      private

      def builder
        @builder ||= ThemeBuilder.from_params(params.slice(*CHOICES).permit(*CHOICES))
      end

      def design_url = theme_design_url(builder.query)

      def markdown_mirror
        entry = DocsCatalog.docs.find { |candidate| candidate.slug == "themes" }
        "# #{entry.title}\n\n#{entry.description}\n\n#{builder.markdown(design_url: design_url)}"
      end

      # The twin keeps the theme: the same query on the .md address.
      def markdown_alternate_path
        query = builder.query
        query.empty? ? "#{request.path}.md" : "#{request.path}.md?#{query.to_query}"
      end
    end
  end
end
