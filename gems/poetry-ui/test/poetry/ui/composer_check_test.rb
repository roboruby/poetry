# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The Composer's menus as the docs and the previews write them pass the
    # check: with_menu comes from Composer::Menus, a convenience the
    # registry lists among the Composer's slot extras, and
    # poetry_composer_menu_options yields the builder its view adds options
    # to. A setter the Composer does not have still fails.
    class ComposerCheckTest < Minitest::Test
      # The view a server-fed menu asks, as the helper's documentation writes it.
      MENTIONS = <<~ERB
        <%= poetry_composer_menu_options(icon: :user) do |menu| %>
          <% @people.each do |person| %>
            <% menu.with_item(value: person.handle, label: person.name, description: person.title) %>
          <% end %>
        <% end %>
      ERB

      def catalog
        @catalog ||= Poetry::Core::Check::Catalog.from_registry(
          Poetry::Ui.root,
          helpers: ComponentsHelper.public_instance_methods(false).grep(/\Apoetry_/),
          icon_names: Poetry::Core::Icons.set.names
        )
      end

      def errors(source)
        Poetry::Core::Check.lint(source, catalog: catalog).select { |finding| finding.severity == :error }
                           .map { |finding| "#{finding.rule}: #{finding.message}" }
      end

      def preview(name)
        Poetry::Ui.root.join("app/components/poetry/ui/composer/#{name}.html.erb").read
      end

      def test_the_menus_and_the_view_a_server_fed_menu_asks_pass
        assert_empty errors(preview("menus_preview")), "three menus, each with its options"
        assert_empty errors(preview("server_menu_preview")), "a menu given src:"
        assert_empty errors(MENTIONS), "the server's answer, menu.with_item per match"
      end

      def test_a_setter_the_composer_does_not_have_still_fails
        source = <<~ERB
          <%= poetry_composer(id: "composer", url: "/messages") do |composer| %>
            <% composer.with_menus(trigger: "@", label: "People") %>
          <% end %>
        ERB
        finding = Poetry::Core::Check.lint(source, catalog: catalog).find { |found| found.rule == "unknown-slot" }

        assert_equal "poetry_composer has no slot menus", finding&.message
        assert_includes finding.suggestion.to_s, "menu"
      end
    end
  end
end
