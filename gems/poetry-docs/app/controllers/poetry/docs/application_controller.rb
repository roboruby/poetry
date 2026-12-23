module Poetry
  module Docs
    # The engine's own base: the docs' layout, never the host's, and no host
    # filters. Every docs controller inherits from here.
    class ApplicationController < ActionController::Base
      layout "poetry/docs/application"
      stale_when_importmap_changes

      # The docs' own cache (Poetry::Docs.config.cache_store), read on every
      # call: a host configures the docs after the controllers are loaded.
      def self.cache_store = Poetry::Docs.config.cache_store
      def cache_store = Poetry::Docs.config.cache_store
    end
  end
end
