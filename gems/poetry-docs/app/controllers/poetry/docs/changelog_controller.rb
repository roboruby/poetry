# frozen_string_literal: true

module Poetry
  module Docs
    # /changelog: every release of the gems, newest first, from
    # data/changelog.json (Changelog). /changelog.md is its markdown twin
    # and /changelog.xml its Atom feed, one entry a release.
    class ChangelogController < ApplicationController
      include MarkdownMirror

      def show
        @releases = Changelog.releases
      end

      def feed
        @releases = Changelog.releases
        expires_in 1.hour, public: true
        render formats: :atom, layout: false, content_type: "application/atom+xml"
      end

      private

      def markdown_mirror = Changelog.markdown
    end
  end
end
