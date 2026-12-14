# frozen_string_literal: true

require "test_helper"

# The importmap a captured page starts Poetry's controllers from (HostPage.importmap_json): the app's own, resolved
# with its helpers, or none where the app has no importmap. Rails.application and ApplicationController stand in for
# the app's, for one test each.
class HostPageTest < Minitest::Test
  PAGE = Poetry::Figma::HostPage

  # An importmap that answers with the resolver it was given.
  class Importmap
    def to_json(resolver:) = JSON.generate("imports" => { "resolver" => resolver.to_s })
  end

  # The block runs in an app whose Rails.application has this importmap (none for nil), and whose
  # ApplicationController has helpers. The test process has a Rails with no application: one is added for the block.
  def in_app(importmap)
    flunk "Rails has an application here" if defined?(Rails.application)
    flunk "ApplicationController is already defined" if Object.const_defined?(:ApplicationController, false)
    application = Object.new
    application.define_singleton_method(:importmap) { importmap } if importmap
    made = !Object.const_defined?(:Rails, false)
    Object.const_set(:Rails, Module.new) if made
    Rails.define_singleton_method(:application) { application }
    Object.const_set(:ApplicationController, Class.new { def self.helpers = "the app's helpers" })
    yield
  ensure
    if application
      Rails.singleton_class.remove_method(:application)
      Object.send(:remove_const, :Rails) if made
      Object.send(:remove_const, :ApplicationController)
    end
  end

  def test_an_apps_importmap_is_resolved_with_its_helpers_and_starts_the_page
    in_app(Importmap.new) do
      json = %({"imports":{"resolver":"the app's helpers"}})

      assert_equal json, PAGE.importmap_json
      assert_includes PAGE.render("<p>x</p>"), %(<script type="importmap">#{json}</script>)
    end
  end

  def test_an_app_with_no_importmap_has_none
    in_app(nil) do
      assert_nil PAGE.importmap_json
      refute_includes PAGE.render("<p>x</p>"), "importmap"
    end
  end
end
