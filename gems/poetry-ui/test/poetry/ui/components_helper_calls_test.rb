# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # Every view helper, called once: each renders an element. A helper that
    # needs options or slots is called as written here, and every other one
    # with a word of content and nothing else. A new helper is called that
    # way too, so one that needs more fails here until it has a call of
    # its own.
    class ComponentsHelperCallsTest < ActiveSupport::TestCase
      STATE = "Poetry::Ui::DataTable::State.from_params({}, sortable: [])"
      CALLS = {
        poetry_accordion: 'poetry_accordion { |accordion| accordion.with_item(value: "a", title: "First") { "x" } }',
        poetry_alert_dialog: 'poetry_alert_dialog { |dialog| dialog.with_title { "Delete?" }; ' \
                             'dialog.with_description { "It cannot be undone." }; dialog.with_action { "Delete" }; ' \
                             'dialog.with_cancel { "Keep" } }',
        poetry_aspect_ratio: 'poetry_aspect_ratio(ratio: "16/9") { "x" }',
        poetry_autocomplete: 'poetry_autocomplete(name: "city")',
        poetry_breadcrumb: 'poetry_breadcrumb { |crumb| crumb.with_item("Home", href: "/") }',
        poetry_carousel: 'poetry_carousel(label: "Featured") { |carousel| carousel.with_item { "x" } }',
        poetry_citation: "poetry_citation(number: 1)",
        poetry_clipboard_text: 'poetry_clipboard_text(value: "x")',
        poetry_code_block: 'poetry_code_block(code: "x")',
        poetry_collapsible: 'poetry_collapsible { |collapsible| collapsible.with_trigger { "Show" }; "x" }',
        poetry_color_scheme_script: "poetry_color_scheme_script",
        poetry_combobox: 'poetry_combobox(name: "x", "aria-label": "X") { |box| box.with_item(value: "a") { "A" } }',
        poetry_command: 'poetry_command("aria-label": "X") { |command| command.with_item(value: "a") { "A" } }',
        poetry_composer: 'poetry_composer(id: "composer", url: "/messages")',
        poetry_composer_action: 'poetry_composer_action(id: "composer")',
        poetry_composer_prompt: 'poetry_composer_prompt(composer: "composer", text: "Summarize")',
        poetry_context_menu: 'poetry_context_menu { |menu| menu.with_trigger(tag: :div) { "x" }; ' \
                             'menu.with_item { "A" } }',
        poetry_data_table: "poetry_data_table(rows: [], state: #{STATE}, path: ->(page) { \"/x\" }) " \
                           '{ |table| table.with_column("Title", key: :title) { |row| row } }',
        poetry_date_field: 'poetry_date_field(name: "on")',
        poetry_date_picker: 'poetry_date_picker(name: "on")',
        poetry_date_time_field: 'poetry_date_time_field(name: "at")',
        poetry_deferred: 'poetry_deferred(src: "/later")',
        poetry_dialog: 'poetry_dialog { |dialog| dialog.with_title { "Sure?" } }',
        poetry_drawer: 'poetry_drawer { |drawer| drawer.with_title { "Move" } }',
        poetry_dropdown_menu: 'poetry_dropdown_menu { |menu| menu.with_trigger { "Open" }; menu.with_item { "A" } }',
        poetry_field: 'poetry_field(id: "email") { "x" }',
        poetry_fieldset: 'poetry_fieldset(legend: "Shipping") { "x" }',
        poetry_hover_card: 'poetry_hover_card { |card| card.with_trigger(href: "/x") { "@x" }; "x" }',
        poetry_icon: "poetry_icon(name: :plus)",
        poetry_id_integrity_script: "poetry_id_integrity_script(force: true)",
        poetry_inbox_link: 'poetry_inbox_link(email: "jane@gmail.com")',
        poetry_input_otp: 'poetry_input_otp(name: "code", length: 6)',
        poetry_link: 'poetry_link(href: "/docs") { "Docs" }',
        poetry_menubar: 'poetry_menubar(label: "App") ' \
                        '{ |bar| bar.with_menu { |menu| menu.with_trigger { "File" }; menu.with_item { "New" } } }',
        poetry_message_scroller: 'poetry_message_scroller(id: "chat") { "x" }',
        poetry_message_scroller_item: 'poetry_message_scroller_item(id: 1) { "x" }',
        poetry_metadata_list: 'poetry_metadata_list { |list| list.with_item(label: "Status") { "Active" } }',
        poetry_meter: 'poetry_meter(value: 62, label: "Storage")',
        poetry_navigation_menu: 'poetry_navigation_menu(label: "Main") { |nav| nav.with_link("Docs", href: "/docs") }',
        poetry_navigation_menu_link: 'poetry_navigation_menu_link(href: "/x") { "x" }',
        poetry_number_field: 'poetry_number_field(name: "n")',
        poetry_optimistic_form: 'poetry_optimistic_form(url: "/x") { "x" }',
        poetry_pagination: 'poetry_pagination(current: 1, total: 3, path: ->(page) { "/p/" + page.to_s })',
        poetry_popover: 'poetry_popover { |popover| popover.with_trigger { "Open" }; "x" }',
        poetry_progress: 'poetry_progress(value: 60, label: "Uploading")',
        poetry_questionnaire: 'poetry_questionnaire(url: "/surveys") { |survey| survey.with_item(name: "mood", ' \
                              'title: "How?") { |item| item.with_choice(value: "good", label: "Good") } }',
        poetry_radio_group: 'poetry_radio_group(name: "plan", label: "Plan") ' \
                            '{ |group| group.with_item(value: "a", label: "A") }',
        poetry_reorderable_list: 'poetry_reorderable_list(label: "Steps") ' \
                                 '{ |list| list.with_item(key: "a", url: "/a", label: "A") { "A" } }',
        poetry_resizable: 'poetry_resizable { |group| group.with_panel { "a" }; group.with_panel { "b" } }',
        poetry_scroll_area: 'poetry_scroll_area(label: "Tags") { "x" }',
        poetry_search_field: 'poetry_search_field(name: "q")',
        poetry_select: 'poetry_select(name: "x", "aria-label": "X") { |select| select.with_item(value: "a") { "A" } }',
        poetry_sensitive_input: 'poetry_sensitive_input(name: "key")',
        poetry_sheet: 'poetry_sheet { |sheet| sheet.with_title { "Edit" } }',
        poetry_sidebar: 'poetry_sidebar { |shell| shell.with_nav { "x" } }',
        poetry_slider: 'poetry_slider(name: "volume", label: "Volume")',
        poetry_sources: 'poetry_sources { |sources| sources.with_source("Guide", href: "https://example.com") }',
        poetry_sparkline: 'poetry_sparkline(values: [1, 2, 3], label: "Trend")',
        poetry_stat: 'poetry_stat(label: "Revenue") { "$1" }',
        poetry_table_resizer: 'poetry_table_resizer(label: "Name")',
        poetry_tabs: 'poetry_tabs(label: "Settings") { |tabs| tabs.with_tab("Account", value: "account") { "x" } }',
        poetry_tag_group: 'poetry_tag_group(label: "Recipients")',
        poetry_time_field: 'poetry_time_field(name: "at")',
        poetry_timeline: 'poetry_timeline { |timeline| timeline.with_item(title: "Placed") }',
        poetry_toast: 'poetry_toast { |toast| toast.with_title { "Saved" } }',
        poetry_toast_trigger: 'poetry_toast_trigger(template: "copied") { "Copy" }',
        poetry_toggle_group: 'poetry_toggle_group(label: "Align") ' \
                             '{ |group| group.with_item(value: "left", label: "Left") { "L" } }',
        poetry_toolbar: 'poetry_toolbar(label: "Actions") { |toolbar| toolbar.with_button { "Archive" } }',
        poetry_tooltip: 'poetry_tooltip { |tooltip| tooltip.with_trigger { "Print" }; "x" }',
        poetry_trace: 'poetry_trace { |trace| trace.with_step("Ran the tests") }',
        poetry_tree: 'poetry_tree(label: "Files") { |tree| tree.with_item(text: "docs", value: "docs") }',
        poetry_webmcp_form: 'poetry_webmcp_form(url: "/x", tool: { name: "find", description: "Find." }) { "x" }'
      }.freeze
      # The two that read an attachment, which ComponentsHelperTest gives them.
      ELSEWHERE = %i[poetry_attachment_for poetry_attachments_for].freeze

      def test_every_helper_renders_an_element
        helpers = ComponentsHelper.public_instance_methods(false).grep(/\Apoetry_/).sort - ELSEWHERE
        failed = helpers.filter_map { |name| failure_of(name) }

        assert_empty failed
        assert_empty CALLS.keys - helpers, "a call written for a helper that is gone"
      end

      private

      # What is wrong with what the helper renders, when anything is.
      def failure_of(name)
        call = CALLS.fetch(name) { %(#{name} { "x" }) }
        html = ApplicationController.renderer.render(inline: "<%= #{call} %>", layout: false)
        "#{name} rendered no element" unless html.match?(/<[a-z]/)
      rescue StandardError => e
        "#{name}: #{e.message[0, 160]}"
      end
    end
  end
end
