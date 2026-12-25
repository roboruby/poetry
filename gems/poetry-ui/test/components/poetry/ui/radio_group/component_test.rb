# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module RadioGroup
      class ComponentTest < ViewComponent::TestCase
        def doc(html)
          Nokogiri::HTML5.fragment(html)
        end

        def render_group(**)
          render_inline(Component.new(name: "plan", label: "Plan", **)) do |group|
            group.with_item(value: "monthly", label: "Monthly")
            group.with_item(value: "yearly", label: "Yearly")
            group.with_item(value: "lifetime", label: "Lifetime")
          end.to_html
        end

        def test_the_radiogroup_anatomy_renders_with_both_machines_on_one_root
          fragment = doc(render_group)
          root = fragment.css('[data-slot="radio-group"]').first

          assert_equal "radiogroup", root["role"]
          assert_equal "radio_group", root["data-component"]
          assert_equal "Plan", root["aria-label"]
          # BOTH controllers token-concatenate on the one root (the
          # Accordion composition shape).
          assert_equal "poetry--core--radio-group poetry--core--roving-focus", root["data-controller"]
          # orientation both (APG radio: all four arrows) + loop, DEFAULT
          # tabindex-managing mode (no manage-tabindex value rendered).
          assert_equal "both", root["data-poetry--core--roving-focus-orientation-value"]
          assert_equal "true", root["data-poetry--core--roving-focus-loop-value"]
          assert_nil root["data-poetry--core--roving-focus-manage-tabindex-value"]
          # Selection-follows-focus: the entry hook + the roving keydown.
          assert_includes root["data-action"],
                          "poetry--core--roving-focus:entry->poetry--core--radio-group#entryCheck"
          assert_includes root["data-action"], "keydown->poetry--core--roving-focus#keydown"
        end

        def test_items_are_role_radio_buttons_with_the_checked_projection
          fragment = doc(render_group(value: "yearly"))
          items = fragment.css('[data-slot="radio-group-item"]')

          assert_equal 3, items.size
          items.each do |item|
            assert_equal "button", item.name
            assert_equal "button", item["type"]
            assert_equal "radio", item["role"]
            assert item.key?("data-poetry-collection-item")
            assert_equal "click->poetry--core--radio-group#check", item["data-action"]
          end
          checked = items.find { |item| item["data-value"] == "yearly" }

          assert_equal "true", checked["aria-checked"]
          # Base UI checked pair: bare data-checked / data-unchecked.
          assert checked.key?("data-checked")
          refute checked.key?("data-unchecked")
          refute checked.css('[data-slot="radio-group-indicator"]').first.key?("hidden"),
                 "the checked indicator is visible"
          unchecked = items.find { |item| item["data-value"] == "monthly" }

          assert_equal "false", unchecked["aria-checked"]
          assert unchecked.key?("data-unchecked")
          refute unchecked.key?("data-checked")
          assert unchecked.css('[data-slot="radio-group-indicator"]').first.key?("hidden")
        end

        def test_the_server_renders_the_roving_tab_stop_on_the_checked_item
          items = doc(render_group(value: "yearly")).css('[data-slot="radio-group-item"]')

          assert_equal(%w[-1 0 -1], items.map { |item| item["tabindex"] },
                       "one Tab stop - the checked item - BEFORE JS connects")
        end

        def test_nothing_checked_falls_back_to_the_first_enabled_item
          items = doc(render_group).css('[data-slot="radio-group-item"]')

          assert_equal(%w[0 -1 -1], items.map { |item| item["tabindex"] })
          assert_equal(%w[false false false], items.map { |item| item["aria-checked"] })
        end

        def test_one_hidden_native_radio_per_item_with_the_shared_name
          fragment = doc(render_group(value: "monthly"))
          inputs = fragment.css('input[type="radio"]')

          assert_equal 3, inputs.size
          assert_equal(%w[plan plan plan], inputs.map { |input| input["name"] },
                       "shared name - native radio serialization, collection_radio_buttons-identical")
          assert_equal(%w[monthly yearly lifetime], inputs.map { |input| input["value"] })
          inputs.each do |input|
            assert_equal "true", input["aria-hidden"]
            assert_equal "-1", input["tabindex"], "never a second Tab stop"
            assert_includes input["class"], "sr-only"
          end
          assert inputs.first.key?("checked")
          assert_equal(1, inputs.count { |input| input.key?("checked") })
          # NO root hidden input: nothing submits when none is checked.
          assert_empty fragment.css('input[type="hidden"]')
        end

        def test_item_labels_render_the_pairing_row_wired_to_the_button_id
          fragment = doc(render_group)
          item = fragment.css('[data-slot="radio-group-item"]').first
          label = fragment.css("label").first

          assert_equal item["id"], label["for"], "label for= targets the BUTTON id (label click checks)"
          assert_equal "Monthly", label.text
        end

        def test_duplicate_item_values_raise
          assert_raises(ArgumentError) do
            render_inline(Component.new(name: "plan", label: "Plan")) do |group|
              group.with_item(value: "monthly", label: "Monthly")
              group.with_item(value: "monthly", label: "Again")
            end
          end
        end

        def test_an_unlabelled_group_raises
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(name: "plan")) do |group|
              group.with_item(value: "monthly", label: "Monthly")
            end
          end

          assert_includes error.message, "unlabelled RadioGroup"
        end

        def test_aria_labelledby_counts_as_labelled
          html = render_inline(Component.new(name: "plan", "aria-labelledby": "plan-heading")) do |group|
            group.with_item(value: "monthly", label: "Monthly")
          end.to_html

          assert_includes html, 'aria-labelledby="plan-heading"'
        end

        def test_an_empty_group_raises
          assert_raises(ArgumentError) { render_inline(Component.new(name: "plan", label: "Plan")) }
        end

        def test_disabled_items_render_native_disabled_and_the_collection_filter
          fragment = doc(render_inline(Component.new(name: "plan", label: "Plan")) do |group|
            group.with_item(value: "monthly", label: "Monthly", disabled: true)
            group.with_item(value: "yearly", label: "Yearly")
          end.to_html)
          disabled = fragment.css('[data-slot="radio-group-item"]').first

          assert disabled.key?("disabled")
          assert disabled.key?("data-disabled")
          # The input is the button's SIBLING (nested-interactive fix) -
          # find it by the shared item id.
          assert fragment.css(%(input[id="#{disabled["id"]}-input"])).first.key?("disabled")
          # The tab-stop fallback skips the disabled item.
          assert_equal "-1", disabled["tabindex"]
          assert_equal "0", fragment.css('[data-slot="radio-group-item"]').last["tabindex"]
        end

        def test_root_disabled_disables_every_item
          fragment = doc(render_group(disabled: true))
          root = fragment.css('[data-slot="radio-group"]').first

          assert root.key?("data-disabled")
          assert(fragment.css('[data-slot="radio-group-item"]').all? { |item| item.key?("disabled") })
          assert(fragment.css("input").all? { |input| input.key?("disabled") })
        end

        def test_required_is_aria_only_on_the_root
          fragment = doc(render_group(required: true))

          assert_equal "true", fragment.css('[data-slot="radio-group"]').first["aria-required"]
          assert(fragment.css("input").none? { |input| input.key?("required") },
                 "never native required on aria-hidden inputs (the Field rule)")
        end

        def test_invalid_marks_every_item_aria_invalid
          items = doc(render_group(invalid: true)).css('[data-slot="radio-group-item"]')

          assert(items.all? { |item| item["aria-invalid"] == "true" })
        end

        # The radiogroup itself says invalid and disabled, not only its
        # radios, so the group is announced with its state on entry.
        def test_an_invalid_or_disabled_group_says_so_on_the_radiogroup_too
          said = [{ invalid: true }, { disabled: true }, { invalid: true, disabled: true }].map do |given|
            root = doc(render_group(**given)).at_css('[role="radiogroup"]')
            root.to_h.values_at("aria-invalid", "aria-disabled")
          end

          assert_equal [["true", nil], [nil, "true"], %w[true true]], said
        end

        def test_source_exact_classes_land_on_root_item_indicator_and_dot
          fragment = doc(render_group(value: "monthly"))

          assert_includes fragment.css('[data-slot="radio-group"]').first["class"], "cn-radio-group"
          item_class = fragment.css('[data-slot="radio-group-item"]').first["class"]

          %w[cn-radio-group-item aspect-square border outline-none after:absolute
             group/radio-group-item peer relative].each do |token|
            assert_includes item_class, token
          end
          indicator = fragment.css('[data-slot="radio-group-indicator"]').first

          assert_includes indicator["class"], "cn-radio-group-indicator"
          dot = indicator.css("span").first

          assert_includes dot["class"], "cn-radio-group-indicator-icon"
          assert_empty dot.content, "the dot is a bare themed span - size/bg/centering are theme rules"
        end

        def test_item_values_slug_into_ids_and_caller_classes_merge
          fragment = doc(render_inline(Component.new(name: "q", label: "Q", id: "quality")) do |group|
            group.with_item(value: "hi res/4k!", label: "4K", class: "size-5")
          end.to_html)
          item = fragment.css('[data-slot="radio-group-item"]').first

          assert_equal "quality-hi-res-4k-", item["id"], "no raw user string becomes an id"
          assert_includes item["class"], "size-5"
          refute_includes item["class"], "size-4"
        end

        def render_cards(**)
          render_inline(Component.new(name: "compute", label: "Compute environment",
                                      value: "kubernetes", **)) do |group|
            group.with_item(value: "kubernetes", label: "Kubernetes", variant: :card,
                            description: "Run GPU workloads on a K8s cluster.")
            group.with_item(value: "vm", label: "Virtual Machine", variant: :card)
          end.to_html
        end

        def test_card_items_render_the_whole_card_as_the_label
          fragment = doc(render_cards)
          cards = fragment.css("label[data-slot=radio-group-card]")

          assert_equal 2, cards.length
          card = cards.first

          # The card IS the label: for= targets the radio button, so a
          # click anywhere on it checks via native label->button activation.
          assert_equal card.at_css("button[role=radio]")["id"], card["for"]
          assert_includes card["class"], "cn-field-label-card"
          assert_equal "Kubernetes", card.at_css("[data-slot=radio-group-card-title]").text
          assert_equal "Run GPU workloads on a K8s cluster.",
                       card.at_css("[data-slot=radio-group-card-description]").text
          # Text column first, radio pinned after it (upstream choice-card
          # order) - and the button stays INSIDE the label.
          assert card.at_css("button[role=radio][data-checked]"),
                 "the checked treatments key on data-checked inside the card label"
        end

        def test_card_description_is_optional_but_the_title_is_not
          card = doc(render_cards).css("label[data-slot=radio-group-card]").last

          assert_equal "Virtual Machine", card.at_css("[data-slot=radio-group-card-title]").text
          assert_nil card.at_css("[data-slot=radio-group-card-description]")

          assert_raises(ArgumentError, "card without label: must teach") do
            render_inline(Component.new(name: "x", label: "X")) do |group|
              group.with_item(value: "a", variant: :card)
            end
          end
        end

        # -- an item's description ------------------------------------------------

        # A group of one item, given the item's options, as markup.
        def one_item(**item)
          render_inline(Component.new(name: "ship", label: "Shipping", id: "ship")) do |group|
            group.with_item(value: "standard", **item)
          end.to_html
        end

        # The row that one item renders: the group's first child.
        def item_row(**)
          doc(one_item(label: "Standard", **)).at_css('[data-slot="radio-group"]').element_children.first
        end

        # The description is a line of its own under the label: the
        # label's sibling, outside it, which the radio names.
        def test_a_description_renders_beside_the_label_and_the_radio_names_it
          row = item_row(description: "Arrives in 5 to 7 business days")
          text = row.at_css("p")
          label = row.at_css("label")

          assert_equal %w[button input label p], row.element_children.map(&:name)
          assert_equal({ "class" => Style.css(:row_described) }, row.to_h)
          assert_equal({ "id" => "ship-standard-description", "data-slot" => "radio-group-item-description",
                         "class" => Style.css(:item_description) }, text.to_h)
          assert_equal "Arrives in 5 to 7 business days", text.text
          assert_equal "ship-standard-description", row.at_css("button")["aria-describedby"]
          assert_equal %w[Standard ship-standard], [label.text, label["for"]]
        end

        # A caller who names no description gets the row the group always
        # rendered: the same bytes as one who names a blank one, with no
        # part, class or attribute of a description anywhere.
        def test_an_item_with_no_description_renders_the_row_it_always_did
          untold, *told = [{}, { description: nil }, { description: " " }].map do |given|
            one_item(label: "Standard", **given)
          end
          row = doc(untold).at_css('[data-slot="radio-group"]').element_children.first

          assert_equal [untold, untold], told
          assert_equal({ "class" => Style.css(:row) }, row.to_h)
          assert_equal %w[button input label], row.element_children.map(&:name)
          assert_equal %w[type role id class data-slot data-poetry-collection-item data-value aria-checked
                          data-unchecked tabindex data-action], row.at_css("button").keys
          assert_empty doc(untold).css('[data-slot="radio-group-item-description"], [aria-describedby]')
        end

        # An item with neither a label nor a description is the dot alone,
        # the group's own child with its radio beside it.
        def test_an_item_with_no_label_and_no_description_is_the_dot_alone
          root = doc(one_item).at_css('[data-slot="radio-group"]')

          assert_equal %w[button input], root.element_children.map(&:name)
        end

        def test_a_description_with_no_label_to_sit_under_raises
          error = assert_raises(ArgumentError) { one_item(description: "Arrives tomorrow") }

          assert_includes error.message, "description: needs label:"
        end

        # Ids the caller names on the item stay, after the description's
        # own, however they are spelled; with no description they are all
        # the radio names.
        def test_ids_a_caller_names_on_the_item_follow_the_descriptions_own
          flat = item_row(description: "Soon", "aria-describedby": "note")
          nested = item_row(description: "Soon", aria: { describedby: "note terms" })
          alone = item_row("aria-describedby": "note")

          assert_equal(["ship-standard-description note", "ship-standard-description note terms", "note"],
                       [flat, nested, alone].map { |row| row.at_css("button")["aria-describedby"] })
        end

        def test_the_descriptions_id_follows_an_id_given_to_the_item
          row = item_row(id: "fast", description: "Soon")
          radio = row.at_css("button")

          assert_equal %w[fast fast-description fast-description fast],
                       [radio["id"], radio["aria-describedby"], row.at_css("p")["id"], row.at_css("label")["for"]]
        end

        # Beside a disabled radio the description is the same line, at its
        # own strength: it is where a form says why.
        def test_a_disabled_items_description_is_the_line_any_item_has
          row = item_row(description: "Not offered for this address", disabled: true)

          assert row.at_css("button").key?("disabled")
          assert_equal [Style.css(:row_described), Style.css(:item_description)],
                       [row["class"], row.at_css("p")["class"]]
        end

        # A card keeps its description inside its label, as part of its
        # name: no line of its own, and nothing for the radio to name.
        def test_a_cards_description_stays_inside_the_card
          fragment = doc(render_cards)
          card = fragment.at_css("label[data-slot=radio-group-card]")

          assert_empty fragment.css('[data-slot="radio-group-item-description"], [aria-describedby]')
          assert_equal %w[div button input], card.element_children.map(&:name)
          assert_equal({ "data-slot" => "radio-group-card-description", "class" => Style.css(:card_description) },
                       card.at_css("p").to_h)
        end

        # -- the previews, each held to what it shows -------------------------------

        # Each radio of a preview: its value, its label's words, whether
        # it is chosen and whether it is disabled.
        def radios(fragment)
          fragment.css('[data-slot="radio-group-item"]').map do |item|
            label = fragment.at_css(%(label[for="#{item["id"]}"]))
            [item["data-value"], label.text, item["aria-checked"], item.key?("disabled")]
          end
        end

        # What a preview's group says of itself: its name, the name its
        # radios post under, and whether it is required, invalid or
        # disabled.
        def group(fragment)
          root = fragment.at_css('[data-slot="radio-group"]')
          [root["aria-label"], fragment.css('input[type="radio"]').map { |input| input["name"] }.uniq,
           *root.to_h.values_at("aria-required", "aria-invalid", "aria-disabled")]
        end

        def test_the_default_preview_shows_three_densities_with_comfortable_chosen
          fragment = render_preview(:default, from: Preview)

          assert_equal [["default", "Default", "false", false], ["comfortable", "Comfortable", "true", false],
                        ["compact", "Compact", "false", false]], radios(fragment)
          assert_equal ["Density", %w[density], nil, nil, nil], group(fragment)
        end

        def test_the_none_checked_preview_shows_two_plans_and_chooses_neither
          fragment = render_preview(:none_checked, from: Preview)

          assert_equal [["monthly", "Monthly", "false", false], ["yearly", "Yearly", "false", false]], radios(fragment)
          assert_equal ["Plan", %w[plan], nil, nil, nil], group(fragment)
        end

        def test_the_disabled_item_preview_shows_free_chosen_and_pro_disabled_between_two_others
          fragment = render_preview(:disabled_item, from: Preview)

          assert_equal [["free", "Free", "true", false], ["pro", "Pro (unavailable)", "false", true],
                        ["enterprise", "Enterprise", "false", false]], radios(fragment)
          assert_equal ["Tier", %w[tier], nil, nil, nil], group(fragment)
        end

        def test_the_disabled_group_preview_shows_yearly_chosen_in_a_group_that_is_disabled
          fragment = render_preview(:disabled_group, from: Preview)

          assert_equal [["monthly", "Monthly", "false", true], ["yearly", "Yearly", "true", true]], radios(fragment)
          assert_equal ["Plan", %w[plan], nil, nil, "true"], group(fragment)
        end

        def test_the_invalid_preview_shows_a_required_group_that_says_invalid_with_each_of_its_radios
          fragment = render_preview(:invalid, from: Preview)

          assert_equal [["monthly", "Monthly", "false", false], ["yearly", "Yearly", "false", false]], radios(fragment)
          assert_equal ["Plan", %w[plan], "true", "true", nil], group(fragment)
          assert_equal 2, fragment.css('[data-slot="radio-group-item"][aria-invalid="true"]').size
        end

        def test_the_choice_cards_preview_shows_two_cards_each_with_its_description_and_kubernetes_chosen
          fragment = render_preview(:choice_cards, from: Preview)
          cards = fragment.css('[data-slot="radio-group-card"]').map do |card|
            [card.at_css('[data-slot="radio-group-item"]')["data-value"],
             card.at_css('[data-slot="radio-group-card-title"]').text,
             card.at_css('[data-slot="radio-group-card-description"]').text,
             card.at_css('[data-slot="radio-group-item"]')["aria-checked"]]
          end

          assert_equal [["kubernetes", "Kubernetes", "Run GPU workloads on a K8s cluster.", "true"],
                        ["vm", "Virtual Machine", "Access a cluster to run GPU workloads.", "false"]], cards
          assert_equal ["Compute environment", %w[compute], nil, nil, nil], group(fragment)
          assert_includes fragment.at_css('[data-slot="radio-group"]')["class"].split, "w-80"
        end

        def test_the_horizontal_layout_preview_shows_three_alignments_flowing_in_a_row
          fragment = render_preview(:horizontal_layout, from: Preview)

          assert_equal [["left", "Left", "true", false], ["center", "Center", "false", false],
                        ["right", "Right", "false", false]], radios(fragment)
          assert_equal ["Alignment", %w[align], nil, nil, nil], group(fragment)
          assert_includes fragment.at_css('[data-slot="radio-group"]')["class"].split, "grid-flow-col"
        end

        # The field's label is for the group and its hint is what the
        # group names: the wiring a form builder's field hands out.
        def test_the_in_a_field_preview_shows_a_required_group_under_its_fields_label_named_by_the_hint
          fragment = render_preview(:in_a_field, from: Preview)
          field = fragment.at_css('[data-slot="field"]')
          root = field.at_css('[data-slot="radio-group"]')
          label = field.at_css('[data-slot="field-label"]')
          hint = field.at_css('[data-slot="field-description"]')

          assert_equal [["monthly", "Monthly", "true", false], ["yearly", "Yearly", "false", false]], radios(fragment)
          assert_equal ["Plan", %w[plan], "true", nil, nil], group(fragment)
          assert_equal %w[Plan preview-plan], [label.text.strip, label["for"]]
          assert_equal ["You can change this anytime.", "preview-plan-hint", "preview-plan-hint", "preview-plan"],
                       [hint.text.strip, hint["id"], root["aria-describedby"], root["id"]]
        end

        # The preview line by line: three shipping speeds, each with the
        # line under it, Standard chosen and Overnight disabled, in a
        # narrow group so the longest line wraps.
        def test_the_with_descriptions_preview_shows_three_speeds_each_described
          fragment = render_preview(:with_descriptions, from: Preview)
          root = fragment.at_css('[data-slot="radio-group"]')
          said = root.element_children.map do |row|
            item = row.at_css('[data-slot="radio-group-item"]')
            description = row.at_css('[data-slot="radio-group-item-description"]')
            [item["data-value"], row.at_css("label").text, description.text, item["aria-checked"],
             item.key?("disabled")]
          end

          assert_equal [["standard", "Standard", "Arrives in 5 to 7 business days at no extra cost.", "true", false],
                        ["express", "Express", "Arrives in 2 to 3 business days.", "false", false],
                        ["overnight", "Overnight", "Not offered for this address.", "false", true]], said
          assert_equal ["Shipping", %w[shipping], true],
                       [root["aria-label"], fragment.css("input").map { |input| input["name"] }.uniq,
                        root["class"].split.include?("w-80")]
        end

        def test_unknown_item_variant_teaches
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(name: "x", label: "X")) do |group|
              group.with_item(value: "a", label: "A", variant: :tile)
            end
          end

          assert_includes error.message, "known: default, card"
        end

        def test_a_group_says_only_what_it_is_and_its_valid_items_are_not_marked_invalid
          root = doc(render_inline(Component.new(name: "plan", label: " ", "aria-labelledby": "plan-label")) do |group|
            group.with_item(value: "monthly", label: "Monthly")
          end.to_html).css('[data-slot="radio-group"]').first

          assert_empty(%w[aria-required aria-label aria-invalid aria-disabled data-disabled].select do |name|
            root.key?(name)
          end)
          item = root.at_css('[data-slot="radio-group-item"]')

          assert_empty(%w[aria-invalid disabled data-disabled].select { |name| item.key?(name) })
        end

        def test_a_group_is_named_by_a_label_or_by_any_spelling_of_an_aria_name
          names = [{ label: "Plan" }, { "aria-label": "Plan" }, { "aria-labelledby": "plan-label" },
                   { aria: { label: "Plan" } }, { aria: { labelledby: "plan-label" } }]

          names.each do |given|
            html = render_inline(Component.new(name: "plan", **given)) do |group|
              group.with_item(value: "a", label: "A")
            end

            refute_nil html.at_css('[role="radiogroup"]'), given.inspect
          end
          assert_raises(ArgumentError) do
            render_inline(Component.new(name: "plan", label: " ")) { |group| group.with_item(value: "a", label: "A") }
          end
        end

        # With nothing chosen nothing is checked, an item whose value is blank included.
        def test_a_group_with_no_value_checks_no_item
          root = render_inline(Component.new(name: "plan", label: "Plan")) do |group|
            group.with_item(value: "", label: "None")
            group.with_item(value: "monthly", label: "Monthly")
          end

          assert_equal(%w[false false], root.css('[data-slot="radio-group-item"]').map { |item| item["aria-checked"] })
        end

        def test_the_controller_is_told_the_value_only_when_there_is_one
          attribute = "data-poetry--core--radio-group-value-value"
          chosen = doc(render_group(value: :yearly)).css('[data-slot="radio-group"]').first
          open = doc(render_group).css('[data-slot="radio-group"]').first

          assert_equal ["yearly", false], [chosen[attribute], open.key?(attribute)]
        end
      end
    end
  end
end
