# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Tree
      # The flat treegrid: what each row says about its depth, its place,
      # whether it is open, hidden or disabled, and which row takes Tab.
      class ComponentTest < ViewComponent::TestCase
        FILES = lambda do |tree|
          tree.with_item(text: "src") do |src|
            src.with_item(text: "app", expanded: true) { |app| app.with_item(text: "deep.rb") }
            src.with_item(text: "lib.rb", href: "/lib")
          end
          tree.with_item(text: "docs", value: "d", expanded: true) do |docs|
            docs.with_item(text: "intro.md", href: "/intro", disabled: true)
            docs.with_item(text: "leaf", expanded: true)
          end
          tree.with_item(text: "README", href: "/readme")
        end

        # A docs sidebar: the current page sits in a closed section of an
        # open one.
        NAV = lambda do |tree|
          tree.with_item(text: "guides", href: "/guides", expanded: true) do |guides|
            guides.with_item(text: "forms", href: "/forms") do |forms|
              forms.with_item(text: "inputs", href: "/inputs", current: true)
              forms.with_item(text: "selects", href: "/selects")
            end
            guides.with_item(text: "theming", href: "/theming")
          end
          tree.with_item(text: "api") { |api| api.with_item(text: "tree", href: "/tree") }
        end

        # -- the grid ----------------------------------------------------------------

        def test_the_root_is_a_named_treegrid_and_keeps_the_callers_class
          root = tree(class: "mt-2").at_css('[data-slot="tree"]')

          assert_equal %w[treegrid Files], root.to_h.values_at("role", "aria-label")
          assert_includes root["class"].split, "mt-2"
        end

        def test_a_blank_label_is_refused_by_name
          error = assert_raises(ArgumentError) { tree(label: " ") }

          assert_equal "Tree requires label: (the treegrid's accessible name)", error.message
        end

        def test_a_tree_with_no_item_holds_one_row_that_says_so
          empty = render_inline(Component.new(label: "Files"))

          assert_equal [1, I18n.t("poetry.tree.empty")], [rows(empty).size, empty.text.strip]
        end

        # -- the rows -----------------------------------------------------------------

        def test_rows_are_flat_siblings_in_reading_order_with_ids_of_their_own
          rendered = tree
          found = rows(rendered)
          id = found.first["id"][/\Apoetry-tree-\h+/]

          assert_equal(%w[src app deep.rb lib.rb d intro.md leaf README], found.map { |row| row["data-value"] })
          assert_match(/\Apoetry-tree-\h+-item-0\z/, found.first["id"])
          assert_equal((0..7).map { |index| "#{id}-item-#{index}" }, found.map { |row| row["id"] })
          assert_equal([rendered.at_css('[data-slot="tree"]')], found.map(&:parent).uniq)
        end

        def test_each_row_says_its_depth_its_place_and_how_many_share_it
          found = rows(tree)

          assert_equal([%w[1 1 3], %w[2 1 2], %w[3 1 1], %w[2 2 2], %w[1 2 3], %w[2 1 2], %w[2 2 2], %w[1 3 3]],
                       found.map { |row| row.to_h.values_at("aria-level", "aria-posinset", "aria-setsize") })
          assert_equal(%w[1 2 3 2 1 2 2 1], found.map { |row| row["data-level"] })
          assert_equal(found.map { |row| "--poetry-tree-level: #{row["aria-level"]}" }, found.map do |row|
            row["style"]
          end)
        end

        def test_only_the_first_row_takes_tab
          assert_equal(["0", *["-1"] * 7], rows(tree).map { |row| row["tabindex"] })
        end

        def test_a_parent_says_whether_it_is_open_and_a_leaf_says_nothing_even_when_told_it_is
          said = rows(tree).to_h { |row| [row["data-value"], [row["aria-expanded"], row.key?("data-expanded")]] }

          assert_equal [["false", false], ["true", true], ["true", true]], said.values_at("src", "app", "d")
          assert_equal [[nil, false]], said.values_at("deep.rb", "lib.rb", "intro.md", "leaf", "README").uniq
        end

        def test_rows_under_a_closed_ancestor_are_hidden_however_open_their_parent
          hidden = rows(tree).select { |row| row.key?("hidden") }

          assert_equal(%w[app deep.rb lib.rb], hidden.map { |row| row["data-value"] })
        end

        def test_a_disabled_row_says_so_twice_and_is_no_link
          rendered = tree
          disabled = rendered.css("[data-disabled]")

          assert_equal(%w[intro.md], disabled.map { |row| row["data-value"] })
          assert_equal(%w[intro.md], rendered.css('[aria-disabled="true"]').map { |row| row["data-value"] })
          assert_equal "span", disabled.first.at_css('[data-slot="tree-item-label"]').name
        end

        def test_a_row_with_an_href_is_a_link_that_takes_no_tab
          links = tree.css('a[data-slot="tree-item-label"]')

          assert_equal([%w[/lib -1 lib.rb], %w[/readme -1 README]],
                       links.map { |link| [link["href"], link["tabindex"], link.text] })
        end

        # -- the chevron ----------------------------------------------------------------

        def test_only_a_parent_has_a_chevron_and_it_says_what_a_press_will_do
          toggles = tree.css('[data-slot="tree-item-toggle"]')
          expand, collapse = I18n.t(%w[poetry.tree.expand poetry.tree.collapse])

          assert_equal([expand, collapse, collapse], toggles.map { |toggle| toggle["aria-label"] })
          assert_equal([[expand, collapse]],
                       toggles.map { |toggle| toggle.to_h.values_at("data-expand-label", "data-collapse-label") }.uniq)
        end

        def test_a_chevron_never_takes_tab_and_is_named_with_its_rows_label
          rendered = tree
          row = rows(rendered).first["id"]
          toggle = rendered.at_css('[data-slot="tree-item-toggle"]')

          assert_equal ["button", "-1", "#{row}-toggle", "#{row}-toggle #{row}-label"],
                       toggle.to_h.values_at("type", "tabindex", "id", "aria-labelledby")
        end

        # -- the names ------------------------------------------------------------------

        # Left to its content, a parent row's name took in its chevron's name
        # (which named itself and the row again): "Collapse Collapse docs".
        # Each row is named by its label alone, link rows and disabled rows
        # included, and the chevron by its word and that label.
        def test_every_row_is_named_by_its_label_alone
          rendered = tree

          named = rows(rendered).map do |row|
            [row["data-value"], *row["aria-labelledby"].split.map { |id| rendered.at_css("##{id}").text }]
          end

          assert_equal [%w[src src], %w[app app], %w[deep.rb deep.rb], %w[lib.rb lib.rb], %w[d docs],
                        %w[intro.md intro.md], %w[leaf leaf], %w[README README]], named
        end

        def test_a_rows_label_is_its_link_or_its_text_and_carries_the_id_it_is_named_by
          rendered = tree
          labels = rows(rendered).map do |row|
            label = row.at_css('[data-slot="tree-item-label"]')
            [label.name, label["id"] == "#{row["id"]}-label" && label["id"] == row["aria-labelledby"]]
          end

          assert_equal [["span", true], ["span", true], ["span", true], ["a", true], ["span", true],
                        ["span", true], ["span", true], ["a", true]], labels
        end

        def test_a_chevron_reads_its_word_then_the_rows_label
          rendered = tree
          expand, collapse = I18n.t(%w[poetry.tree.expand poetry.tree.collapse])

          names = rendered.css('[data-slot="tree-item-toggle"]').map do |toggle|
            toggle["aria-labelledby"].split.map do |id|
              node = rendered.at_css("##{id}")
              node == toggle ? toggle["aria-label"] : node.text
            end.join(" ")
          end

          assert_equal ["#{expand} src", "#{collapse} app", "#{collapse} docs"], names
        end

        def test_no_row_and_no_chevron_is_named_by_a_row
          rendered = tree
          row_ids = rows(rendered).map { |row| row["id"] }
          references = rendered.css("[aria-labelledby]").flat_map { |node| node["aria-labelledby"].split }

          assert_empty references & row_ids
        end

        # -- the current page -------------------------------------------------------------

        def test_a_tree_with_no_current_row_marks_none
          assert_empty tree.css("[aria-current], [data-current], [data-current-ancestor]")
        end

        def test_the_current_rows_label_says_it_is_the_page_and_no_other_node_says_anything
          rendered = tree(&NAV)

          assert_equal([%w[tree-item-label inputs page]], rendered.css("[aria-current]").map do |node|
            [node["data-slot"], node.text, node["aria-current"]]
          end)
          assert_equal(%w[inputs], rendered.css("[data-current]").map { |row| row["data-value"] })
          assert_equal "", rendered.at_css("[data-current]")["data-current"]
        end

        def test_a_current_row_that_is_no_link_says_so_on_its_text
          rendered = tree do |files|
            files.with_item(text: "draft", current: true)
            files.with_item(text: "locked", href: "/locked", disabled: true, current: true)
          end

          assert_equal([%w[span page], %w[span page]], rendered.css('[data-slot="tree-item-label"]').map do |label|
            [label.name, label["aria-current"]]
          end)
        end

        def test_every_row_above_the_current_one_holds_it_and_no_other_row_does
          rendered = tree(&NAV)

          assert_equal(%w[guides forms], rendered.css("[data-current-ancestor]").map { |row| row["data-value"] })
          assert_equal [""], rendered.css("[data-current-ancestor]").map { |row| row["data-current-ancestor"] }.uniq
        end

        def test_tab_lands_on_the_closed_row_that_hides_the_current_one
          assert_equal(%w[-1 0 -1 -1 -1 -1 -1], rows(tree(&NAV)).map { |row| row["tabindex"] })
        end

        def test_tab_lands_on_a_closed_first_row_that_holds_the_current_one
          rendered = tree do |files|
            files.with_item(text: "guides") { |guides| guides.with_item(text: "inputs", current: true) }
            files.with_item(text: "api")
          end

          assert_equal(%w[0 -1 -1], rows(rendered).map { |row| row["tabindex"] })
        end

        def test_tab_lands_on_the_current_row_when_every_row_above_it_is_open
          rendered = tree do |files|
            files.with_item(text: "guides", expanded: true) do |guides|
              guides.with_item(text: "forms", expanded: true) { |forms| forms.with_item(text: "inputs", current: true) }
            end
          end

          assert_equal(%w[-1 -1 0], rows(rendered).map { |row| row["tabindex"] })
        end

        def test_with_two_current_rows_tab_lands_on_the_first
          rendered = tree do |files|
            files.with_item(text: "a")
            files.with_item(text: "b", current: true)
            files.with_item(text: "c", current: true)
          end

          assert_equal(%w[-1 0 -1], rows(rendered).map { |row| row["tabindex"] })
        end

        def test_the_current_row_and_the_rows_holding_it_add_their_classes_and_no_other_row_does
          classes = rows(tree(&NAV)).to_h { |row| [row["data-value"], row["class"]] }
          holding = Style.css(:item, class: Style.css(:current_ancestor))

          assert_equal Style.css(:item, class: Style.css(:current)), classes["inputs"]
          assert_equal [holding, holding], classes.values_at("guides", "forms")
          assert_equal [Style.css(:item)], classes.values_at("selects", "theming", "api", "tree").uniq
        end

        def test_a_current_row_that_holds_another_adds_both_classes
          both = tree do |files|
            files.with_item(text: "a", current: true, expanded: true) { |a| a.with_item(text: "b", current: true) }
          end

          assert_equal Style.css(:item, class: "#{Style.css(:current)} #{Style.css(:current_ancestor)}"),
                       rows(both).first["class"]
        end

        # A host kit that brings its own CSS reads the marks from the BEM
        # classes, and a row with none keeps the item's class alone.
        class HostTree < Component
          css_mode :bem
        end

        def test_a_host_with_its_own_css_reads_the_marks_from_its_classes
          # A subclass names its own slots, so its rows are found by role.
          classes = render_inline(HostTree.new(label: "Docs"), &NAV).css('[role="row"]').to_h do |row|
            [row["data-value"], row["class"]]
          end

          assert_match(/\A(\S+)__item \1__current\z/, classes["inputs"])
          assert_match(/\A(\S+)__item \1__current_ancestor\z/, classes["forms"])
          assert_match(/\A\S+__item\z/, classes["theming"])
        end

        # -- selection --------------------------------------------------------------------

        # Folders a person selects from: an open one, a closed one that
        # hides a row, a disabled row, and a value that is a number.
        FOLDERS = lambda do |tree|
          tree.with_item(text: "Documents", value: "documents", expanded: true) do |documents|
            documents.with_item(text: "Report", value: "report")
            documents.with_item(text: "Budget", value: "budget", href: "/budget")
            documents.with_item(text: "Contract", value: "contract", disabled: true)
          end
          tree.with_item(text: "Archive", value: "archive") { |old| old.with_item(text: "Last year", value: 2024) }
          tree.with_item(text: "Notes", value: "notes")
        end

        TREE = "poetry--core--tree"
        WIRING = "keydown->#{TREE}#keydown click->#{TREE}#press".freeze

        def test_a_tree_that_selects_nothing_carries_none_of_it
          [{}, { selection_mode: :none }, { selection_mode: nil }, { selection_name: "file_ids" }].each do |given|
            rendered = tree(**given)
            root = rendered.at_css('[data-slot="tree"]')

            assert_equal %w[class data-slot data-component data-controller data-action role aria-label],
                         root.attribute_nodes.map(&:name), given.inspect
            assert_equal WIRING, root["data-action"]
            assert_empty rendered.css("[aria-selected], [data-selected], [data-selected-above], [data-selected-below]")
            assert_empty rendered.css('[role="checkbox"], input, [data-slot="tree-item-checkbox"]')
            assert_equal([%w[button span], %w[button span], %w[span span], %w[span a], %w[button span], %w[span span],
                          %w[span span], %w[span a]],
                         rows(rendered).map { |row| row.at_css('[role="gridcell"]').element_children.map(&:name) })
            assert_equal [Style.css(:item)], rows(rendered).map { |row| row["class"] }.uniq
          end
        end

        def test_the_selection_modes_are_none_single_and_multiple_and_any_other_is_refused
          error = assert_raises(ArgumentError) { tree(selection_mode: :many) }

          assert_equal %i[none single multiple], Component::SELECTION_MODES
          assert_includes error.message, "selection_mode: :many is not one of :none, :single, :multiple"
        end

        def test_a_selecting_tree_says_its_mode_and_only_one_that_takes_several_says_so_to_assistive_technology
          said = %w[single multiple].to_h do |mode|
            root = folders(selection_mode: mode).at_css('[data-slot="tree"]')
            [mode, root.to_h.values_at("data-selection-mode", "aria-multiselectable")]
          end

          assert_equal({ "single" => ["single", nil], "multiple" => %w[multiple true] }, said)
        end

        def test_a_selecting_tree_hears_its_boxes_and_a_morph_and_one_that_takes_several_carries_the_count_template
          heard = "#{WIRING} poetry:checkbox:change->#{TREE}#selected turbo:morph-element->#{TREE}#refresh"
          template = "%{count} selected" # rubocop:disable Style/FormatStringToken
          wired = %i[single multiple].to_h do |mode|
            root = folders(selection_mode: mode).at_css('[data-slot="tree"]')
            [mode, root.to_h.values_at("data-action", "data-#{TREE}-selected-label-value")]
          end

          assert_equal({ single: [heard, nil], multiple: [heard, template] }, wired)
          assert_equal template, I18n.t("poetry.tree.selected_count")
        end

        def test_every_row_that_can_be_selected_says_whether_it_is_and_a_disabled_row_only_when_it_is
          said = lambda do |rendered|
            rows(rendered).to_h { |row| [row["data-value"], [row["aria-selected"], row.key?("data-selected")]] }
          end

          assert_equal({ "documents" => ["false", false], "report" => ["true", true], "budget" => ["false", false],
                         "contract" => [nil, false], "archive" => ["false", false], "2024" => ["true", true],
                         "notes" => ["false", false] }, said.call(folders(selected: %w[report 2024])))
          assert_equal [["true", true], "true", ""],
                       [said.call(folders(selected: "contract"))["contract"],
                        *folders(selected: "contract").at_css('[data-value="contract"]').to_h
                                                      .values_at("aria-disabled", "data-selected")]
        end

        def test_selected_takes_the_posted_list_as_it_comes_and_ignores_what_names_no_row
          picked = ->(given) { values(folders(selected: given).css("[data-selected]")) }

          assert_equal [%w[report notes], %w[2024], %w[notes], [], [], %w[budget]],
                       [picked.call(%w[notes report]), picked.call([2024]), picked.call(:notes), picked.call(nil),
                        picked.call([]), picked.call(%w[gone budget gone])]
        end

        def test_a_tree_that_takes_one_row_selects_the_first_value_that_names_a_row
          picked = ->(given) { values(folders(selection_mode: :single, selected: given).css("[data-selected]")) }

          assert_equal [%w[notes], %w[budget], %w[report], []],
                       [picked.call(%w[notes report]), picked.call(%w[gone budget notes]), picked.call("report"),
                        picked.call(%w[gone])]
        end

        def test_a_selecting_row_adds_the_selectable_class_after_its_marks_and_only_there
          selecting = tree(selection_mode: :multiple) do |files|
            files.with_item(text: "a", value: "a", current: true, expanded: true) do |a|
              a.with_item(text: "b", value: "b", current: true)
            end
            files.with_item(text: "c", value: "c")
          end
          marks = "#{Style.css(:current)} #{Style.css(:current_ancestor)} #{Style.css(:selectable)}"

          assert_equal([Style.css(:item, class: marks),
                        Style.css(:item, class: "#{Style.css(:current)} #{Style.css(:selectable)}"),
                        Style.css(:item, class: Style.css(:selectable))], rows(selecting).map { |row| row["class"] })
          refute_equal Style.css(:item), Style.css(:item, class: Style.css(:selectable))
        end

        # -- the runs ---------------------------------------------------------------------

        SIDES = %w[above below].freeze

        # Which side of each row the run it stands in continues on.
        def runs(rendered)
          rows(rendered).to_h do |row|
            [row["data-value"], SIDES.select { |side| row.key?("data-selected-#{side}") }.join(" ")]
          end
        end

        def test_two_selected_rows_that_show_one_above_the_other_are_marked_and_a_row_between_three_twice
          marked = runs(folders(selected: %w[documents report budget notes]))

          assert_equal({ "documents" => "below", "report" => "above below", "budget" => "above", "contract" => "",
                         "archive" => "", "2024" => "", "notes" => "" }, marked)
          assert_equal ["", ""], folders(selected: %w[documents report]).at_css('[data-value="report"]').to_h
                                                                        .values_at("data-selected",
                                                                                   "data-selected-above")
        end

        def test_a_run_crosses_the_rows_a_closed_parent_hides_and_a_hidden_row_stands_in_none
          marked = runs(folders(selected: %w[archive 2024 notes]))

          assert_equal(["below", "", "above"], marked.values_at("archive", "2024", "notes"))
        end

        def test_a_disabled_row_rendered_selected_joins_a_run_and_an_unselected_row_breaks_one
          assert_equal(["below", "above", "", ""],
                       runs(folders(selected: %w[budget contract notes])).values_at("budget", "contract", "archive",
                                                                                    "notes"))
        end

        def test_a_tree_that_takes_one_row_marks_no_run
          assert_equal [""], runs(folders(selection_mode: :single, selected: %w[report budget])).values.uniq
        end

        # -- the boxes --------------------------------------------------------------------

        def test_every_row_of_a_selecting_tree_starts_with_its_box_and_the_boxes_input
          rendered = folders
          cells = rows(rendered).map { |row| row.at_css('[role="gridcell"]').element_children }

          assert_equal([%w[button input button span], %w[button input span span], %w[button input span a],
                        %w[button input span span], %w[button input button span], %w[button input span span],
                        %w[button input span span]], cells.map { |cell| cell.map(&:name) })
          assert_equal([%w[tree-item-checkbox checkbox-input]],
                       cells.map { |cell| cell.first(2).map { |node| node["data-slot"] } }.uniq)
          assert_equal 7, rendered.css('[role="checkbox"]').size
        end

        def test_a_box_takes_no_tab_and_is_named_by_its_word_and_its_rows_label
          rendered = folders
          row = rows(rendered)[1]
          box = row.at_css('[data-slot="tree-item-checkbox"]')
          named = box["aria-labelledby"].split.map do |id|
            node = rendered.at_css("##{id}")
            node == box ? box["aria-label"] : node.text
          end

          assert_equal ["#{row["id"]}-checkbox", "-1", "button", "checkbox",
                        "#{row["id"]}-checkbox #{row["id"]}-label"],
                       box.to_h.values_at("id", "tabindex", "type", "role", "aria-labelledby")
          assert_equal [I18n.t("poetry.tree.select"), "Report"], named
          assert_equal "Select", I18n.t("poetry.tree.select")
        end

        def test_a_box_keeps_focus_on_its_row_and_its_press_area_to_itself
          box = folders.at_css('[data-slot="tree-item-checkbox"]')

          assert_equal "pointerdown->#{TREE}#selectStart click->poetry--core--checked#toggle", box["data-action"]
          assert_includes box["class"].split, "after:inset-0"
          assert_empty box["class"].split & %w[after:-inset-x-3 after:-inset-y-2]
          assert_includes Checkbox::Style.css.split, "after:-inset-x-3", "the Checkbox's own area is the wider one"
        end

        def test_a_box_is_checked_where_its_row_is_selected
          boxes = folders(selected: %w[report 2024]).css('[data-slot="tree-item-checkbox"]')

          assert_equal(%w[false true false false false true false], boxes.map { |box| box["aria-checked"] })
          assert_equal([false, true, false, false, false, true, false], boxes.map { |box| box.key?("data-checked") })
        end

        def test_each_box_posts_its_rows_value_under_the_name_given_and_nothing_when_unchecked
          rendered = folders(selection_name: "file_ids", selected: %w[report 2024])
          inputs = rendered.css("input")

          assert_equal(%w[documents report budget contract archive 2024 notes], inputs.map { |input| input["value"] })
          assert_equal [%w[checkbox file_ids[]]], inputs.map { |input| input.to_h.values_at("type", "name") }.uniq
          assert_equal(%w[report 2024], inputs.select { |input| input.key?("checked") }.map { |input| input["value"] })
          assert_equal(rows(rendered).map { |row| "#{row["id"]}-checkbox-input" }, inputs.map { |input| input["id"] })
        end

        def test_the_field_is_selected_unless_named_and_a_tree_that_takes_one_row_posts_one_value
          names = lambda do |**given|
            folders(**given).css('input[type="checkbox"]').map { |input| input["name"] }.uniq
          end

          assert_equal [%w[selected[]], %w[selected], %w[plan], %w[plan[]]],
                       [names.call, names.call(selection_mode: :single),
                        names.call(selection_mode: :single, selection_name: "plan"), names.call(selection_name: "plan")]
        end

        def test_a_disabled_rows_box_is_disabled_and_so_posts_nothing_even_when_selected
          rendered = folders(selected: %w[contract])
          contract = rendered.at_css('[data-value="contract"]')
          box = contract.at_css('[data-slot="tree-item-checkbox"]')
          input = contract.at_css("input")

          assert_equal [true, "true", true, true], [box.key?("disabled"), box["aria-checked"], input.key?("disabled"),
                                                    input.key?("checked")]
          assert_equal 1, rendered.css("[disabled]").size / 2, "no other row's box or input is disabled"
        end

        # -- what a selecting tree refuses ------------------------------------------------------

        def test_a_selection_given_to_a_tree_that_does_not_select_is_refused
          given = [{ selected: %w[src] }, { selected: "gone" }, { selection_mode: :none, selected: [1] }]
          refused = given.map { |options| assert_raises(ArgumentError) { tree(**options) }.message }

          assert_equal ["Tree selected: needs selection_mode: :single or :multiple - a tree that does not select " \
                        "has no selection to put back"], refused.uniq
          assert tree(selected: nil) && tree(selected: [])
        end

        def test_an_item_with_no_value_is_refused_by_name_in_a_selecting_tree_alone
          unnamed = lambda do |**item|
            proc do |files|
              files.with_item(text: "Docs", value: "docs") { |docs| docs.with_item(text: "Intro", **item) }
            end
          end
          refused = [{}, { value: nil }, { value: "" }].map do |item|
            assert_raises(ArgumentError) { tree(selection_mode: :single, &unnamed.call(**item)) }.message
          end

          assert_equal ['Tree item "Intro" needs a value: - a selecting tree posts each selected row\'s value'],
                       refused.uniq
          assert_equal %w[docs Intro], values(rows(tree(&unnamed.call)))
          assert_equal %w[docs 0], values(rows(tree(selection_mode: :single, &unnamed.call(value: 0))))
        end

        def test_two_rows_with_one_value_are_refused_in_a_selecting_tree_alone
          twins = lambda do |*values|
            proc { |files| values.each_with_index { |value, at| files.with_item(text: "Row #{at}", value: value) } }
          end
          refused = [%w[a b a], ["b", "a", :a, "a"], [1, "1"]].map do |values|
            assert_raises(ArgumentError) { tree(selection_mode: :multiple, &twins.call(*values)) }.message
          end

          assert_equal(%w[a a 1].map do |value|
            "Tree items share the value #{value.inspect} - in a selecting tree each row posts a value of its own"
          end, refused)
          assert_equal %w[a b a], values(rows(tree(&twins.call("a", "b", "a"))))
          assert_equal 3, rows(tree(selection_mode: :multiple, &twins.call("a", "b", "c"))).size
        end

        def test_a_blank_label_is_refused_before_a_selection_is_looked_at
          error = assert_raises(ArgumentError) { tree(label: " ", selected: %w[src]) }

          assert_equal "Tree requires label: (the treegrid's accessible name)", error.message
        end

        # The previews are the docs' examples and the pictures' pages: each
        # row's text, whether it is open, hidden, the Tab stop, the page.
        def test_the_current_page_preview_shows_install_as_the_page_in_an_open_section
          assert_equal [["Getting started", "true", false, "-1", nil], ["Install", nil, false, "0", "page"],
                        ["Theming", nil, false, "-1", nil], ["Components", "false", false, "-1", nil],
                        ["Tree", nil, true, "-1", nil]],
                       shown(render_preview(:current_page, from: Preview))
        end

        def test_the_collapsed_preview_hides_install_under_the_row_that_takes_tab
          fragment = render_preview(:current_page_collapsed, from: Preview)

          assert_equal [["Getting started", "false", false, "0", nil], ["Install", nil, true, "-1", "page"],
                        ["Theming", nil, true, "-1", nil], ["Components", "false", false, "-1", nil],
                        ["Tree", nil, true, "-1", nil]],
                       shown(fragment)
          assert_equal(%w[start], fragment.css("[data-current-ancestor]").map { |row| row["data-value"] })
        end

        # Each row's value, whether it is selected and which way its run
        # continues: the pictures show a run of two, a row alone, a selected
        # row a closed parent hides, and a disabled row selected.
        def test_the_selection_preview_shows_a_run_a_row_alone_a_hidden_row_and_a_disabled_one
          fragment = render_preview(:selection, from: Preview)
          root = fragment.at_css('[data-slot="tree"]')

          marked = runs(fragment)
          said = rows(fragment).map { |row| [row["data-value"], row["aria-selected"], marked[row["data-value"]]] }

          assert_equal [["documents", "false", ""], ["report", "true", "below"], ["budget", "true", "above"],
                        ["contract", "false", ""], ["archive", "false", ""], ["archive-2024", "true", ""],
                        ["notes", "true", ""], ["shared", nil, ""], ["template", "true", ""]], said
          assert_equal %w[archive-2024], values(fragment.css('[data-slot="tree-item"][hidden]'))
          assert_equal %w[shared template], values(fragment.css("[data-disabled]"))
          assert_equal %w[multiple file_ids[]], [root["data-selection-mode"], fragment.at_css("input")["name"]]
        end

        def test_the_single_selection_preview_keeps_one_row_and_the_links_preview_selects_a_link_row
          single = render_preview(:single_selection, from: Preview)
          links = render_preview(:selection_with_links, from: Preview)

          assert_equal ["single", %w[team], %w[plan]],
                       [single.at_css('[data-slot="tree"]')["data-selection-mode"],
                        values(single.css("[data-selected]")), single.css("input").map { |input| input["name"] }.uniq]
          assert_equal [%w[install], %w[#install #theming]],
                       [values(links.css("[data-selected]")),
                        links.css('a[data-slot="tree-item-label"]').map { |link| link["href"] }]
        end

        # The selecting previews row by row, as the others above: Documents
        # is open over its three files and Archive closed over its one.
        def test_the_selection_preview_names_each_row_under_an_open_folder_and_a_closed_one
          assert_equal [["Documents", "true", false, "0", nil], ["Weekly Report", nil, false, "-1", nil],
                        ["Budget", nil, false, "-1", nil], ["Contract", nil, false, "-1", nil],
                        ["Archive", "false", false, "-1", nil], ["2024", nil, true, "-1", nil],
                        ["Notes.txt", nil, false, "-1", nil], ["Shared", nil, false, "-1", nil],
                        ["Template.docx", nil, false, "-1", nil]],
                       shown(render_preview(:selection, from: Preview))
        end

        def test_the_single_selection_preview_shows_personal_beside_business_open_over_its_two_plans
          fragment = render_preview(:single_selection, from: Preview)

          assert_equal [["Personal", nil, false, "0", nil], ["Business", "true", false, "-1", nil],
                        ["Team", nil, false, "-1", nil], ["Enterprise", nil, false, "-1", nil]], shown(fragment)
          assert_equal([%w[personal false], %w[business false], %w[team true], %w[enterprise false]],
                       rows(fragment).map { |row| row.to_h.values_at("data-value", "aria-selected") })
          assert_equal(%w[personal business team enterprise], fragment.css("input").map { |input| input["value"] })
        end

        def test_the_selection_with_links_preview_shows_its_section_open_over_two_link_rows_that_post_as_page_ids
          fragment = render_preview(:selection_with_links, from: Preview)

          assert_equal [["Getting started", "true", false, "0", nil], ["Install", nil, false, "-1", nil],
                        ["Theming", nil, false, "-1", nil]], shown(fragment)
          assert_equal([%w[start false], %w[install true], %w[theming false]],
                       rows(fragment).map { |row| row.to_h.values_at("data-value", "aria-selected") })
          assert_equal ["multiple", %w[page_ids[]]],
                       [fragment.at_css('[data-slot="tree"]')["data-selection-mode"],
                        fragment.css("input").map { |input| input["name"] }.uniq]
        end

        # The previews that select nothing: which folders are open, which
        # rows they hide, and the one row that is disabled.
        def test_the_default_preview_shows_docs_open_over_a_closed_folder_beside_another_and_a_file
          assert_equal [["docs", "true", false, "0", nil], ["guides", "false", false, "-1", nil],
                        ["intro.md", nil, true, "-1", nil], ["advanced.md", nil, true, "-1", nil],
                        ["README.md", nil, false, "-1", nil], ["src", "false", false, "-1", nil],
                        ["main.rb", nil, true, "-1", nil], ["LICENSE", nil, false, "-1", nil]],
                       shown(render_preview(:default, from: Preview))
        end

        def test_the_deeply_nested_preview_shows_two_levels_open_over_a_closed_third_and_one_disabled_row
          fragment = render_preview(:deeply_nested, from: Preview)

          assert_equal [["Engineering", "true", false, "0", nil], ["Platform", "true", false, "-1", nil],
                        ["Infra", "false", false, "-1", nil], ["On-call", nil, true, "-1", nil],
                        ["Product", nil, false, "-1", nil], ["Design", nil, false, "-1", nil]], shown(fragment)
          assert_equal %w[product], values(fragment.css("[data-disabled]"))
        end

        def test_the_with_links_preview_shows_an_open_section_over_two_rows_that_are_links
          fragment = render_preview(:with_links, from: Preview)

          assert_equal [["Getting started", "true", false, "0", nil], ["Install", nil, false, "-1", nil],
                        ["Theming", nil, false, "-1", nil]], shown(fragment)
          assert_equal([%w[Install #install], %w[Theming #theming]],
                       fragment.css('a[data-slot="tree-item-label"]').map { |link| [link.text, link["href"]] })
        end

        def test_the_empty_preview_shows_a_named_tree_with_one_row_that_says_it_holds_nothing
          fragment = render_preview(:empty, from: Preview)

          assert_equal ["Files", [I18n.t("poetry.tree.empty")]],
                       [fragment.at_css('[data-slot="tree"]')["aria-label"],
                        rows(fragment).map { |row| row.text.strip }]
        end

        private

        # A rendered tree of folders that selects: several rows unless told.
        def folders(**given)
          tree(selection_mode: :multiple, **given, &FOLDERS)
        end

        # Each row of a rendered tree as [text, aria-expanded, hidden,
        # tabindex, its label's aria-current].
        def shown(rendered)
          rows(rendered).map do |row|
            label = row.at_css('[data-slot="tree-item-label"]')
            [label.text, row["aria-expanded"], row.key?("hidden"), row["tabindex"], label["aria-current"]]
          end
        end

        # A rendered tree of files, or the block's.
        def tree(**given, &block)
          render_inline(Component.new(label: "Files", **given), &block || FILES)
        end

        # The rows of a rendered tree.
        def rows(rendered)
          rendered.css('[data-slot="tree-item"]')
        end

        # The values of rows.
        def values(found)
          found.map { |row| row["data-value"] }
        end
      end
    end
  end
end
