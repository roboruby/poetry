# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The stable-identity rules against ui's own registry: helpers that
    # render plain tags and mint no id stay quiet inside a loop (key: on
    # them would only leak as an HTML attribute), while a minting
    # component beside them still warns.
    class StableIdentityHelpersTest < ActiveSupport::TestCase
      def test_native_select_option_and_optgroup_in_a_loop_are_clean
        catalog = Poetry::Core::Check::Catalog.from_registry(Poetry::Ui.root)
        findings = Poetry::Core::Check::StableIdentity.new(catalog).lint(<<~ERB)
          <%= poetry_native_select(name: "country") do %>
            <% @regions.each do |region| %>
              <%= poetry_native_select_optgroup(label: region.name) do %>
                <% region.countries.each do |country| %>
                  <%= poetry_native_select_option(value: country.code) { country.name } %>
                <% end %>
              <% end %>
            <% end %>
          <% end %>
          <% @rows.each do |row| %>
            <%= poetry_badge { row.state } %>
            <%= poetry_checkbox(name: "rows[]") %>
          <% end %>
        ERB

        assert_equal ["stable-identity/collection"], findings.map(&:rule), findings.map(&:message).join("\n")
        assert_includes findings.first.message, "poetry_checkbox", "only the minting component warns"
      end

      def test_sidebar_parts_in_a_loop_are_clean
        catalog = Poetry::Core::Check::Catalog.from_registry(Poetry::Ui.root)
        findings = Poetry::Core::Check::StableIdentity.new(catalog).lint(<<~ERB)
          <% @sections.each do |section| %>
            <%= poetry_sidebar_group do %>
              <%= poetry_sidebar_group_label { section.name } %>
              <%= poetry_sidebar_group_content do %>
                <%= poetry_sidebar_menu do %>
                  <% section.links.each do |link| %>
                    <%= poetry_sidebar_menu_item do %>
                      <%= poetry_sidebar_menu_button(href: link.url) { link.name } %>
                      <%= poetry_sidebar_menu_badge { link.count.to_s } %>
                      <%= poetry_tooltip(content: link.hint) { link.name } %>
                    <% end %>
                  <% end %>
                <% end %>
              <% end %>
            <% end %>
            <%= poetry_sidebar_separator %>
          <% end %>
        ERB

        assert_equal ["stable-identity/collection"], findings.map(&:rule), findings.map(&:message).join("\n")
        assert_includes findings.first.message, "poetry_tooltip", "only the minting component warns"
      end
    end
  end
end
