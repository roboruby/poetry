# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module ReorderableList
      class ComponentTest < ViewComponent::TestCase
        # A record as a key: its id is what a move names, its dom_id what
        # its row's id is made from.
        Slide = Struct.new(:id) do
          include ActiveModel::Conversion

          def self.model_name = ActiveModel::Name.new(self, nil, "Slide")

          def model_name = self.class.model_name

          def persisted? = true
        end

        ROWS = [%w[a Alpha], %w[b Bravo], %w[c Charlie]].freeze

        def render_list(rows = ROWS, **)
          render_inline(Component.new(label: "Steps", **)) do |list|
            rows.each do |key, label|
              list.with_item(key: key, url: "/steps/#{key}", label: label) { "#{label} content" }
            end
          end
          Nokogiri::HTML5.fragment(rendered_content).at_css('[data-slot="reorderable-list"]')
        end

        def moves(root, key)
          root.at_css("#reorderable-list-item-#{key}").css("button").to_h do |button|
            [button["data-move"], button.key?("disabled") ? :off : button["value"]]
          end
        end

        def test_each_row_moves_by_naming_the_record_it_goes_beside
          root = render_list

          assert_equal({ "top" => :off, "up" => :off, "down" => '{"after":"b"}', "bottom" => "last" }, moves(root, "a"))
          assert_equal({ "top" => "first", "up" => '{"before":"a"}', "down" => '{"after":"c"}', "bottom" => "last" },
                       moves(root, "b"))
          assert_equal({ "top" => "first", "up" => '{"before":"b"}', "down" => :off, "bottom" => :off },
                       moves(root, "c"))
        end

        def test_a_button_that_is_off_names_no_other_row
          off = render_list.css("button[disabled]").group_by { |button| button["data-move"] }

          assert_equal %w[top up down bottom], off.keys
          assert_empty off.values_at("up", "down").flatten.pluck("value").compact
        end

        def test_a_page_of_a_longer_list_keeps_top_and_bottom_on_every_row
          root = render_list(paged: true)

          assert_equal({ "top" => "first", "up" => :off, "down" => '{"after":"b"}', "bottom" => "last" },
                       moves(root, "a"))
          assert_equal({ "top" => "first", "up" => '{"before":"b"}', "down" => :off, "bottom" => "last" },
                       moves(root, "c"))
        end

        def test_a_rows_buttons_are_one_form_that_sends_a_patch_with_no_javascript
          form = render_list.at_css("#reorderable-list-item-b form")

          assert_equal %w[reorderable-list-form /steps/b post], [form["data-slot"], form["action"], form["method"]]
          assert_equal "patch", form.at_css('input[name="_method"]')["value"]
          assert(form.css("button").all? { |button| button["type"] == "submit" && button["name"] == "position" })
        end

        def test_the_drag_field_is_off_until_a_drag_sends_through_it
          field = render_list.at_css("#reorderable-list-item-a [data-slot=reorderable-list-field]")

          assert_equal %w[hidden position], [field["type"], field["name"]]
          assert field.key?("disabled")
          assert_nil field["class"], "a hidden field is drawn nowhere and takes no classes"
        end

        def test_param_names_the_field
          root = render_list(param: "slide[position]")

          names = root.css("button, [data-slot=reorderable-list-field]").map { |field| field["name"] }

          assert_equal ["slide[position]"], names.uniq
        end

        def test_each_button_is_named_for_its_row
          names = render_list.css("#reorderable-list-item-b button").map { it["aria-label"] }

          assert_equal ["Move Bravo to the top", "Move Bravo up", "Move Bravo down", "Move Bravo to the bottom"], names
        end

        def test_a_record_key_names_its_id_and_gives_its_row_a_stable_id
          render_inline(Component.new(label: "Slides")) do |list|
            list.with_item(key: Slide.new(41), url: "/slides/41", label: "Intro") { "Intro" }
            list.with_item(key: Slide.new(42), url: "/slides/42", label: "Pricing") { "Pricing" }
          end
          root = Nokogiri::HTML5.fragment(rendered_content)

          rows = root.css("li")

          assert_equal(%w[reorderable-list-item-slide_41 reorderable-list-item-slide_42], rows.map { |row| row["id"] })
          assert_equal(%w[41 42], rows.map { |row| row["data-key"] })
          assert_equal '{"after":"42"}', moves(root, "slide_41")["down"]
        end

        def test_only_rows_live_in_the_list
          root = render_list
          list = root.at_css("ol[data-slot=reorderable-list-items]")

          assert_equal "Steps", list["aria-label"]
          assert_equal %w[reorderable-list-item], list.element_children.map { it["data-slot"] }.uniq
          assert_equal "reorderable-list-status", list.next_element["data-slot"]
          assert_empty root.at_css("[data-slot=reorderable-list-status]").inner_html
        end

        def test_the_grip_is_for_a_pointer_only
          grip = render_list.at_css("[data-slot=reorderable-list-grip]")

          assert_equal "true", grip["aria-hidden"]
          assert_nil grip["tabindex"]
          assert_includes grip["class"], "touch-none"
          assert_includes grip["class"], "[@media(scripting:none)]:hidden"
        end

        def test_the_controller_carries_every_announcement
          root = render_list
          messages = JSON.parse(root["data-poetry--core--reorderable-list-messages-value"])

          assert_equal Component::MESSAGES.map(&:to_s), messages.keys
          assert_equal "{label} moved after {other}.", messages["after"]
          assert_includes root["data-action"], "turbo:submit-end->poetry--core--reorderable-list#submitEnd"
        end

        def test_the_lists_id_comes_from_its_label_unless_one_is_given
          first = render_list["id"]

          assert_match(/\Areorderable-list-\h{12}\z/, first)
          assert_equal first, render_list["id"], "the same list is known as the same across renders"
          assert_equal "slides", render_list(id: "slides")["id"]
        end

        def test_reorderable_false_renders_the_rows_alone
          render_inline(Component.new(label: "Steps", reorderable: false)) do |list|
            list.with_item(key: "a", label: "Alpha") { "Alpha" }
          end
          root = Nokogiri::HTML5.fragment(rendered_content).at_css('[data-slot="reorderable-list"]')

          assert_nil root["data-controller"]
          assert_empty root.css("form, button, [data-slot=reorderable-list-grip], [data-slot=reorderable-list-status]")
          assert_equal "Alpha", root.at_css("[data-slot=reorderable-list-content]").text
        end

        def test_a_row_takes_its_own_classes
          render_inline(Component.new(label: "Steps")) do |list|
            list.with_item(key: "a", url: "/a", label: "Alpha", classes: "bg-muted") { "Alpha" }
          end

          assert_includes page.find("li")[:class], "bg-muted"
        end

        def test_a_row_with_no_classes_of_its_own_wears_the_lists_alone
          classes = render_list.css("li").map { |row| row["class"] }

          assert_equal [Style.new.css(:item)], classes.uniq
        end

        def test_what_a_row_needs
          assert_refused("reorderable_list requires label:") { render_inline(Component.new(label: "")) }
          assert_refused("requires label: (the list's accessible name)") { render_inline(Component.new(label: " ")) }
          assert_refused("requires key:") { render_row(key: "", url: "/a", label: "A") }
          assert_refused("requires label: (the row's name)") { render_row(key: "a", url: "/a", label: " ") }
          assert_refused("requires url:") { render_row(key: "a", label: "A") }
          assert_refused("requires a content block") do
            render_inline(Component.new(label: "S")) { |list| list.with_item(key: "a", url: "/a", label: "A") }
          end
        end

        def render_row(**row)
          render_inline(Component.new(label: "S")) { |list| list.with_item(**row) { "A" } }
        end

        def assert_refused(message, &)
          error = assert_raises(ArgumentError, &)

          assert_includes error.message, message
        end

        def test_the_helper_renders_it
          render_inline(Poetry::Core::Previews::HelperHost.new) if defined?(Poetry::Core::Previews::HelperHost)
          html = vc_test_controller.view_context.poetry_reorderable_list(label: "Steps") do |list|
            list.with_item(key: "a", url: "/a", label: "Alpha") { "Alpha" }
          end

          assert_includes html, 'data-slot="reorderable-list"'
        end
      end
    end
  end
end
