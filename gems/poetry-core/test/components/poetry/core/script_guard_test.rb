# frozen_string_literal: true

require "test_helper"

module Poetry
  module Core
    # The script guard: an inline event handler or a javascript: address
    # given to a component raises in development and test, is left out in
    # production and logged, and trusted_attributes: writes one the app
    # means as it is given.
    class ScriptGuardTest < ViewComponent::TestCase
      module Guarded
        class Component < Poetry::Core::Component
          option :href, :string
          option :once, :string
          option :caption, :string

          def call = content_tag(:a, "go", html_attributes.merge(href: href))

          private

          def strict_passthrough? = self.class.strict
        end
        Component.singleton_class.attr_accessor :strict
        Component.strict = true
      end

      # A component handed text that is not the host's, which checks the
      # addresses in it itself.
      module SelfChecked
        class Component < Poetry::Core::Component
          option :href, :string
          checks_its_addresses :href

          def call = content_tag(:span, href.to_s.start_with?("http") ? "link" : "number")
        end

        class Child < Component; end
      end

      def test_an_option_whose_addresses_the_component_checks_itself_is_left_to_it
        assert_equal "javascript:x", SelfChecked::Component.new(href: "javascript:x").href
        assert_equal "javascript:x", SelfChecked::Child.new(href: "javascript:x").href
        assert_raises(ArgumentError) { SelfChecked::Component.new(onclick: "x()") }
      end

      def test_an_inline_handler_raises_with_the_stimulus_spelling_to_write_instead
        error = assert_raises(ArgumentError) { Guarded::Component.new(onclick: "steal()") }

        assert_equal "guarded onclick: is an inline script - wire the behaviour with a Stimulus action " \
                     "(data: { action: \"click->controller#method\" }), or pass it in trusted_attributes: " \
                     "when the script is the app's own", error.message
      end

      def test_a_javascript_address_raises_as_an_option_or_as_an_attribute
        option = assert_raises(ArgumentError) { Guarded::Component.new(href: " JavaScript:steal()") }
        attribute = assert_raises(ArgumentError) { Guarded::Component.new(formaction: "javascript:steal()") }

        assert_includes option.message, "guarded href: is a javascript: address"
        assert_includes attribute.message, "guarded formaction: is a javascript: address"
      end

      def test_every_script_is_said_at_once
        error = assert_raises(ArgumentError) { Guarded::Component.new(onclick: "a()", onload: "b()") }

        assert_equal 2, error.message.split("; ").size
      end

      def test_an_option_named_like_a_handler_and_an_ordinary_address_are_kept
        component = Guarded::Component.new(once: "twice", href: "/home", caption: "javascript: in a sentence",
                                           title: "kept")

        assert_equal ["twice", "/home", "javascript: in a sentence"],
                     [component.once, component.href, component.caption]
        assert_equal "kept", component.html_attributes["title"]
      end

      def test_in_production_a_script_is_left_out_and_logged
        Guarded::Component.strict = false
        component = nil
        log = logged do
          component = Guarded::Component.new(onclick: "steal()", href: "javascript:steal()", title: "kept")
        end

        assert_nil component.href
        assert_equal({ "title" => "kept" }, component.html_attributes.to_h.except("class"))
        assert_includes log, "poetry: guarded onclick: is an inline script"
        assert_includes log, "; guarded href: is a javascript: address"
      ensure
        Guarded::Component.strict = true
      end

      def test_trusted_attributes_are_written_as_given_and_never_as_an_attribute_themselves
        component = Guarded::Component.new(href: "/home", "trusted_attributes" => { onclick: "track()" })
        link = render_inline(component).at_css("a")

        assert_equal ["track()", "/home"], [link["onclick"], link["href"]]
        assert_nil link["trusted_attributes"]
        assert_equal "go()", Guarded::Component.new(trusted_attributes: { onclick: "go()" }).html_attributes["onclick"]
      end

      private

      # What the block logged through Rails.logger.
      def logged
        log = StringIO.new
        original = Rails.logger
        Rails.logger = Logger.new(log)
        yield
        log.string
      ensure
        Rails.logger = original
      end
    end
  end
end
