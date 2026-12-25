# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The helpers that are written out by hand: the parts of a sidebar, an
    # input group, a button group, a native select and a chat, and the two
    # forms. Each is called as a view calls it and read as markup: its own
    # classes and wiring, then what a caller adds to them.
    class ComponentsHelperPartsTest < ActiveSupport::TestCase
      SIDEBAR = Poetry::Ui::Sidebar::Style
      GROUP = Poetry::Ui::InputGroup::Style
      TOGGLE = "click->poetry--core--sidebar#toggle"

      # -- parts that are one element ------------------------------------------

      def test_each_part_is_its_element_with_its_slot_and_its_own_classes_then_the_callers
        assert_part :poetry_sidebar_group_label, "div", "sidebar-group-label", SIDEBAR.css(:group_label)
        assert_part :poetry_sidebar_menu_badge, "div", "sidebar-menu-badge", SIDEBAR.css(:menu_badge)
        assert_part :poetry_sidebar_group_action, "button", "sidebar-group-action", SIDEBAR.css(:group_action_button)
        assert_part :poetry_sidebar_menu_action, "button", "sidebar-menu-action", SIDEBAR.css(:menu_action)
        assert_part :poetry_button_group_text, "div", "button-group-text", ButtonGroup::Style.css(:text)
        assert_part :poetry_native_select_option, "option", "native-select-option", NativeSelect::Style.css(:option)
        assert_part :poetry_native_select_optgroup, "optgroup", "native-select-optgroup",
                    NativeSelect::Style.css(:optgroup)
        assert_part :poetry_input_group_text, "span", nil, GROUP.css(:text)
        assert_part :poetry_bubble_group, "div", "bubble-group", Bubble::Style.css(:group)
        assert_part :poetry_message_group, "div", "message-group", Message::Style.css(:group)
        assert_part :poetry_attachment_group, "div", "attachment-group", Attachment::Style.css(:group)
      end

      def test_a_part_keeps_the_callers_data_beside_its_own
        %i[poetry_sidebar_menu_badge poetry_sidebar_group_action poetry_sidebar_menu_action poetry_button_group_text
           poetry_native_select_option poetry_native_select_optgroup poetry_checkbox_group].each do |name|
          part = node(view.public_send(name, data: { kind: "mine" }))

          assert_equal "mine", part["data-kind"], name.to_s
          refute_nil part["data-slot"], name.to_s
        end
      end

      def test_a_kbd_group_wraps_its_keys
        bare = node(view.poetry_kbd_group { view.tag.kbd("K") })
        dressed = node(view.poetry_kbd_group(class: "mine", id: "own") { "K" })

        assert_equal ["kbd", "kbd-group", "cn-kbd-group inline-flex items-center", "<kbd>K</kbd>"],
                     [bare.name, bare["data-slot"], bare["class"], bare.inner_html]
        assert_equal ["cn-kbd-group inline-flex items-center mine", "own"], [dressed["class"], dressed["id"]]
      end

      # -- parts that render a component ------------------------------------------------

      def test_a_part_that_is_a_component_carries_the_parts_classes_and_slot_and_the_callers_class
        parts = {
          poetry_item_separator: ["item-separator", Item::Style.css(:separator)],
          poetry_sidebar_separator: ["sidebar-separator", SIDEBAR.css(:separator)],
          poetry_sidebar_input: ["sidebar-input", SIDEBAR.css(:input_control)],
          poetry_button_group_separator: ["button-group-separator", ButtonGroup::Style.css(:separator)],
          poetry_input_group_input: ["input-group-control", GROUP.css(:control_input)],
          poetry_input_group_textarea: ["input-group-control", GROUP.css(:control_textarea)]
        }
        parts.each do |name, (slot, classes)|
          part = node(view.public_send(name, class: "mine"))

          assert_equal slot, part["data-slot"], name.to_s
          assert_empty (classes.split + ["mine"]) - part["class"].split, name.to_s
        end
        assert_equal "vertical", node(view.poetry_button_group_separator)["data-orientation"]
      end

      # -- sidebar -------------------------------------------------------------------------

      def test_the_sidebar_trigger_toggles_and_keeps_the_callers_action_beside_its_own
        bare = node(view.poetry_sidebar_trigger)
        dressed = node(view.poetry_sidebar_trigger(data: { action: "click->mine#go", slot: "mine", kind: "x" }))

        assert_equal ["sidebar-trigger", TOGGLE, "Toggle Sidebar"],
                     [bare["data-slot"], bare["data-action"], bare["aria-label"]]
        assert bare.at_css("svg"), "the panel icon"
        assert_equal ["mine", "#{TOGGLE} click->mine#go", "x"],
                     [dressed["data-slot"], dressed["data-action"], dressed["data-kind"]]
      end

      def test_the_sidebar_rail_is_an_empty_button_out_of_the_tab_order
        bare = node(view.poetry_sidebar_rail)
        dressed = node(view.poetry_sidebar_rail(class: "mine", data: { kind: "x" }))

        assert_equal ["button", "button", "-1", "Toggle Sidebar", "sidebar-rail", TOGGLE, ""],
                     [bare.name, bare["type"], bare["tabindex"], bare["aria-label"], bare["data-slot"],
                      bare["data-action"], bare.inner_html]
        assert_equal [SIDEBAR.css(:rail), "Toggle Sidebar"], [bare["class"], bare["title"]]
        assert_equal ["#{SIDEBAR.css(:rail)} mine", "x", TOGGLE],
                     [dressed["class"], dressed["data-kind"], dressed["data-action"]]
      end

      def test_a_table_resizer_is_an_empty_separator_with_its_columns_name_bounds_and_wiring
        table = Poetry::Ui::Table::Component
        bare = node(view.poetry_table_resizer(label: "Name"))
        bounded = node(view.poetry_table_resizer(label: "Total", column: :total, min_size: 120, max_size: 480))

        assert_equal ["div", ""], [bare.name, bare.inner_html]
        assert_equal table.resizer_attributes(label: "Name").transform_values(&:to_s), bare.to_h
        assert_equal table.resizer_attributes(label: "Total", column: :total, min_size: 120, max_size: 480)
                          .transform_values(&:to_s), bounded.to_h
        assert_equal ["Resize Total", "total", "120", "480"],
                     bounded.to_h.values_at("aria-label", "data-column", "data-min-size", "data-max-size")
      end

      def test_a_table_resizer_keeps_the_callers_class_id_and_data_beside_its_own
        own = Poetry::Ui::Table::Style.css(:resizer).split
        dressed = node(view.poetry_table_resizer(label: "Name", class: "w-3", id: "own", data: { kind: "x" }))

        assert_equal (own - %w[w-2]) + %w[w-3], dressed["class"].split, "the caller's width takes the place of its own"
        assert_equal %w[own x table-resizer separator], dressed.to_h.values_at("id", "data-kind", "data-slot", "role")
        assert_includes dressed["data-action"], "poetry--core--table-resize#keydown"
      end

      def test_a_menu_button_is_a_button_or_with_an_href_a_link
        button = node(view.poetry_sidebar_menu_button { "Inbox" })
        link = node(view.poetry_sidebar_menu_button(href: "/inbox", size: :lg, variant: :outline, class: "mine",
                                                    data: { kind: "x" }) { "All mail" })
        classes = "#{SIDEBAR.css(:menu_button)} #{SIDEBAR.menu_button_size(:default)} " \
                  "cn-sidebar-menu-button-variant-default"

        assert_equal ["button", "button", nil, classes, "Inbox"],
                     [button.name, button["type"], button["href"], button["class"], button.inner_html]
        assert_equal %w[sidebar-menu-button default default],
                     [button["data-slot"], button["data-size"], button["data-variant"]]
        assert_equal ["a", "/inbox", nil, "lg", "outline", "x", "All mail"],
                     [link.name, link["href"], link["type"], link["data-size"], link["data-variant"],
                      link["data-kind"], link.inner_html]
        assert_equal "#{SIDEBAR.css(:menu_button)} #{SIDEBAR.menu_button_size(:lg)} " \
                     "cn-sidebar-menu-button-variant-outline mine", link["class"]
      end

      def test_an_active_menu_button_says_so_and_a_link_is_the_current_page
        rows = [view.poetry_sidebar_menu_button, view.poetry_sidebar_menu_button(active: true),
                view.poetry_sidebar_menu_button(href: "/a"), view.poetry_sidebar_menu_button(href: "/a", active: true)]

        assert_equal([[false, nil], [true, nil], [false, nil], [true, "page"]],
                     rows.map { |row| [node(row).key?("data-active"), node(row)["aria-current"]] })
        assert_equal "", node(rows[1])["data-active"]
      end

      def test_a_menu_button_takes_one_of_two_variants
        error = assert_raises(ArgumentError) { view.poetry_sidebar_menu_button(variant: :ghost) }

        assert_equal "sidebar menu button variant: must be :default or :outline", error.message
        assert_equal "outline", node(view.poetry_sidebar_menu_button(variant: "outline"))["data-variant"]
      end

      def test_a_menu_sub_button_is_a_button_or_with_an_href_a_link
        button = node(view.poetry_sidebar_menu_sub_button { "Drafts" })
        link = node(view.poetry_sidebar_menu_sub_button(href: "/drafts", active: true, class: "mine",
                                                        data: { kind: "x" }))
        idle = node(view.poetry_sidebar_menu_sub_button(href: "/sent"))

        assert_equal ["button", "button", SIDEBAR.css(:menu_sub_button), "sidebar-menu-sub-button", false, "Drafts"],
                     [button.name, button["type"], button["class"], button["data-slot"], button.key?("data-active"),
                      button.inner_html]
        assert_equal ["a", "/drafts", nil, "#{SIDEBAR.css(:menu_sub_button)} mine", "", "page", "x", ""],
                     [link.name, link["href"], link["type"], link["class"], link["data-active"], link["aria-current"],
                      link["data-kind"], link.inner_html]
        assert_equal [false, nil], [idle.key?("data-active"), idle["aria-current"]]
        assert_nil node(view.poetry_sidebar_menu_sub_button(active: true))["aria-current"], "a button is no page"
      end

      def test_the_group_and_menu_actions_are_named_buttons
        group = node(view.poetry_sidebar_group_action(label: "Add project") { "+" })
        menu = node(view.poetry_sidebar_menu_action(label: "More", show_on_hover: true))

        assert_equal ["button", "Add project", "group-action", "+"],
                     [group["type"], group["aria-label"], group["data-sidebar"], group.inner_html]
        assert_equal %w[button More menu-action], [menu["type"], menu["aria-label"], menu["data-sidebar"]]
        assert_equal "#{SIDEBAR.css(:menu_action)} #{SIDEBAR.css(:menu_action_hover)}", menu["class"]
        assert_equal "menu-badge", node(view.poetry_sidebar_menu_badge)["data-sidebar"]
      end

      def test_a_menu_skeleton_is_a_bar_of_text_as_wide_as_asked_with_an_icon_when_asked
        bare = node(view.poetry_sidebar_menu_skeleton)
        dressed = node(view.poetry_sidebar_menu_skeleton(icon: true, text_width: "40%", class: "mine", id: "own",
                                                         data: { kind: "x" }))

        assert_equal ["sidebar-menu-skeleton", SIDEBAR.css(:menu_skeleton)], [bare["data-slot"], bare["class"]]
        assert_equal(%w[sidebar-menu-skeleton-text], bare.element_children.map { |child| child["data-slot"] })
        assert_equal "--skeleton-width: 70%", bare.element_children.first["style"]
        assert_equal(%w[sidebar-menu-skeleton-icon sidebar-menu-skeleton-text],
                     dressed.element_children.map { |child| child["data-slot"] })
        assert_equal ["#{SIDEBAR.css(:menu_skeleton)} mine", "own", "x", "sidebar-menu-skeleton"],
                     [dressed["class"], dressed["id"], dressed["data-kind"], dressed["data-slot"]]
        assert_equal "--skeleton-width: 40%", dressed.element_children.last["style"]
      end

      # -- navigation menu --------------------------------------------------------------------

      def test_a_navigation_menu_link_marks_itself_active_only_when_it_is
        idle = node(view.poetry_navigation_menu_link(href: "/docs") { "Docs" })
        active = node(view.poetry_navigation_menu_link(href: "/docs", active: true, class: "mine", data: { kind: "x" }))

        assert_equal ["a", "/docs", NavigationMenu::Style.css(:link), "navigation-menu-link", false, "Docs"],
                     [idle.name, idle["href"], idle["class"], idle["data-slot"], idle.key?("data-active"),
                      idle.inner_html]
        assert_equal ["#{NavigationMenu::Style.css(:link)} mine", "true", "x", ""],
                     [active["class"], active["data-active"], active["data-kind"], active.inner_html]
      end

      # -- input group ---------------------------------------------------------------------------

      def test_an_addon_sits_on_one_of_four_sides
        start = node(view.poetry_input_group_addon { "@" })
        ending = node(view.poetry_input_group_addon(align: "inline-end", class: "mine", data: { kind: "x" }))
        error = assert_raises(ArgumentError) { view.poetry_input_group_addon(align: :middle) }

        assert_equal ["div", "group", "input-group-addon", "inline-start", "@"],
                     [start.name, start["role"], start["data-slot"], start["data-align"], start.inner_html]
        assert_equal "#{GROUP.css(:addon)} #{GROUP.css(:addon_inline_start)}", start["class"]
        assert_equal ["#{GROUP.css(:addon)} #{GROUP.css(:addon_inline_end)} mine", "inline-end", "x", ""],
                     [ending["class"], ending["data-align"], ending["data-kind"], ending.inner_html]
        assert_equal "InputGroup addon align: must be one of [:\"inline-start\", :\"inline-end\", :\"block-start\", " \
                     ":\"block-end\"]", error.message
      end

      def test_an_input_group_button_is_a_small_ghost_button_and_an_icon_sized_one_needs_a_name
        text = node(view.poetry_input_group_button(class: "mine") { "Go" })
        icon = node(view.poetry_input_group_button(size: "icon-xs", label: "Search") { "S" })
        sizes = assert_raises(ArgumentError) { view.poetry_input_group_button(size: :lg) { "Go" } }
        nameless = assert_raises(ArgumentError) { view.poetry_input_group_button(size: :"icon-sm", label: " ") { "S" } }

        assert_equal %w[ghost xs], [text["data-variant"], text["data-size"]]
        assert_empty (GROUP.css(:button).split + GROUP.css(:button_xs).split + ["mine"]) - text["class"].split
        assert_equal %w[icon-xs Search], [icon["data-size"], icon["aria-label"]]
        assert_empty GROUP.css(:button_icon_xs).split - icon["class"].split
        assert_equal "InputGroup button size: must be one of [:xs, :sm, :\"icon-xs\", :\"icon-sm\"]", sizes.message
        assert_equal "icon-sized InputGroup button requires label: (the accessible name)", nameless.message
      end

      # -- checkbox group --------------------------------------------------------------------------

      def test_the_checkbox_groups_boxes_are_its_targets_and_keep_the_callers_data
        group = node(view.poetry_checkbox_group(class: "mine") { "boxes" })
        all = node(view.poetry_checkbox_group_all(data: { kind: "x" }))
        item = node(view.poetry_checkbox_group_item(data: { kind: "y" }))

        assert_equal ["group", "mine", "poetry--core--checkbox-group", "boxes"],
                     [group["role"], group["class"], group["data-controller"], group.inner_html]
        assert_equal "poetry:checkbox:change->poetry--core--checkbox-group#changed", group["data-action"]
        assert_equal "", node(view.poetry_checkbox_group).inner_html
        assert_equal %w[all x], [all["data-poetry--core--checkbox-group-target"], all["data-kind"]]
        assert_equal %w[item y], [item["data-poetry--core--checkbox-group-target"], item["data-kind"]]
      end

      # An invalid group's boxes are each announced invalid, the parent with
      # them; the group's own element takes no invalid attribute (a group
      # role carries none) and keeps no invalid: as an HTML attribute.
      # A box's own aria of other kinds does not stand for its invalid state.
      def test_an_invalid_groups_boxes_each_say_invalid
        group = node(view.poetry_checkbox_group(invalid: true) do
          view.poetry_checkbox_group_all(id: "all") + view.poetry_checkbox_group_item(id: "one", name: "ids[]") +
            view.poetry_checkbox_group_item(id: "two", aria: { describedby: "two-hint" })
        end)

        assert_equal(%w[true true true], group.css('[role="checkbox"]').map { |box| box["aria-invalid"] })
        assert_equal "two-hint", group.at_css("#two")["aria-describedby"]
        assert_equal [nil, nil], group.to_h.values_at("aria-invalid", "invalid")
      end

      def test_a_valid_group_and_a_box_outside_any_group_say_nothing_of_invalid
        valid = node(view.poetry_checkbox_group { view.poetry_checkbox_group_item(id: "one") })
        alone = node(view.poetry_checkbox_group_item(id: "two"))

        assert_nil valid.at_css('[role="checkbox"]')["aria-invalid"]
        assert_nil alone["aria-invalid"]
      end

      # A box that says its own invalid state keeps it, in either spelling
      # and with either kind of key, and a group's state ends with its
      # block: an inner valid group and the boxes after the invalid one are
      # not marked.
      def test_a_boxs_own_word_wins_and_the_groups_state_ends_with_its_block
        own = node(view.poetry_checkbox_group(invalid: true) do
          view.poetry_checkbox_group_item(id: "a", "aria-invalid": "false") +
            view.poetry_checkbox_group_item(id: "b", aria: { invalid: "false" }) +
            view.poetry_checkbox_group_item("aria-invalid" => "false", id: "c") +
            view.poetry_checkbox_group_item(id: "d", aria: { "invalid" => "false" })
        end)
        nested = node(view.poetry_checkbox_group(invalid: true) do
          view.poetry_checkbox_group { view.poetry_checkbox_group_item(id: "inner") } +
            view.poetry_checkbox_group_item(id: "outer")
        end)
        after = node(view.poetry_checkbox_group_item(id: "later"))

        assert_equal(%w[false false false false], own.css('[role="checkbox"]').map { |box| box["aria-invalid"] })
        assert_equal [nil, "true"], [nested.at_css("#inner")["aria-invalid"], nested.at_css("#outer")["aria-invalid"]]
        assert_nil after["aria-invalid"]
      end

      # -- message scroller and tooltip provider -----------------------------------------------------

      def test_a_message_scroller_item_carries_the_messages_id_whatever_the_caller_spells
        plain = node(view.poetry_message_scroller_item(id: 7) { "Hello" })
        dressed = node(view.poetry_message_scroller_item(id: 7, dom_id: "message_7", anchor: true, streaming: true,
                                                         class: "mine", data: { kind: "x", message_id: 1 },
                                                         "data-message-id": "spoofed"))
        spelled = node(view.poetry_message_scroller_item(id: 7, "data-message-id" => "spoofed",
                                                         data: { "message-id" => 2 }))

        assert_equal "7", spelled["data-message-id"], "as a string, and under data: with a dash"

        assert_equal ["message-scroller-item", "7", MessageScroller::Style.css(:item), nil, "Hello"],
                     [plain["data-slot"], plain["data-message-id"], plain["class"], plain["id"], plain.inner_html]
        assert_equal [false, false, nil],
                     [plain.key?("data-scroll-anchor"), plain.key?("data-streaming"), plain["aria-live"]]
        assert_equal ["message_7", "7", "#{MessageScroller::Style.css(:item)} mine", "x", "true", "", "off"],
                     [dressed["id"], dressed["data-message-id"], dressed["class"], dressed["data-kind"],
                      dressed["data-scroll-anchor"], dressed["data-streaming"], dressed["aria-live"]]
      end

      def test_the_tooltip_provider_keeps_the_callers_data_beside_its_delays
        provider = node(view.poetry_tooltip_provider(data: { kind: "x" }) { "page" })

        assert_equal %w[tooltip-provider 0 300 false x page],
                     [provider["data-slot"], provider["data-delay-duration"], provider["data-skip-delay-duration"],
                      provider["data-disable-hoverable-content"], provider["data-kind"], provider.inner_html]
      end

      # -- the two forms --------------------------------------------------------------------------------

      APPLY = "turbo:submit-start->poetry--core--optimistic-form#apply " \
              "turbo:submit-end->poetry--core--optimistic-form#reconcile"

      def test_the_optimistic_form_adds_its_controller_and_actions_to_the_callers
        given = { controller: "mine", action: "click->mine#go", kind: "x" }
        bare = node(render('<%= poetry_optimistic_form(url: "/x") { "" } %>'))
        dressed = node(render('<%= poetry_optimistic_form(url: "/x", data: given) { "" } %>', given: given))

        assert_equal ["poetry--core--optimistic-form", APPLY], [bare["data-controller"], bare["data-action"]]
        assert_equal ["mine poetry--core--optimistic-form", "click->mine#go #{APPLY}", "x"],
                     [dressed["data-controller"], dressed["data-action"], dressed["data-kind"]]
        assert_equal({ controller: "mine", action: "click->mine#go", kind: "x" }, given, "the caller's hash is its own")
      end

      # The field is written only for a name with a value: no name, no
      # value and a value of nil each leave it out.
      def test_the_optimistic_form_writes_no_hidden_field_for_half_a_pair
        ["attribute_name: :favorite", "attribute_name: :favorite, value: nil", "value: true"].each do |given|
          form = node(render(%(<%= poetry_optimistic_form(url: "/x", #{given}) { "" } %>)))

          assert_empty form.css('input[type="hidden"]:not([name="utf8"]):not([name="authenticity_token"])'), given
        end
      end

      def test_the_webmcp_form_adds_its_attributes_and_controller_to_the_callers
        tool = { name: "find", description: "Find." }
        given = { controller: "mine", kind: "x" }
        bare = node(render('<%= poetry_webmcp_form(url: "/x", tool: tool) { "" } %>', tool: tool))
        dressed = node(render('<%= poetry_webmcp_form(url: "/x", tool: tool, html: { class: "wide" }, data: given) ' \
                              '{ "" } %>', tool: tool, given: given))

        assert_equal ["find", Webmcp::FORM_CONTROLLER], [bare["toolname"], bare["data-controller"]]
        assert_equal ["wide", "find", "mine #{Webmcp::FORM_CONTROLLER}", "x"],
                     [dressed["class"], dressed["toolname"], dressed["data-controller"], dressed["data-kind"]]
        assert_equal({ controller: "mine", kind: "x" }, given, "the caller's hash is its own")
      end

      def test_the_webmcp_form_builds_with_poetrys_builder_and_says_what_the_agent_did
        form = node(render('<%= poetry_webmcp_form(url: "/x", tool: tool) { |form| form.field(:email) } %>',
                           tool: { name: "find", description: "Find." }))
        said = Webmcp.form_messages.transform_keys { |key| "data-#{key.to_s.dasherize}" }

        assert form.at_css('[data-slot="field"] input[name="email"]'), "a field, not a bare input"
        assert_equal said, form.to_h.slice(*said.keys)
        assert_equal 2, said.size
      end

      # -- the two scripts -----------------------------------------------------------------------------------

      def test_the_id_check_is_written_in_development_or_when_forced_and_the_scripts_carry_the_pages_nonce
        forced = node(render("<%= poetry_id_integrity_script(force: true) %>"))
        in_development = in_environment("development") { render("<%= poetry_id_integrity_script %>") }

        assert_equal "", render("<%= poetry_id_integrity_script %>").strip, "the tests are not development"
        assert_equal %w[script module n0nce], [forced.name, forced["type"], forced["nonce"]]
        assert_includes forced.text, "installPoetryIdIntegrityCheck()"
        assert_includes in_development, "installPoetryIdIntegrityCheck()"
        assert_equal "n0nce", node(render("<%= poetry_color_scheme_script %>"))["nonce"]
      end

      # -- attachments -----------------------------------------------------------------------------------------

      Blob = Struct.new(:id, :filename, :content_type, :byte_size, :metadata, :shown, keyword_init: true) do
        def representation(variant) = "/shown/#{variant}/#{filename}"
        def representable? = shown
      end

      def test_no_attachment_is_no_markup_and_a_chips_id_is_the_callers_before_its_own
        blob = Blob.new(id: 3, filename: "a.txt", content_type: "text/plain", byte_size: 1)
        nameless = Blob.new(filename: "b.txt", content_type: "text/plain", byte_size: 1)
        nothing = view.poetry_attachment_for(nil)

        assert_equal ["", true], [nothing, nothing.html_safe?]
        assert_equal "poetry_blob_3", node(view.poetry_attachment_for(blob))["id"]
        assert_equal "own", node(view.poetry_attachment_for(blob, id: "own"))["id"]
        refute node(view.poetry_attachment_for(nameless)).key?("id")
      end

      def test_an_image_that_is_ready_is_shown_and_anything_else_is_an_icon
        image = Blob.new(id: 1, filename: "a.png", content_type: "image/png", byte_size: 1, shown: true,
                         metadata: { "width" => 10 })
        shown = node(view.poetry_attachment_for(image, variant: :thumb)).at_css("[data-slot=attachment-media]")
        plain = node(view.poetry_attachment_for(image)).at_css("[data-slot=attachment-media]")

        assert_equal ["/shown/thumb/a.png", ""], [shown.at_css("img")["src"], shown.at_css("img")["alt"]]
        assert_equal [nil, "svg"], [plain.at_css("img"), plain.at_css("svg")&.name], "no variant asked for: an icon"
      end

      def test_a_chip_links_to_its_file_only_when_asked_and_only_where_the_app_serves_blobs
        blob = Blob.new(id: 8, filename: "deck.pdf", content_type: "application/pdf", byte_size: 1)
        serving = ApplicationController.new.view_context
        def serving.rails_blob_path(blob, disposition:) = "/blobs/#{blob.id}?disposition=#{disposition}"

        assert_nil node(serving.poetry_attachment_for(blob)).at_css("[data-slot=attachment-trigger]"), "not asked"
        assert_nil node(view.poetry_attachment_for(blob, download: true)).at_css("[data-slot=attachment-trigger]"),
                   "asked, in an app that serves no blobs"
      end

      private

      # What a template renders in a request that carries a nonce.
      def render(erb, **locals)
        env = { "action_dispatch.content_security_policy_nonce_generator" => ->(_request) { "n0nce" } }
        ApplicationController.renderer.new(env).render(inline: erb, locals: locals, layout: false)
      end

      # Runs the block with Rails in another environment.
      def in_environment(name)
        was = Rails.env
        Rails.env = name
        yield
      ensure
        Rails.env = was
      end

      # A view to call the helpers on.
      def view
        @view ||= ApplicationController.new.view_context
      end

      # The one element some markup is.
      def node(html)
        Nokogiri::HTML5.fragment(html.to_s).element_children.first
      end

      # Asserts a part with no caller's word: its tag, slot, own classes
      # alone and nothing inside. Then the same part with a class, an id and
      # a block of the caller's.
      def assert_part(name, tag, slot, classes)
        bare = node(view.public_send(name))
        dressed = node(view.public_send(name, class: "mine", id: "own") { view.tag.b("in") })

        assert_equal [tag, slot, classes, ""], [bare.name, bare["data-slot"], bare["class"], bare.inner_html], name.to_s
        assert_equal ["#{classes} mine", "own", "<b>in</b>"], [dressed["class"], dressed["id"], dressed.inner_html],
                     name.to_s
      end
    end
  end
end
