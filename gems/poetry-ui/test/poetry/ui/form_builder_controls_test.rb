# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The builder's controls one by one, where FormsTest leaves a choice
    # open: what a bare value, a blank, a label, a block or an option given
    # as nil makes of each.
    class FormBuilderControlsTest < ActiveSupport::TestCase
      class Record
        include ActiveModel::Model

        attr_accessor :name, :plan, :volume, :span, :avatar, :region, :password, :query, :api_key, :city, :country,
                      :topics, :roles, :answers, :due_on, :starts_on, :stay, :quantity, :token, :company_id

        def self.model_name = ActiveModel::Name.new(self, nil, "Record")
      end

      Company = Struct.new(:id, :name)

      def test_the_registry_section_lists_the_rules_the_methods_and_every_input_type_by_name
        section = FormBuilder.registry_section

        assert_equal FormBuilder::AGENT_RULES, section["rules"]
        assert_equal FormBuilder::METHOD_SUMMARIES, section["methods"]
        assert_equal %w[string search password text number date time file sensitive select combobox radio_group
                        autocomplete tag_group date_picker calendar slider otp native_select datetime email url tel
                        boolean switch enum], section["input_types"]
      end

      def test_a_radio_group_of_bare_values_labels_each_with_its_humanized_text
        doc = form("<%= form.radio_group(:plan, %w[monthly yearly_plan]) %>")

        assert_equal(%w[monthly yearly_plan], doc.css('input[type="radio"]').map { |input| input["value"] })
        assert_equal ["Monthly", "Yearly plan"], texts(doc, 'label[for^="record_plan-"]')
      end

      # An attribute with errors makes the radiogroup itself invalid, and
      # each of its radios: the group is announced invalid on entry.
      def test_an_invalid_radio_groups_root_is_described_by_the_error_and_says_invalid
        record = Record.new
        record.errors.add(:plan, "is gone")
        doc = form("<%= form.radio_group(:plan, %w[monthly yearly]) %>", model: record)
        root = doc.at_css('[data-slot="radio-group"]')

        assert_equal %w[record_plan-error true], [root["aria-describedby"], root["aria-invalid"]]
        assert_equal(%w[true true], doc.css('[data-slot="radio-group-item"]').map { |item| item["aria-invalid"] })
      end

      def test_a_disabled_radio_group_is_disabled_as_a_group_and_a_valid_one_says_nothing
        disabled = form("<%= form.radio_group(:plan, %w[monthly yearly], disabled: true) %>")
        plain = form("<%= form.radio_group(:plan, %w[monthly yearly]) %>")
        said = [disabled, plain].map do |doc|
          doc.at_css('[role="radiogroup"]').to_h.values_at("aria-disabled", "aria-invalid")
        end

        assert_equal [["true", nil], [nil, nil]], said
      end

      # A block gives each radio what a pair cannot say, and needs no
      # collection: here a description under each label, and one radio
      # disabled.
      def test_a_radio_groups_block_gives_each_radio_its_description_with_no_collection
        doc = form(<<~ERB, model: Record.new(plan: "monthly"))
          <%= form.radio_group(:plan) do |group| %>
            <% group.with_item(value: "monthly", label: "Monthly", description: "Billed every month") %>
            <% group.with_item(value: "yearly", label: "Yearly", description: "Billed once a year", disabled: true) %>
          <% end %>
        ERB
        said = doc.css('[data-slot="radio-group-item"]').map do |item|
          [item["data-value"], item["aria-checked"], item.key?("disabled"),
           doc.at_css("[id='#{item["aria-describedby"]}']").text]
        end

        assert_equal [["monthly", "true", false, "Billed every month"],
                      ["yearly", "false", true, "Billed once a year"]], said
        assert_equal %w[Monthly Yearly], texts(doc, 'label[for^="record_plan-"]')
        assert_equal(%w[record[plan] record[plan]], doc.css('input[type="radio"]').map { |input| input["name"] })
      end

      def test_a_radio_groups_block_adds_its_radios_after_the_collections
        doc = form(<<~ERB)
          <%= form.radio_group(:plan, [%w[monthly Monthly], %w[yearly Yearly]]) do |group| %>
            <% group.with_item(value: "lifetime", label: "Lifetime", description: "Billed once") %>
          <% end %>
        ERB

        assert_equal(%w[monthly yearly lifetime], doc.css('input[type="radio"]').map { |input| input["value"] })
        assert_equal ["Billed once"], texts(doc, '[data-slot="radio-group-item-description"]')
      end

      # A collection alone renders what it always did: the bytes of the
      # same radios given one by one, each row the dot and its label and
      # nothing of a description.
      def test_a_radio_group_of_pairs_alone_renders_as_the_same_radios_given_one_by_one
        record = Record.new(plan: "yearly")
        pairs = form("<%= form.radio_group(:plan, [%w[monthly Monthly], %w[yearly Yearly]]) %>", model: record)
        one_by_one = form(<<~ERB.delete("\n"), model: record)
          <%= form.radio_group(:plan) { |group| group.with_item(value: "monthly", label: "Monthly");
           group.with_item(value: "yearly", label: "Yearly") } %>
        ERB
        rows = pairs.at_css('[data-slot="radio-group"]').element_children

        assert_equal pairs.to_html, one_by_one.to_html
        assert_equal([%w[button input label]] * 2, rows.map { |row| row.element_children.map(&:name) })
        assert_empty pairs.css('[data-slot="radio-group-item-description"], [role="radio"][aria-describedby]')
      end

      def test_a_radio_group_given_no_collection_and_no_block_is_refused_as_an_empty_group
        error = assert_raises(ActionView::Template::Error) { form("<%= form.radio_group(:plan) %>") }

        assert_includes error.message, "at least one with_item"
      end

      # -- slider ------------------------------------------------------------

      def test_a_sliders_one_label_names_the_field_and_the_thumb
        doc = form('<%= form.slider(:volume, label: "Loudness") %>', model: Record.new(volume: 30))
        label = doc.at_css('label[data-slot="field-label"]')

        assert_equal "Loudness", label.text.strip
        assert_nil label["for"], "a slider is a group: a for= on its label would point at a div"
        assert_equal "Loudness", doc.at_css('[data-slot="slider-thumb"]')["aria-label"]
        assert_nil doc.at_css('[data-slot="slider"]')["aria-labelledby"], "the thumb carries the name, not the root"
      end

      def test_a_range_sliders_two_labels_name_its_thumbs_and_the_field_keeps_the_models_label
        doc = form('<%= form.slider(:span, range: true, label: ["Low", "High"]) %>', model: Record.new(span: [2, 8]))

        assert_equal ["Span"], texts(doc, 'label[data-slot="field-label"]')
        assert_equal(%w[Low High], doc.css('[data-slot="slider-thumb"]').map { |thumb| thumb["aria-label"] })
      end

      def test_a_range_slider_with_one_name_for_two_thumbs_is_refused
        ["", ', label: "Price"', ', aria_label: "Price"'].each do |given|
          error = assert_raises(ActionView::Template::Error) { form("<%= form.slider(:span, range: true#{given}) %>") }

          assert_match(/one distinct name per thumb/, error.message)
        end
      end

      def test_a_range_slider_with_no_value_and_no_bounds_spans_zero_to_a_hundred
        doc = form('<%= form.slider(:span, range: true, label: ["Low", "High"]) %>')

        assert_equal(%w[0 100], doc.css('[data-slot="slider-thumb"]').map { |thumb| thumb["aria-valuenow"] })
      end

      def test_aria_label_names_a_sliders_thumb_and_leaves_the_field_its_label
        html = form('<%= form.slider(:volume, aria_label: "Level") %>')

        assert_equal "Level", html.at_css('[data-slot="slider-thumb"]')["aria-label"]
        assert_equal ["Volume"], texts(html, 'label[data-slot="field-label"]')
        refute_includes html.to_html, "aria_label"
      end

      # The field's invalid state is not written on the slider's root: it is
      # a plain div, which takes no such state. Each thumb, the element with
      # the slider role, says it is invalid and is described by the error.
      def test_an_invalid_sliders_thumbs_say_so_and_its_root_does_not
        record = Record.new(volume: 30)
        record.errors.add(:volume, "is too loud")
        doc = form("<%= form.slider(:volume) %>", model: record)
        thumb = doc.at_css('[data-slot="slider-thumb"]')

        assert_nil doc.at_css('[data-slot="slider"]')["aria-invalid"]
        assert_equal "true", thumb["aria-invalid"]
        assert_equal "record_volume-error", thumb["aria-describedby"]
        assert_nil form("<%= form.slider(:volume) %>").at_css('[data-slot="slider-thumb"]')["aria-invalid"],
                   "a field with no errors says nothing of invalid"
      end

      def test_a_slider_keeps_the_calls_own_described_by_where_the_field_describes_nothing
        doc = form('<%= form.slider(:volume, described_by: "legend") %>')

        assert_equal "legend", doc.at_css('[data-slot="slider-thumb"]')["aria-describedby"]
      end

      # -- file input ----------------------------------------------------------

      def test_a_file_input_for_one_file_posts_under_the_attributes_own_name
        input = form('<%= form.file_input(:avatar, hint: "PNG or JPG.") %>').at_css('input[type="file"]')

        assert_equal "record[avatar]", input["name"]
        assert_equal "record_avatar", input["id"]
        assert_equal "record_avatar-hint", input["aria-describedby"]
        refute input.key?("multiple")
      end

      def test_a_dropzone_in_a_form_keeps_refused_files_when_the_call_asks
        untold, told = ["", ", rejections: :chips"].map do |asked|
          form("<%= form.file_input(:scans, variant: :dropzone, multiple: true#{asked}) %>")
            .at_css('[data-slot="file-input"]')
        end

        assert_nil untold["data-poetry--core--file-input-rejections-value"]
        assert_equal "chips", told["data-poetry--core--file-input-rejections-value"]
        assert_equal "record[scans][]", told.at_css('input[type="file"]')["name"]
      end

      # -- date, time and number fields -------------------------------------------

      def test_the_date_time_and_number_fields_take_the_models_value_and_the_fields_wiring
        doc = form('<%= form.date_field(:due_on, hint: "h") %><%= form.time_field(:starts_on, hint: "h") %>' \
                   '<%= form.number_field(:quantity, hint: "h") %>',
                   model: Record.new(due_on: "2026-06-12", starts_on: "09:30", quantity: 3))
        controls = %w[due_on starts_on quantity].map { |name| doc.at_css("#record_#{name}") }

        assert_equal(%w[date time text], controls.map { |control| control["type"] })
        assert_equal(%w[2026-06-12 09:30 3], controls.map { |control| control["value"] })
        assert_equal(%w[record_due_on-hint record_starts_on-hint record_quantity-hint],
                     controls.map { |control| control["aria-describedby"] })
        assert_equal(%w[record[due_on] record[starts_on] record[quantity]],
                     doc.css("input[name^='record']").map { |input| input["name"] })
      end

      # What the controllers read to name and mark the segments and the
      # steppers: the segment row is a group, the label points at the input,
      # and an error leaves the input saying invalid, which each segment
      # repeats once built.
      def test_an_attributes_error_reaches_the_inputs_the_segments_and_steppers_are_named_from
        record = Record.new
        %i[due_on starts_on quantity].each { |name| record.errors.add(name, "is wrong") }
        doc = form("<%= form.date_field(:due_on) %><%= form.time_field(:starts_on) %>" \
                   "<%= form.number_field(:quantity) %>", model: record)
        inputs = %w[due_on starts_on quantity].map { |name| doc.at_css("#record_#{name}") }

        rows = %w[date-field-group time-field-group].map { |slot| doc.at_css("[data-slot='#{slot}']")["role"] }

        assert_equal(%w[true true true], inputs.map { |input| input["aria-invalid"] })
        assert_equal(["Due on", "Starts on", "Quantity"],
                     inputs.map { |input| doc.at_css("label[for=\"#{input["id"]}\"]").text.strip })
        assert_equal %w[group group], rows
      end

      # -- select and combobox -------------------------------------------------

      # multiple: false used to be refused with every other multiple:. It
      # is the select that passes nothing: one value under the attribute's
      # own name, a blank option, and no clearing field before it.
      def test_poetry_select_told_it_does_not_take_several_is_the_select_that_passes_nothing
        untold, told = ["", ", multiple: false"].map do |asked|
          form("<%= form.poetry_select(:region, %w[eu us], include_blank: 'Anywhere'#{asked}) %>",
               model: Record.new(region: "us")).to_html
        end

        assert_equal untold, told
        doc = Nokogiri::HTML5.fragment(told)

        assert_equal [["", "Anywhere"], %w[eu eu], %w[us us]], options(doc, "record[region]")
        assert_equal(%w[us], doc.css('select[name="record[region]"] option[selected]').map { |o| o["value"] })
        assert_empty doc.css('[name="record[region][]"], [multiple], [aria-multiselectable]')
      end

      # A select of several reads the model's list, whatever its values
      # are, and posts it as Rails reads a list: name[] on the native
      # select, after an empty field under the same name, so that a select
      # emptied of every value still clears the model's list.
      def test_poetry_select_of_several_reads_the_models_list_and_posts_it_after_a_clearing_field
        doc = form('<%= form.poetry_select(:roles, [["One", 1], ["Two", 2], ["Three", 3]], multiple: true, ' \
                   'include_blank: "Pick roles") %>', model: Record.new(roles: [3, 1]))
        posted = doc.css('[name="record[roles][]"]')

        assert_equal(%w[input select], posted.map(&:name), "the clearing field comes first")
        assert_equal [["type", "hidden"], ["name", "record[roles][]"], ["value", ""], ["autocomplete", "off"]],
                     posted.first.to_h.to_a, "empty, and with no id to repeat the trigger's"
        assert posted.last.key?("multiple")
        assert_equal [%w[1 One], %w[2 Two], %w[3 Three]], options(doc, "record[roles][]"), "and no blank option"
        assert_equal(%w[1 3], posted.last.css("option[selected]").map { |option| option["value"] })
        assert_equal ["Three, One"], texts(doc, '[data-slot="select-value"]')
        assert_equal "Pick roles", doc.at_css('[data-slot="select-value"]')["data-placeholder"]
        assert_equal "record_roles", doc.at_css('[data-slot="select-trigger"]')["id"]
        assert_equal 1, doc.css('label[for="record_roles"]').size
      end

      def test_poetry_select_of_several_with_no_list_on_the_model_shows_its_placeholder
        doc = form('<%= form.poetry_select(:roles, %w[admin member], multiple: true, include_blank: "Pick roles") %>')

        assert_equal ["Pick roles"], texts(doc, '[data-slot="select-value"]')
        assert_empty doc.css('select[name="record[roles][]"] option[selected]')
        assert_equal "[]", doc.at_css('[data-slot="select"]')["data-poetry--core--select-value-value"]
      end

      # A disabled control posts nothing, so the model's list is left as
      # it is: a live clearing field would post "" and empty it.
      def test_a_disabled_poetry_select_of_several_disables_its_clearing_field_with_it
        disabled = lambda do |asked|
          doc = form("<%= form.poetry_select(:roles, %w[admin member], multiple: true#{asked}) %>")
          doc.css('[name="record[roles][]"]').map { |node| node.key?("disabled") }
        end

        assert_equal [[true, true], [false, false], [false, false]],
                     [disabled.call(", disabled: true"), disabled.call(", disabled: false"), disabled.call("")]
      end

      # Rails' own select takes multiple: among its HTML options, and the
      # adapter hands them on.
      def test_rails_own_select_arity_takes_several_through_its_html_options
        doc = form('<%= form.select(:roles, %w[admin member], { prompt: "Pick roles" }, { multiple: true }) %>',
                   model: Record.new(roles: %w[member]))

        assert_equal(%w[input select], doc.css('[name="record[roles][]"]').map(&:name))
        assert_equal ["member"], texts(doc, '[data-slot="select-value"]')
        assert_equal "Pick roles", doc.at_css('[data-slot="select-value"]')["data-placeholder"]
      end

      # The popup leaves the form for the body when it opens: the class
      # given to the builder's select is the one that goes with it.
      def test_poetry_select_hands_its_popup_the_class_it_is_given
        doc = form('<%= form.poetry_select(:region, %w[eu us], content_class: "region-popup") %>')

        assert_equal(["select-content"], doc.css(".region-popup").map { |node| node["data-slot"] })
      end

      def test_a_select_and_a_combobox_take_their_items_from_a_block_and_the_calls_own_placeholder
        doc = form(<<~ERB)
          <%= form.poetry_select(:region, placeholder: "Pick a region") { |select| select.with_item(value: "eu") { "Europe" } } %>
          <%= form.poetry_combobox(:plan, placeholder: "Pick a plan") { |combobox| combobox.with_item(value: "pro") { "Pro" } } %>
        ERB

        assert_equal [["", "Pick a region"], %w[eu Europe]], options(doc, "record[region]")
        assert_equal [["", "Pick a plan"], %w[pro Pro]], options(doc, "record[plan]")
        assert_equal ["Pick a region"], texts(doc, '[data-slot="select-value"]')
        assert_equal ["Pick a plan"], texts(doc, '[data-slot="combobox-value"]')
      end

      def test_a_select_and_a_combobox_read_their_placeholder_from_i18n_unless_include_blank_words_it
        translations = { helpers: { placeholder: { record: { region: "Any region", plan: "Any plan" } } } }
        doc = translated(translations) do
          form(<<~ERB)
            <%= form.poetry_select(:region, %w[eu], include_blank: true) %>
            <%= form.poetry_combobox(:plan, %w[pro], include_blank: true) %>
            <%= form.poetry_select(:country, %w[pt], include_blank: "Anywhere") %>
            <%= form.poetry_combobox(:city, %w[faro], include_blank: "Any city") %>
          ERB
        end

        assert_equal ["Any region", "Anywhere"], texts(doc, '[data-slot="select-value"]')
        assert_equal ["Any plan", "Any city"], texts(doc, '[data-slot="combobox-value"]')
      end

      def test_a_combobox_of_many_reads_values_that_are_not_strings
        doc = form('<%= form.poetry_combobox(:plan, [["One", 1], ["Two", 2], ["Three", 3]], multiple: true) %>',
                   model: Record.new(plan: [1, 3]))

        assert_equal(%w[1 3], doc.css('[data-slot="combobox-chip"][data-value]').map { |chip| chip["data-value"] })
        picked = doc.css('select[name="record[plan][]"] option[selected]')

        assert_equal(%w[1 3], picked.map { |option| option["value"] })
      end

      # -- f.input ---------------------------------------------------------------

      def test_input_resolves_the_placeholder_for_a_control_that_looks_none_up_itself
        doc = translated(helpers: { placeholder: { record: { quantity: "How many" } } }) do
          form("<%= form.input(:quantity, as: :number) %>")
        end

        assert_equal "How many", doc.at_css("#record_quantity")["placeholder"]
      end

      def test_input_with_no_placeholder_anywhere_leaves_a_controls_own_in_place
        doc = form("<%= form.input(:due_on, as: :date_picker) %>")

        assert_includes doc.at_css('[data-slot="date-picker"]').text, "Pick a date"
      end

      # value: nil is how a form shows no stored value, and placeholder: nil
      # how it silences a translation: f.input hands both on as given.
      def test_an_option_given_to_input_as_nil_stays_the_callers
        doc = translated(helpers: { placeholder: { record: { token: "Paste it", name: "Your name" } } }) do
          form('<%= form.input(:token, value: nil, placeholder: nil) %><%= form.input(:name, placeholder: "Mine") %>',
               model: Record.new(token: "s3cret", name: "Ada"))
        end
        token = doc.at_css('input[name="record[token]"]')
        name = doc.at_css('input[name="record[name]"]')

        assert_equal [nil, nil], [token["value"], token["placeholder"]]
        assert_equal %w[Ada Mine], [name["value"], name["placeholder"]], "the call's own beats a translation"
      end

      def test_input_refuses_a_type_it_does_not_know_and_names_the_ones_it_does
        error = assert_raises(ActionView::Template::Error) { form("<%= form.input(:name, as: :wizard) %>") }

        assert_equal "f.input does not know as: :wizard (one of #{FormBuilder::INPUT_DISPATCH.keys.inspect}, " \
                     ":email, :url, :tel, :boolean, :switch, :enum)", error.message
      end

      # -- the typed inputs --------------------------------------------------------

      def test_a_password_field_carries_no_value_at_all
        input = form("<%= form.password_field(:password) %>", model: Record.new(password: "hunter2"))
                .at_css('input[type="password"]')

        refute input.key?("value")
      end

      def test_search_sensitive_and_autocomplete_read_their_placeholder_from_i18n_and_their_hint_describes_them
        translations = { helpers: { placeholder: { record: { query: "Any word", api_key: "sk-", city: "Any city" } } } }
        doc = translated(translations) do
          form('<%= form.search_field(:query, hint: "h") %><%= form.sensitive_input(:api_key, hint: "h") %>' \
               '<%= form.autocomplete(:city, hint: "h") %>')
        end
        inputs = %w[query api_key city].map { |name| doc.at_css("#record_#{name}") }

        assert_equal(["Any word", "sk-", "Any city"], inputs.map { |input| input["placeholder"] })
        assert_equal(%w[record_query-hint record_api_key-hint record_city-hint],
                     inputs.map { |input| input["aria-describedby"] })
      end

      def test_an_autocompletes_bare_suggestion_is_its_own_label_and_a_pair_carries_a_value
        doc = form(<<~ERB)
          <%= form.autocomplete(:city, [:lisbon, ["Porto", "porto"]]) { |auto| auto.with_item(label: "Faro") } %>
        ERB
        items = doc.css('[data-slot="autocomplete-item"]').map { |item| [item["data-label"], item["data-value"]] }

        assert_equal [["lisbon", nil], %w[Porto porto], ["Faro", nil]], items
      end

      def test_native_select_reads_bare_choices_and_a_blank_with_or_without_words
        choices = %w[pt es]
        doc = form("<%= form.native_select(:country, choices, include_blank: true) %>" \
                   "<%= form.native_select(:region, choices) %>", model: Record.new(country: "es"), choices: choices)

        assert_equal [["", ""], %w[pt pt], %w[es es]], options(doc, "record[country]")
        assert_equal [%w[pt pt], %w[es es]], options(doc, "record[region]")
        assert doc.at_css('select[name="record[country]"] option[value="es"][selected]')
        assert_equal %w[pt es], choices, "the caller's list is left as it was"
      end

      # -- tag group -----------------------------------------------------------------

      def test_a_tag_groups_caption_is_the_label_given_or_the_attributes_name
        doc = form('<%= form.tag_group(:topics, label: "Subjects") %><%= form.tag_group(:roles, label: false) %>',
                   model: Record.new(topics: [:ruby, 3]))

        assert_equal %w[Subjects Roles], texts(doc, '[data-slot="tag-group-label"]')
        assert_equal(%w[record_topics-label record_roles-label],
                     doc.css('[data-slot="tag-group-label"]').map { |caption| caption["id"] })
        assert_empty doc.css('label[data-slot="field-label"]'), "the caption is the one label"
        assert_equal(["", "ruby", "3"], doc.css('input[name="record[topics][]"]').map { |input| input["value"] })
        assert_empty doc.css('input[type="hidden"][value=""][id]'), "the clearing hidden carries no id"
      end

      # -- checkbox group --------------------------------------------------------------

      def test_a_checkbox_group_without_select_all_has_no_parent_box_and_one_hidden_with_no_id
        doc = form("<%= form.checkbox_group(:roles, [%w[admin Admin], %w[editor Editor]]) %>",
                   model: Record.new(roles: %w[admin]))
        group = doc.at_css('[data-slot="checkbox-group"]')
        hidden = doc.css('input[type="hidden"][name="record[roles][]"]')
        label = doc.at_css('label[data-slot="field-label"]')

        assert_equal(%w[record_roles_admin record_roles_editor], group.css('[role="checkbox"]').map { |box| box["id"] })
        assert_equal [["", nil]], hidden.map { |input| [input["value"], input["id"]] }, "one hidden, with no id"
        assert_equal [nil, label["id"]], [label["for"], group["aria-labelledby"]]
      end

      def test_a_boxs_id_is_its_value_with_underscores_and_the_group_stacks_its_rows
        doc = form('<%= form.checkbox_group(:roles, ["site editor"]) %>')

        assert_equal(%w[record_roles_site_editor], doc.css('[role="checkbox"]').map { |box| box["id"] })
        assert_equal "flex flex-col gap-2", doc.at_css('[data-slot="checkbox-group"]')["class"]
      end

      def test_select_all_is_labelled_all_or_with_the_words_given
        all = form("<%= form.checkbox_group(:roles, %w[admin], select_all: true) %>")
        worded = form('<%= form.checkbox_group(:roles, %w[admin], select_all: "Everyone") %>')

        assert_equal ["All"], texts(all, 'label[for="record_roles_all"]')
        assert_equal ["Everyone"], texts(worded, 'label[for="record_roles_all"]')
      end

      def test_a_checkbox_groups_choices_are_bare_values_or_records_read_for_a_value_a_label_or_both
        doc = form(<<~ERB, firms: [Company.new(1, "Initech")])
          <%= form.checkbox_group(:roles, %w[site_admin]) %>
          <%= form.checkbox_group(:topics, firms, value_method: ->(firm) { "firm_" + firm.id.to_s }) %>
          <%= form.checkbox_group(:answers, %w[yes], label_method: :upcase) %>
          <%= form.checkbox_group(:stay, firms, value_method: ->(firm) { firm.id + 1 }, label_method: :name) %>
        ERB
        boxes = doc.css('input[type="checkbox"]').map { |box| [box["name"], box["value"]] }

        assert_equal [["record[roles][]", "site_admin"], ["record[topics][]", "firm_1"], ["record[answers][]", "yes"],
                      ["record[stay][]", "2"]], boxes
        assert_equal ["Site admin", "Firm 1", "YES", "Initech"], texts(doc, 'label[data-slot="label"]')
      end

      # A group that is not disabled reads no box as disabled, whatever the
      # box's value says; one that names values disables those boxes.
      def test_disabled_names_the_boxes_to_disable_by_value
        open = form('<%= form.checkbox_group(:answers, [["true", "Yes"], ["false", "No"]]) %>')
        some = form('<%= form.checkbox_group(:topics, [[1, "One"], [2, "Two"]], disabled: [2]) %>')

        assert_empty open.css("[disabled]")
        assert_equal(%w[record_topics_2], some.css('[role="checkbox"][disabled]').map { |box| box["id"] })
      end

      # An attribute with errors marks every box in the group invalid, the
      # select-all parent with them, so each is announced invalid and not
      # only described by the error; the group stays described by it.
      def test_an_invalid_checkbox_groups_boxes_each_say_invalid
        record = Record.new(roles: %w[admin])
        record.errors.add(:roles, "need one more")
        doc = form("<%= form.checkbox_group(:roles, [%w[admin Admin], %w[editor Editor]], select_all: true) %>",
                   model: record)
        group = doc.at_css('[data-slot="checkbox-group"]')

        assert_equal(%w[true true true], group.css('[role="checkbox"]').map { |box| box["aria-invalid"] })
        assert_equal ["record_roles-error", nil], group.to_h.values_at("aria-describedby", "aria-invalid")
      end

      def test_invalid_marks_the_boxes_without_errors_and_a_valid_group_marks_none
        told = form("<%= form.checkbox_group(:roles, %w[admin editor], invalid: true) %>")
        valid = form("<%= form.checkbox_group(:roles, %w[admin editor]) %>", model: Record.new(roles: %w[admin]))

        assert_equal(%w[true true], told.css('[role="checkbox"]').map { |box| box["aria-invalid"] })
        assert_empty valid.css("[aria-invalid]")
        assert_nil told.at_css('[data-slot="checkbox-group"]')["invalid"], "invalid: is no HTML attribute"
      end

      # -- date picker and calendar -------------------------------------------------------

      # The field's id is the root's. Its hint describes what a screen
      # reader lands on: the picker's trigger and the grid of each calendar,
      # never a root, which has no role.
      def test_a_date_picker_and_a_calendar_are_groups_their_field_names_and_describes
        doc = form('<%= form.date_picker(:due_on, hint: "Weekdays.") %>' \
                   '<%= form.calendar(:starts_on, hint: "Any day.") %>')
        roots = [doc.at_css("#record_due_on"), doc.at_css("#record_starts_on")]

        assert_equal([nil, nil], doc.css('label[data-slot="field-label"]').map { |label| label["for"] })
        assert_equal(%w[date-picker calendar], roots.map { |root| root["data-slot"] })
        assert_equal([nil, nil], roots.map { |root| root["aria-describedby"] })
        assert_equal [%w[popover-trigger record_due_on-hint], %w[calendar-grid record_due_on-hint],
                      %w[calendar-grid record_starts_on-hint]], described(doc)
        assert_equal ["Weekdays.", "Any day."], texts(doc, "#record_due_on-hint, #record_starts_on-hint")
      end

      # An attribute with errors: the error leads the hint on the grid, so
      # a reader in the calendar hears why the date was refused.
      def test_a_calendars_error_and_hint_describe_its_grid_the_error_first
        record = Record.new(starts_on: Date.new(2026, 6, 12))
        record.errors.add(:starts_on, "is already booked")
        doc = form('<%= form.calendar(:starts_on, hint: "Weekdays only.") %>', model: record)

        grid = doc.at_css('[role="grid"]')

        assert_equal [["calendar-grid", "record_starts_on-error record_starts_on-hint"]], described(doc)
        assert_equal(["Starts on is already booked", "Weekdays only."],
                     grid["aria-describedby"].split.map { |id| doc.at_css("##{id}").text.strip })
      end

      # In range mode the grid keeps its own description of the range and
      # the field's follow it, in each month shown.
      def test_a_range_calendars_grids_keep_the_ranges_description_before_the_fields
        record = Record.new(stay: [Date.new(2026, 6, 24), Date.new(2026, 7, 8)])
        record.errors.add(:stay, "is longer than a week")
        doc = form("<%= form.calendar(:stay, mode: :range, number_of_months: 2) %>", model: record)

        assert_equal [["calendar-grid", "record_stay-selection record_stay-error"]] * 2, described(doc)
        assert_equal "Selected range: Wednesday, June 24, 2026 to Wednesday, July 8, 2026",
                     doc.at_css("#record_stay-selection").text
      end

      # The picker's trigger, or the field a person types in, and the grid
      # behind it are described by the error; the calendar button beside a
      # typed field is not.
      def test_a_date_pickers_error_describes_its_trigger_or_its_typed_field_and_its_grid
        record = Record.new(due_on: Date.new(2026, 6, 12))
        record.errors.add(:due_on, "is in the past")
        button = form("<%= form.date_picker(:due_on) %>", model: record)
        typed = form("<%= form.date_picker(:due_on, variant: :input) %>", model: record)

        assert_equal [%w[popover-trigger record_due_on-error], %w[calendar-grid record_due_on-error]],
                     described(button)
        assert_equal [%w[input-group-control record_due_on-error], %w[calendar-grid record_due_on-error]],
                     described(typed)
        assert_equal ["Due on is in the past"], texts(button, "#record_due_on-error")
      end

      # The field's label names what a screen reader lands on, as it names
      # a radio group: each month's grid together with the month it shows,
      # and the picker's trigger together with the date it shows, or the
      # field a person types in. A press on the label does nothing, as on
      # a radio group's: it is a label for no control.
      def test_a_calendars_and_a_date_pickers_label_names_the_grid_and_the_trigger
        record = Record.new(starts_on: Date.new(2026, 6, 12), due_on: Date.new(2026, 6, 12))
        doc = form('<%= form.calendar(:starts_on, month: "2026-06-01", number_of_months: 2) %>' \
                   "<%= form.date_picker(:due_on) %>", model: record)
        typed = form("<%= form.date_picker(:due_on, variant: :input) %>", model: record)

        assert_equal [["calendar-grid", ["Starts on", "June 2026"]], ["calendar-grid", ["Starts on", "July 2026"]],
                      ["popover-trigger", ["Due on", "June 12, 2026"]]], named(doc)
        assert_equal [["input-group-control", ["Due on"]]], named(typed)
        assert_equal([nil, nil], doc.css('label[data-slot="field-label"]').map { |label| label["for"] })
        assert_equal(%w[record_starts_on-grid-1 record_starts_on-grid-2 record_due_on-value],
                     doc.css('[role="grid"][id], [data-poetry--core--date-picker-target="label"]').map do |part|
                       part["id"]
                     end)
      end

      # A label of the call's own names them as the attribute's does.
      def test_a_label_given_to_a_calendar_or_a_date_picker_names_it_too
        doc = form('<%= form.calendar(:starts_on, label: "First night", month: "2026-06-01") %>' \
                   '<%= form.date_picker(:due_on, label: "Pay by") %>')

        assert_equal [["calendar-grid", ["First night", "June 2026"]], ["popover-trigger", ["Pay by", "Pick a date"]]],
                     named(doc)
      end

      # With no hint and no error nothing is described: the markup is what
      # the control renders given the field's id and its label's. With the
      # label dropped it is the control given the id alone, named by no id.
      def test_a_calendar_and_a_date_picker_with_no_hint_and_no_error_describe_nothing
        record = Record.new(starts_on: Date.new(2026, 6, 12), due_on: Date.new(2026, 6, 12))
        doc = form("<%= form.calendar(:starts_on) %><%= form.date_picker(:due_on) %>", model: record)
        bare = form("<%= form.calendar(:starts_on, label: false) %><%= form.date_picker(:due_on, label: false) %>",
                    model: record)
        alone = lambda do |component, **given|
          html = ApplicationController.renderer.render(component.new(**given), layout: false)
          Nokogiri::HTML5.fragment(html).to_html.strip
        end
        calendar = { name: "record[starts_on]", selected: record.starts_on, id: "record_starts_on" }
        picker = { name: "record[due_on]", value: record.due_on, id: "record_due_on" }

        assert_empty doc.css("[aria-describedby]")
        assert_includes doc.to_html, alone.call(Calendar::Component, **calendar, labelled_by: "record_starts_on-label")
        assert_includes doc.to_html, alone.call(DatePicker::Component, **picker, labelled_by: "record_due_on-label")
        assert_empty bare.css("[aria-describedby], [aria-labelledby], label")
        assert_includes bare.to_html, alone.call(Calendar::Component, **calendar)
        assert_includes bare.to_html, alone.call(DatePicker::Component, **picker)
      end

      # Both date fields hand the model's value over as it is, so a range
      # given as an Array, a Range or a start and end hash fills both ends.
      def test_a_calendar_and_a_date_picker_in_range_mode_read_both_ends_of_the_models_range
        first = Date.new(2026, 6, 1)
        stays = [[first, first + 2], first..(first + 2), { start: first, end: first + 2 }]
        %w[calendar date_picker].product(stays).each do |field, stay|
          doc = form("<%= form.#{field}(:stay, mode: :range) %>", model: Record.new(stay: stay))

          assert_equal(%w[2026-06-01 2026-06-03],
                       doc.css('input[type="hidden"][name^="record[stay]"]').map { |input| input["value"] },
                       "#{field} #{stay.inspect}")
        end
      end

      # A date that came back blank from a form is no date, not a bad one.
      def test_a_calendar_reads_a_blank_date_as_none
        doc = form("<%= form.calendar(:starts_on) %>", model: Record.new(starts_on: ""))

        assert_equal([""], doc.css('input[type="hidden"][name="record[starts_on]"]').map { |input| input["value"] })
        assert_empty doc.css("[data-selected]")
      end

      # A range picker in a form is keyed by its field's id, so its
      # calendar's description of the range has the same id on every
      # render, beside the calendar's own (form.calendar's is the field's).
      def test_a_range_date_pickers_description_has_the_same_id_on_every_render
        record = Record.new(stay: [Date.new(2026, 6, 1), Date.new(2026, 6, 3)])
        ids = Array.new(2) do
          doc = form("<%= form.date_picker(:stay, mode: :range) %>", model: record)
          [doc.at_css('[data-slot="calendar-selection"]')["id"], doc.at_css('[role="grid"]')["aria-describedby"]]
        end

        assert_equal [%w[poetry-calendar-record_stay-selection poetry-calendar-record_stay-selection]] * 2, ids
      end

      # -- Rails' own arguments ----------------------------------------------------------------

      def test_select_takes_rails_arguments_a_blank_or_a_prompt_html_options_and_a_block
        doc = form(<<~ERB)
          <%= form.select(:country, [["Portugal", "pt"]], { include_blank: "Anywhere" }, { "data-kind": "place" }) %>
          <%= form.select(:region, %w[eu], prompt: "Pick one") %>
          <%= form.select(:plan) { |select| select.with_item(value: "pro") { "Pro" } } %>
        ERB

        assert_equal [["", "Anywhere"], %w[pt Portugal]], options(doc, "record[country]")
        assert_equal [["", "Pick one"], %w[eu eu]], options(doc, "record[region]")
        assert_equal [["", ""], %w[pro Pro]], options(doc, "record[plan]")
        assert_equal 1, doc.css('[data-slot="select"][data-kind="place"]').size
      end

      def test_collection_select_reads_value_and_text_off_each_record
        erb = <<~ERB
          <%= form.collection_select(:company_id, firms, :id, :name, { prompt: "Which?" }, { "data-kind": "firm" }) %>
          <%= form.collection_select(:region, firms, :id, :name, include_blank: "None") %>
        ERB
        doc = form(erb, model: Record.new(company_id: 2), firms: [Company.new(1, "Initech"), Company.new(2, "Acme")])

        assert_equal [["", "Which?"], %w[1 Initech], %w[2 Acme]], options(doc, "record[company_id]")
        assert_equal [["", "None"], %w[1 Initech], %w[2 Acme]], options(doc, "record[region]")
        assert doc.at_css('select[name="record[company_id]"] option[value="2"][selected]')
        assert_equal 1, doc.css('[data-slot="select"][data-kind="firm"]').size
      end

      def test_collection_radio_buttons_and_check_boxes_read_value_and_text_off_each_record
        doc = form("<%= form.collection_radio_buttons(:company_id, firms, :id, :name) %>" \
                   "<%= form.collection_check_boxes(:roles, firms, :id, :name) %>",
                   firms: [Company.new(1, "Initech"), Company.new(2, "Acme")])

        assert_equal(%w[1 2], doc.css('input[type="radio"][name="record[company_id]"]').map { |input| input["value"] })
        assert_equal(%w[1 2], doc.css('input[type="checkbox"][name="record[roles][]"]').map { |input| input["value"] })
        assert_equal %w[Initech Acme Initech Acme], texts(doc, 'label[data-slot="label"]')
      end

      def test_rails_8_spells_collection_check_boxes_without_the_underscore_too
        skip unless ActionView::VERSION::MAJOR >= 8

        doc = form("<%= form.collection_checkboxes(:roles, firms, :id, :name) %>", firms: [Company.new(7, "Globex")])

        assert_equal(%w[7], doc.css('input[type="checkbox"][name="record[roles][]"]').map { |input| input["value"] })
        assert_equal ["Globex"], texts(doc, 'label[data-slot="label"]')
      end

      # -- actions and layout -----------------------------------------------------------------------

      def test_button_shows_its_block_then_its_value_then_the_default_label
        doc = form('<%= form.button { "Save <b>now</b>".html_safe } %><%= form.button("Go") %><%= form.button %>')

        assert_equal ["Save now", "Go", "Create Record"], texts(doc, 'button[type="submit"]')
        assert doc.at_css('button[type="submit"] b'), "the block's markup is the content"
      end

      def test_group_yields_the_builder_inside_a_field_group
        doc = form('<%= form.group(id: "identity") do |f| %><%= f.field(:name) %><% end %>')

        assert doc.at_css('#identity[data-slot="field-group"] input[name="record[name]"]')
      end

      # -- values and names -------------------------------------------------------------------------------

      def test_a_blank_value_is_no_value
        doc = form("<%= form.field(:name) %><%= form.field(:roles) %>", model: Record.new(name: "", roles: []))

        assert_equal([false, false], doc.css('input[data-slot="input"]').map { |input| input.key?("value") })
      end

      # No value is no value either: an autocomplete for a missing or blank
      # attribute writes no value at all.
      def test_an_autocomplete_of_no_value_writes_none
        [nil, ""].each do |city|
          doc = form("<%= form.autocomplete(:city) %>", model: Record.new(city: city))

          refute doc.at_css('input[name="record[city]"]').key?("value"), city.inspect
        end
      end

      # A control says it is invalid only when its attribute has an error.
      def test_no_control_of_a_clean_model_is_marked_invalid
        doc = form(<<~ERB, model: Record.new(plan: "a"))
          <%= form.radio_group(:plan, %w[a b]) %><%= form.otp_field(:token) %><%= form.file_input(:avatar) %>
          <%= form.search_field(:query) %><%= form.sensitive_input(:api_key) %>
          <%= form.native_select(:country, %w[pt]) %><%= form.number_field(:quantity) %>
          <%= form.check_box(:name) %><%= form.switch(:region) %>
        ERB

        assert_empty doc.css('[aria-invalid="true"], [data-invalid="true"]')
        assert_equal 9, doc.css('[data-slot="field"]').size
      end

      def test_a_check_box_and_a_switch_are_described_by_the_hint_and_the_error_of_their_field
        record = Record.new
        record.errors.add(:name, "must be accepted")
        record.errors.add(:region, "must be on")
        doc = form('<%= form.check_box(:name, hint: "h") %><%= form.switch(:region, hint: "h") %>', model: record)
        controls = [doc.at_css('[role="checkbox"]'), doc.at_css('[role="switch"]')]

        assert_equal(["record_name-error record_name-hint", "record_region-error record_region-hint"],
                     controls.map { |control| control["aria-describedby"] })
        assert_equal(%w[true true], controls.map { |control| control["aria-invalid"] })
      end

      def test_an_aria_label_spelled_as_the_attribute_reaches_the_control
        doc = form('<%= form.field(:name, "aria-label": "Full name") %><%= form.field(:token, aria_label: "Token") %>')

        assert_equal(["Full name", "Token"], doc.css('input[data-slot="input"]').map { |input| input["aria-label"] })
      end

      private

      # The parsed markup of a form for the model, whose body is this ERB.
      def form(erb, model: Record.new, **locals)
        opening = '<%= form_with(model: model, url: "/x", builder: Poetry::Ui::FormBuilder) do |form| %>'
        html = ApplicationController.renderer.render(inline: "#{opening}#{erb}<% end %>",
                                                     locals: { model: model, **locals }, layout: false)
        Nokogiri::HTML5.fragment(html)
      end

      # Each element that carries a description, as its slot and the ids
      # that describe it, in order.
      def described(doc)
        doc.css("[aria-describedby]").map { |part| part.to_h.values_at("data-slot", "aria-describedby") }
      end

      # Each element that is named by ids, as its slot and what those ids
      # say, in order: an element's aria-label when it has one (a grid
      # names itself by its month), else its text.
      def named(doc)
        doc.css("[aria-labelledby]").map do |part|
          said = part["aria-labelledby"].split.map do |id|
            named_by = doc.at_css("[id='#{id}']")
            named_by["aria-label"] || named_by.text.strip
          end
          [part["data-slot"], said]
        end
      end

      # The text of every element the selector finds, in order.
      def texts(doc, selector)
        doc.css(selector).map { |node| node.text.strip }
      end

      # The options of the native select with this name, as [value, text].
      def options(doc, name)
        doc.css(%(select[name="#{name}"] option)).map { |option| [option["value"], option.text] }
      end

      # Runs the block with these English translations in place.
      def translated(translations)
        I18n.backend.store_translations(:en, translations)
        yield
      ensure
        I18n.reload!
      end
    end
  end
end
