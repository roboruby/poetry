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

        def test_tab_passes_a_disabled_first_row_for_the_first_row_that_is_not
          rendered = tree do |files|
            files.with_item(text: "locked", disabled: true)
            files.with_item(text: "also locked", disabled: true)
            files.with_item(text: "open")
            files.with_item(text: "last")
          end

          assert_equal(%w[-1 -1 0 -1], rows(rendered).map { |row| row["tabindex"] })
        end

        def test_tab_passes_a_row_a_closed_parent_hides_on_its_way_to_one_that_is_not_disabled
          rendered = tree do |files|
            files.with_item(text: "locked", disabled: true) { |locked| locked.with_item(text: "inside") }
            files.with_item(text: "open")
          end

          assert_equal(%w[-1 -1 0], rows(rendered).map { |row| row["tabindex"] })
        end

        def test_tab_passes_a_current_row_that_is_disabled_and_a_disabled_row_that_holds_the_current_one
          current = tree do |files|
            files.with_item(text: "first")
            files.with_item(text: "here", current: true, disabled: true)
          end
          holding = tree do |files|
            files.with_item(text: "first")
            files.with_item(text: "section", disabled: true) do |section|
              section.with_item(text: "here", current: true)
            end
          end

          assert_equal(%w[0 -1], rows(current).map { |row| row["tabindex"] })
          assert_equal(%w[0 -1 -1], rows(holding).map { |row| row["tabindex"] })
        end

        def test_when_every_row_showing_is_disabled_the_first_row_still_takes_tab
          rendered = tree do |files|
            files.with_item(text: "locked", disabled: true)
            files.with_item(text: "also locked", disabled: true)
          end

          assert_equal(%w[0 -1], rows(rendered).map { |row| row["tabindex"] })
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

        # -- groups -----------------------------------------------------------------------

        # A library in two groups, with rows outside any group before and
        # after them. A closed folder ends the first group.
        LIBRARY = lambda do |tree|
          tree.with_item(text: "Home", value: "home")
          tree.with_group(heading: "Favourites") do |group|
            group.with_item(text: "Inbox", value: "inbox")
            group.with_item(text: "Drafts", value: "drafts") { |drafts| drafts.with_item(text: "Old", value: "old") }
          end
          tree.with_group(heading: "Folders") do |group|
            group.with_item(text: "Work", value: "work", expanded: true) do |work|
              work.with_item(text: "Reports", value: "reports")
              work.with_item(text: "Invoices", value: "invoices")
            end
            group.with_item(text: "Travel", value: "travel")
            group.with_item(text: "Notes", value: "notes")
          end
          tree.with_item(text: "Trash", value: "trash")
          tree.with_item(text: "Help", value: "help")
        end

        EVERY_ROW = %w[home inbox drafts old work reports invoices travel notes trash help].freeze

        def test_a_tree_with_no_group_carries_none_of_it
          rendered = tree

          assert_empty rendered.css('[data-slot="tree-group"], [data-slot="tree-group-heading"], [role="rowgroup"], ' \
                                    '[role="rowheader"]')
          assert_equal %w[row], rendered.css('[data-slot="tree"] > *').map { |node| node["role"] }.uniq
        end

        def test_groups_and_the_rows_beside_them_are_children_of_the_one_tree_in_the_order_written
          rendered = library

          assert_equal 1, rendered.css('[role="treegrid"]').size
          assert_equal(%w[tree-item tree-group tree-group tree-item tree-item],
                       rendered.css('[data-slot="tree"] > *').map { |node| node["data-slot"] })
          assert_equal(%w[Home Favourites Folders Trash Help], rendered.css('[data-slot="tree"] > *').map do |node|
            node.at_css('[data-slot="tree-item-label"], [role="rowheader"]').text
          end)
        end

        def test_a_group_is_a_rowgroup_named_by_its_heading_and_says_nothing_else
          rendered = library
          groups = rendered.css('[data-slot="tree-group"]')
          named = groups.map { |group| rendered.at_css("##{group["aria-labelledby"]}").text }

          assert_equal([%w[data-slot class role aria-labelledby]],
                       groups.map { |group| group.attribute_nodes.map(&:name) }.uniq)
          assert_equal([["rowgroup", Style.css(:group)]],
                       groups.map { |group| group.to_h.values_at("role", "class") }.uniq)
          assert_equal %w[Favourites Folders], named
        end

        def test_a_groups_heading_row_comes_first_and_is_no_row_of_the_trees
          headings = library.css('[data-slot="tree-group"]').map { |group| group.element_children.first }

          assert_equal [%w[data-slot class role]], headings.map { |heading| heading.attribute_nodes.map(&:name) }.uniq
          assert_equal [["tree-group-heading", "row", Style.css(:group_heading)]],
                       headings.map { |heading| heading.to_h.values_at("data-slot", "role", "class") }.uniq
          assert_equal([%w[span rowheader Favourites], %w[span rowheader Folders]], headings.map do |heading|
            heading.element_children.flat_map { |cell| [cell.name, cell["role"], cell.text] }
          end)
          assert_equal 2, library.css('[data-slot="tree-group-heading"]').size
        end

        def test_a_heading_is_found_by_an_id_that_counts_the_groups_from_zero_under_the_trees_own
          ids = ->(rendered) { rendered.css('[role="rowheader"]').map { |cell| cell["id"] } }
          unkeyed = library
          own = unkeyed.at_css('[data-slot="tree-item"]')["id"][/\Apoetry-tree-\h+/]

          assert_equal %w[lib-group-0-heading lib-group-1-heading], ids.call(library(id: "lib"))
          assert_equal ["#{own}-group-0-heading", "#{own}-group-1-heading"], ids.call(unkeyed)
          assert_equal(ids.call(unkeyed),
                       unkeyed.css('[data-slot="tree-group"]').map { |group| group["aria-labelledby"] })
        end

        def test_rows_keep_one_reading_order_and_one_count_of_ids_across_groups
          rendered = library(id: "lib")
          found = rows(rendered)

          assert_equal EVERY_ROW, values(found)
          assert_equal((0..10).map { |index| "lib-item-#{index}" }, found.map { |row| row["id"] })
          assert_equal((0..10).map { |index| "lib-item-#{index}-label" }, found.map { |row| row["aria-labelledby"] })
          assert_equal(%w[tree tree-group tree-group tree-group tree-group tree-group tree-group tree-group tree-group
                          tree tree], found.map { |row| row.parent["data-slot"] })
          assert_equal %w[inbox drafts old], values(rows(rendered.css('[data-slot="tree-group"]').first))
        end

        def test_depth_place_and_set_size_are_counted_within_each_group_and_each_run_outside_one
          said = rows(library).to_h do |row|
            [row["data-value"], row.to_h.values_at("aria-level", "aria-posinset", "aria-setsize").join(" ")]
          end

          assert_equal({ "home" => "1 1 1", "inbox" => "1 1 2", "drafts" => "1 2 2", "old" => "2 1 1",
                         "work" => "1 1 3", "reports" => "2 1 2", "invoices" => "2 2 2", "travel" => "1 2 3",
                         "notes" => "1 3 3", "trash" => "1 1 2", "help" => "1 2 2" }, said)
        end

        def test_a_closed_folder_hides_its_own_rows_and_none_of_the_group_after_it
          assert_equal %w[old], values(library.css('[data-slot="tree-item"][hidden]'))
        end

        def test_one_row_of_the_whole_tree_takes_tab_whichever_group_holds_it
          stops = ->(rendered) { values(rendered.css('[data-slot="tree-item"][tabindex="0"]')) }
          grouped = lambda do |**marked|
            tree do |files|
              files.with_group(heading: "One") do |one|
                one.with_item(text: "a")
                one.with_item(text: "b") { |b| b.with_item(text: "c", **marked.fetch(:c, {})) }
              end
              files.with_group(heading: "Two") { |two| two.with_item(text: "d", **marked.fetch(:d, {})) }
            end
          end

          assert_equal [%w[home], %w[a], %w[d], %w[b]],
                       [stops.call(library), stops.call(grouped.call), stops.call(grouped.call(d: { current: true })),
                        stops.call(grouped.call(c: { current: true }))]
          assert_equal 10, library.css('[data-slot="tree-item"][tabindex="-1"]').size
          assert_empty library.css('[data-slot="tree-group"][tabindex], [data-slot="tree-group-heading"][tabindex], ' \
                                   '[role="rowheader"][tabindex]')
        end

        def test_a_run_of_selected_rows_ends_at_a_groups_edge_and_at_a_row_outside_one
          marked = runs(library(selection_mode: :multiple,
                                selected: %w[home inbox drafts old work reports travel notes trash help]))

          assert_equal({ "home" => "", "inbox" => "below", "drafts" => "above", "old" => "", "work" => "below",
                         "reports" => "above", "invoices" => "", "travel" => "below", "notes" => "above",
                         "trash" => "below", "help" => "above" }, marked)
        end

        def test_selected_names_rows_in_any_group_and_a_tree_that_takes_one_row_keeps_the_first_value_given
          picked = ->(**given) { values(library(**given).css("[data-selected]")) }

          assert_equal [%w[inbox reports help], %w[notes], %w[old]],
                       [picked.call(selection_mode: :multiple, selected: %w[help gone reports inbox]),
                        picked.call(selection_mode: :single, selected: %w[gone notes inbox]),
                        picked.call(selection_mode: :single, selected: "old")]
        end

        def test_every_row_of_a_selecting_tree_holds_its_box_inside_a_group_as_outside_one
          rendered = library(selection_mode: :multiple, selection_name: "file_ids", selected: %w[reports])
          inputs = rendered.css("input")

          assert_equal(EVERY_ROW, inputs.map { |input| input["value"] })
          assert_equal [%w[file_ids[]], %w[reports]],
                       [inputs.map { |input| input["name"] }.uniq,
                        inputs.select { |input| input.key?("checked") }.map { |input| input["value"] }]
          assert_empty rendered.css('[data-slot="tree-group-heading"] [role="checkbox"], ' \
                                    '[data-slot="tree-group-heading"] input')
        end

        def test_a_group_with_no_heading_is_refused_by_name_before_its_rows_are_looked_at
          refused = [nil, "", " "].map do |heading|
            assert_raises(ArgumentError) { tree { |files| files.with_group(heading: heading) } }.message
          end

          assert_equal ["Tree group requires heading: (the group's accessible name)"], refused.uniq
          assert_raises(ArgumentError) { tree { |files| files.with_group { |group| group.with_item(text: "a") } } }
        end

        def test_a_group_with_no_item_is_refused_with_or_without_a_block
          empty = [proc { |files| files.with_group(heading: "Empty") },
                   proc { |files| files.with_group(heading: "Empty") { |_group| nil } },
                   proc do |files|
                     files.with_group(heading: "Full") { |group| group.with_item(text: "a") }
                     files.with_group(heading: "Empty") { |_group| nil }
                   end]
          refused = empty.map { |block| assert_raises(ArgumentError) { tree(&block) }.message }

          assert_equal ["Tree group requires at least one item"], refused.uniq
        end

        def test_a_selecting_tree_refuses_a_valueless_item_and_a_shared_value_inside_groups_too
          unnamed = proc { |files| files.with_group(heading: "One") { |one| one.with_item(text: "Intro") } }
          twins = proc do |files|
            files.with_group(heading: "One") { |one| one.with_item(text: "a", value: "same") }
            files.with_group(heading: "Two") { |two| two.with_item(text: "b", value: "same") }
          end
          refused = [unnamed, twins].map do |block|
            assert_raises(ArgumentError) { tree(selection_mode: :multiple, &block) }.message
          end

          assert_equal ['Tree item "Intro" needs a value: - a selecting tree posts each selected row\'s value',
                        'Tree items share the value "same" - in a selecting tree each row posts a value of its own'],
                       refused
          assert_equal [%w[Intro], %w[same same]], [values(rows(tree(&unnamed))), values(rows(tree(&twins)))]
        end

        def test_with_group_hands_nothing_back_and_its_builder_nests_as_an_items_does
          returned = :unset
          rendered = tree do |files|
            returned = files.with_group(heading: "One") do |one|
              one.with_item(text: "a", expanded: true) { |a| a.with_item(text: "b") { |b| b.with_item(text: "c") } }
            end
          end

          assert_nil returned
          assert_equal([["a", "1", false], ["b", "2", false], ["c", "3", true]],
                       rows(rendered).map { |row| [row["data-value"], row["aria-level"], row.key?("hidden")] })
        end

        # The helper forwards its block: a tree written in a view declares
        # its groups as one written in Ruby does.
        def test_groups_declared_in_a_view_through_the_helper_render
          html = ApplicationController.renderer.render(inline: <<~ERB, layout: false)
            <%= poetry_tree(label: "Library", id: "lib") do |tree| %>
              <% tree.with_group(heading: "Favourites") do |group| %>
                <% group.with_item(text: "Inbox", href: "/inbox") %>
              <% end %>
              <% tree.with_group(heading: "Folders") do |group| %>
                <% group.with_item(text: "Work", expanded: true) do |work| %>
                  <% work.with_item(text: "Reports") %>
                <% end %>
              <% end %>
            <% end %>
          ERB
          rendered = Nokogiri::HTML.fragment(html)

          assert_equal(%w[Favourites Folders], rendered.css('[data-slot="tree-group"] [role="rowheader"]').map(&:text))
          assert_equal %w[Inbox Work Reports], values(rows(rendered))
          assert_equal "Favourites Inbox Folders Work Reports", rendered.at_css("#lib").text.squish
        end

        # The grouped previews, row by row as the others below: the group
        # each row stands in, then what the row shows.
        def test_the_groups_preview_shows_two_groups_with_the_current_page_in_an_open_folder_of_the_second
          fragment = render_preview(:groups, from: Preview)

          assert_equal ["Library", %w[Favourites Folders]],
                       [fragment.at_css('[data-slot="tree"]')["aria-label"],
                        fragment.css('[data-slot="tree-group"] [role="rowheader"]').map(&:text)]
          assert_equal [["Inbox", nil, false, "-1", nil], ["Starred", nil, false, "-1", nil]],
                       shown(fragment.css('[data-slot="tree-group"]').first)
          assert_equal [["Work", "true", false, "-1", nil], ["Reports", nil, false, "0", "page"],
                        ["Invoices", nil, false, "-1", nil], ["Travel", "false", false, "-1", nil],
                        ["Tickets", nil, true, "-1", nil]],
                       shown(fragment.css('[data-slot="tree-group"]').last)
          assert_equal(%w[inbox starred work reports invoices travel tickets], values(rows(fragment)))
          assert_equal %w[work], values(fragment.css("[data-current-ancestor]"))
        end

        def test_the_groups_with_selection_preview_shows_selected_rows_on_both_sides_of_each_groups_edge
          fragment = render_preview(:groups_with_selection, from: Preview)
          root = fragment.at_css('[data-slot="tree"]')
          marked = runs(fragment)
          said = rows(fragment).map { |row| [row["data-value"], row["aria-selected"], marked[row["data-value"]]] }

          assert_equal ["Library", "multiple", %w[file_ids[]], %w[Favourites Folders]],
                       [root["aria-label"], root["data-selection-mode"],
                        fragment.css("input").map { |input| input["name"] }.uniq,
                        fragment.css('[data-slot="tree-group"] [role="rowheader"]').map(&:text)]
          assert_equal [["inbox", "false", ""], ["starred", "true", ""], ["work", "true", "below"],
                        ["reports", "true", "above"], ["invoices", "false", ""], ["travel", "true", ""],
                        ["trash", "true", ""]], said
          assert_equal [["Inbox", nil, false, "0", nil], ["Starred", nil, false, "-1", nil],
                        ["Work", "true", false, "-1", nil], ["Reports", nil, false, "-1", nil],
                        ["Invoices", nil, false, "-1", nil], ["Travel", nil, false, "-1", nil],
                        ["Trash", nil, false, "-1", nil]], shown(fragment)
          assert_equal(%w[tree-group tree-group tree-group tree-group tree-group tree-group tree],
                       rows(fragment).map { |row| row.parent["data-slot"] })
        end

        # -- the chevron after the label --------------------------------------------------

        # The element names of each row's parts, in the order the document
        # holds them.
        def parts(rendered)
          rows(rendered).map { |row| row.at_css('[role="gridcell"]').element_children.map(&:name) }
        end

        # The classes the labels of a rendered tree wear, each kind once.
        def label_classes(rendered)
          rendered.css('[data-slot="tree-item-label"]').map { |label| label["class"] }.uniq
        end

        def test_the_toggle_positions_are_start_and_end_and_any_other_is_refused
          error = assert_raises(ArgumentError) { tree(toggle_position: :middle) }

          assert_equal %i[start end], Component::TOGGLE_POSITIONS
          assert_includes error.message, "toggle_position: :middle is not one of :start, :end"
        end

        def test_a_tree_with_its_chevrons_at_the_start_carries_none_of_it_and_renders_as_one_never_told
          plain = tree(id: "files")

          [{ toggle_position: :start }, { toggle_position: nil }].each do |given|
            assert_equal plain.to_html, tree(id: "files", **given).to_html, given.inspect
          end
          assert_empty plain.css("[data-toggle-position]")
          assert_equal([%w[button span], %w[button span], %w[span span], %w[span a], %w[button span], %w[span span],
                        %w[span span], %w[span a]], parts(plain))
          assert_equal [Style.css(:label)], label_classes(plain)
        end

        def test_the_root_says_the_chevrons_are_at_the_end_and_only_then
          said = [{}, { toggle_position: :start }, { toggle_position: :end }].map do |given|
            tree(**given).at_css('[data-slot="tree"]')["data-toggle-position"]
          end

          assert_equal [nil, nil, "end"], said
        end

        def test_at_the_end_each_rows_label_comes_before_its_chevron_or_the_spacer_a_leaf_keeps
          rendered = tree(toggle_position: :end)
          last = rows(rendered).map { |row| row.at_css('[role="gridcell"]').element_children.last }

          assert_equal([%w[span button], %w[span button], %w[span span], %w[a span], %w[span button], %w[span span],
                        %w[span span], %w[a span]], parts(rendered))
          assert_equal(["tree-item-label"], rows(rendered).map do |row|
            row.at_css('[role="gridcell"]').element_children.first["data-slot"]
          end.uniq)
          assert_equal(["tree-item-toggle", "tree-item-toggle", nil, nil, "tree-item-toggle", nil, nil, nil],
                       last.map { |node| node["data-slot"] })
          assert_equal([[Style.css(:toggle_spacer), "true"]], last.reject { |node| node["data-slot"] }.map do |node|
            node.to_h.values_at("class", "aria-hidden")
          end.uniq)
        end

        def test_a_label_before_its_chevron_takes_the_rows_free_width_and_no_other_label_does
          wide = Style.css(:label, class: Style.css(:label_before_toggle))

          assert_equal [[wide], [Style.css(:label)]], [label_classes(tree(toggle_position: :end)), label_classes(tree)]
          assert_equal %w[min-w-0 flex-1], wide.split - Style.css(:label).split
        end

        def test_at_the_end_every_row_and_chevron_is_named_as_at_the_start_and_the_page_is_still_marked
          names = lambda do |rendered|
            rendered.css("[aria-labelledby]").map { |node| [node["data-slot"], node["id"], node["aria-labelledby"]] }
          end
          marked = tree(id: "docs", toggle_position: :end, &NAV)

          assert_equal names.call(tree(id: "docs", &NAV)), names.call(marked)
          assert_equal([%w[tree-item-label inputs page]],
                       marked.css("[aria-current]").map { |node| [node["data-slot"], node.text, node["aria-current"]] })
          assert_equal(%w[-1 0 -1 -1 -1 -1 -1], rows(marked).map { |row| row["tabindex"] })
        end

        def test_a_selecting_trees_box_stays_first_whichever_side_the_chevron_is_on
          cells = lambda do |**given|
            rows(folders(**given)).map { |row| row.at_css('[role="gridcell"]').element_children }
          end
          at_end = cells.call(toggle_position: :end)

          assert_equal([%w[button input span button], %w[button input span span], %w[button input a span],
                        %w[button input span span], %w[button input span button], %w[button input span span],
                        %w[button input span span]], at_end.map { |cell| cell.map(&:name) })
          assert_equal([%w[tree-item-checkbox checkbox-input tree-item-label]],
                       at_end.map { |cell| cell.first(3).map { |node| node["data-slot"] } }.uniq)
          assert_equal([%w[tree-item-checkbox checkbox-input]],
                       cells.call.map { |cell| cell.first(2).map { |node| node["data-slot"] } }.uniq)
        end

        def test_the_chevrons_side_is_given_through_the_helper_in_a_view
          html = ApplicationController.renderer.render(inline: <<~ERB, layout: false)
            <%= poetry_tree(label: "Docs", toggle_position: :end) do |tree| %>
              <% tree.with_item(text: "Guides", expanded: true) { |guides| guides.with_item(text: "Forms") } %>
            <% end %>
          ERB
          rendered = Nokogiri::HTML.fragment(html)

          assert_equal "end", rendered.at_css('[data-slot="tree"]')["data-toggle-position"]
          assert_equal [%w[span button], %w[span span]], parts(rendered)
        end

        # The previews with the chevron at the end: the side the root says,
        # each row's parts in order, then the rows as the others below.
        def test_the_toggle_at_end_preview_shows_link_rows_a_closed_parent_and_a_leaf_that_is_no_link
          fragment = render_preview(:toggle_at_end, from: Preview)
          root = fragment.at_css('[data-slot="tree"]')

          assert_equal %w[Pages end], root.to_h.values_at("aria-label", "data-toggle-position")
          assert_includes root["class"].split, "w-72"
          assert_equal [%w[a button], %w[a span], %w[a span], %w[a button], %w[a span], %w[span span]], parts(fragment)
          assert_equal [["Getting started", "true", false, "0", nil], ["Install", nil, false, "-1", nil],
                        ["Theming", nil, false, "-1", nil], ["Components", "false", false, "-1", nil],
                        ["Tree", nil, true, "-1", nil], ["Changelog", nil, false, "-1", nil]], shown(fragment)
          assert_equal(%w[start install theming components tree changelog], values(rows(fragment)))
          assert_equal(%w[#start #install #theming #components #tree],
                       fragment.css('a[data-slot="tree-item-label"]').map { |link| link["href"] })
        end

        def test_the_navigation_preview_shows_two_groups_of_link_rows_with_the_page_in_an_open_section
          fragment = render_preview(:navigation, from: Preview)
          root = fragment.at_css('[data-slot="tree"]')
          groups = fragment.css('[data-slot="tree-group"]')

          assert_equal %w[Documentation end], root.to_h.values_at("aria-label", "data-toggle-position")
          assert_includes root["class"].split, "w-72"
          assert_equal ["Getting started", "Components"], fragment.css('[role="rowheader"]').map(&:text)
          assert_equal [["Introduction", nil, false, "-1", nil], ["Installation", "true", false, "-1", nil],
                        ["Rails", nil, false, "0", "page"], ["Importmap", nil, false, "-1", nil]], shown(groups.first)
          assert_equal [["Buttons", nil, false, "-1", nil], ["Forms", "false", false, "-1", nil],
                        ["Inputs", nil, true, "-1", nil]], shown(groups.last)
          assert_equal [%w[a span], %w[a button], %w[a span], %w[a span], %w[a span], %w[a button], %w[a span]],
                       parts(fragment)
          assert_equal(%w[introduction installation rails importmap buttons forms inputs], values(rows(fragment)))
          assert_equal(%w[#introduction #installation #rails #importmap #buttons #forms #inputs],
                       fragment.css('a[data-slot="tree-item-label"]').map { |link| link["href"] })
        end

        def test_the_selection_with_toggle_at_end_preview_shows_each_rows_box_then_its_label_then_its_chevron
          fragment = render_preview(:selection_with_toggle_at_end, from: Preview)
          root = fragment.at_css('[data-slot="tree"]')

          assert_equal %w[Files multiple end],
                       root.to_h.values_at("aria-label", "data-selection-mode", "data-toggle-position")
          assert_includes root["class"].split, "w-72"
          assert_equal [%w[button input span button], %w[button input span span], %w[button input span span],
                        %w[button input span button], %w[button input span span]], parts(fragment)
          assert_equal [["Documents", "true", false, "0", nil], ["Weekly Report", nil, false, "-1", nil],
                        ["Budget", nil, false, "-1", nil], ["Archive", "false", false, "-1", nil],
                        ["2024", nil, true, "-1", nil]], shown(fragment)
          assert_equal([%w[documents false], %w[report true], %w[budget false], %w[archive false],
                        %w[archive-2024 false]],
                       rows(fragment).map { |row| row.to_h.values_at("data-value", "aria-selected") })
          assert_equal(%w[file_ids[]], fragment.css("input").map { |input| input["name"] }.uniq)
        end

        # The previews are the docs' examples and the pictures' pages: each
        # row's text, whether it is open, hidden, the Tab stop, the page.
        # -- rows a person moves -----------------------------------------------------

        # Folders whose rows carry what a move needs: a value and a url.
        MOVABLE = lambda do |tree|
          tree.with_item(text: "Documents", value: 7, url: "/nodes/7", expanded: true) do |documents|
            documents.with_item(text: "Report", value: 8, url: "/nodes/8")
            documents.with_item(text: "Budget", value: 9, url: "/nodes/9")
            documents.with_item(text: "Contract", value: 10, url: "/nodes/10") do |contract|
              contract.with_item(text: "Draft", value: 11, url: "/nodes/11")
            end
          end
          tree.with_item(text: "Photos", value: 12, url: "/nodes/12")
          tree.with_item(text: "Locked", value: 13, url: "/nodes/13", disabled: true)
          tree.with_item(text: "Notes", value: 14, url: "/nodes/14")
        end

        def test_a_tree_that_is_not_reorderable_carries_none_of_it_and_renders_as_one_never_told
          plain = tree(id: "files")

          [{ reorderable: false }, { param: "place" }, { parent_param: "folder" }].each do |given|
            assert_equal plain.to_html, tree(id: "files", **given).to_html, given.inspect
          end
          assert_empty plain.css('[data-reorderable], [data-slot="tree-item-grip"], form, [data-move], ' \
                                 '[data-slot="tree-item-moves"], [data-slot="tree-status"], ' \
                                 '[data-slot="tree-status-text"]')
          refute_includes plain.at_css('[data-slot="tree"]')["data-action"], "submit"
          assert_nil plain.at_css('[data-slot="tree"]')["data-poetry--core--tree-messages-value"]
          assert_equal(%w[files-item-0 files-item-1], rows(plain).first(2).map { |row| row["id"] })
          assert_equal [Style.css(:item)], rows(plain).map { |row| row["class"] }.uniq
        end

        def test_a_url_on_an_item_of_a_tree_that_is_not_reorderable_changes_nothing
          bare = tree(id: "files") { |files| files.with_item(text: "a", value: "a") }
          given = tree(id: "files") { |files| files.with_item(text: "a", value: "a", url: "/nodes/a") }

          assert_equal bare.to_html, given.to_html
        end

        def test_a_reorderable_tree_says_so_and_hears_its_rows_forms
          root = movable.at_css('[data-slot="tree"]')
          actions = root["data-action"].split

          assert_equal "", root["data-reorderable"]
          assert_includes actions, "submit->poetry--core--tree#submit"
          assert_includes actions, "turbo:submit-end->poetry--core--tree#submitEnd"
          assert_equal %w[keydown->poetry--core--tree#keydown click->poetry--core--tree#press], actions.first(2)
        end

        def test_a_reorderable_tree_hands_its_controller_the_seven_announcements_in_the_pages_words
          said = JSON.parse(movable.at_css('[data-slot="tree"]')["data-poetry--core--tree-messages-value"])

          assert_equal %w[before after first last into unmoved failed], said.keys
          assert_equal %i[before after first last into unmoved failed], Component::MESSAGES
          assert_equal ["{label} moved before {other}.", "{label} moved into {parent}."],
                       said.values_at("before", "into")
          assert_equal I18n.t("poetry.tree.messages.failed"), said["failed"]
          assert_equal(said, Component::MESSAGES.to_h { |name| [name.to_s, I18n.t("poetry.tree.messages.#{name}")] })
        end

        def test_a_reorderable_trees_id_is_the_one_given_or_made_from_its_key_or_else_from_its_label
          from_label = "poetry-tree-#{Digest::SHA256.hexdigest("Files")[0, 12]}"

          assert_equal from_label, movable.at_css('[data-slot="tree"]')["id"]
          assert_equal from_label, movable.at_css('[data-slot="tree"]')["id"], "the same in every render"
          refute_equal from_label, movable(label: "Folders").at_css('[data-slot="tree"]')["id"]
          assert_equal "files", movable(id: "files").at_css('[data-slot="tree"]')["id"]
          assert_equal "poetry-tree-library", movable(key: "library").at_css('[data-slot="tree"]')["id"]
          assert_match(/\Apoetry-tree-\h{12}\z/, from_label)
        end

        def test_a_tree_that_is_not_reorderable_keeps_an_id_of_its_own_making
          assert_nil tree.at_css('[data-slot="tree"]')["id"]
          refute_equal rows(tree).first["id"], rows(tree).first["id"]
        end

        def test_a_reorderable_trees_rows_take_their_ids_from_their_values
          rendered = movable(id: "files")

          assert_equal(%w[files-item-7 files-item-8 files-item-9 files-item-10 files-item-11 files-item-12
                          files-item-13 files-item-14], rows(rendered).map { |row| row["id"] })
          assert_equal(rows(rendered).map { |row| "#{row["id"]}-label" },
                       rows(rendered).map { |row| row["aria-labelledby"] })
          assert_equal(rows(rendered).map { |row| "#{row["id"]}-label" },
                       rendered.css('[data-slot="tree-item-label"]').map { |label| label["id"] })
          assert_equal(%w[files-item-7-toggle files-item-10-toggle],
                       rendered.css('[data-slot="tree-item-toggle"]').map { |toggle| toggle["id"] })
        end

        def test_a_value_that_is_not_safe_in_an_id_is_given_as_a_digest_and_one_that_is_stays_as_written
          rendered = tree(id: "files", reorderable: true) do |files|
            files.with_item(text: "a", value: "Weekly Report", url: "/a")
            files.with_item(text: "b", value: "weekly-report_2", url: "/b")
            files.with_item(text: "c", value: "Weekly", url: "/c")
            files.with_item(text: "d", value: "a\nb", url: "/d")
          end

          assert_equal(["files-item-#{Digest::SHA256.hexdigest("Weekly Report")[0, 12]}", "files-item-weekly-report_2",
                        "files-item-Weekly", "files-item-#{Digest::SHA256.hexdigest("a\nb")[0, 12]}"],
                       rows(rendered).map { |row| row["id"] })
          assert_equal ["Weekly Report", "weekly-report_2", "Weekly", "a\nb"], values(rows(rendered))
        end

        def test_every_row_of_a_reorderable_tree_starts_with_its_grip_and_ends_with_its_moves
          plain = rows(movable).map { |row| row.at_css('[role="gridcell"]').element_children.map(&:name) }
          selecting = rows(movable(selection_mode: :single)).first.at_css('[role="gridcell"]').element_children
          at_end = rows(movable(toggle_position: :end)).first.at_css('[role="gridcell"]').element_children

          assert_equal [%w[span button span span], %w[span span span span]], plain.uniq
          assert_equal(%w[tree-item-grip tree-item-checkbox checkbox-input tree-item-toggle tree-item-label
                          tree-item-moves], selecting.map { |part| part["data-slot"] })
          assert_equal(%w[tree-item-grip tree-item-label tree-item-toggle tree-item-moves],
                       at_end.map { |part| part["data-slot"] })
        end

        def test_a_grip_is_for_a_pointer_alone_and_hands_its_four_pointer_events_to_the_tree
          grips = movable.css('[data-slot="tree-item-grip"]')

          assert_equal 8, grips.size
          assert_equal [["span", "true", Style.css(:grip)]],
                       grips.map { |grip| [grip.name, grip["aria-hidden"], grip["class"]] }.uniq
          assert_equal ["pointerdown->poetry--core--tree#grab pointermove->poetry--core--tree#drag " \
                        "pointerup->poetry--core--tree#drop pointercancel->poetry--core--tree#cancel"],
                       grips.map { |grip| grip["data-action"] }.uniq
          assert_equal [1], grips.map { |grip| grip.css("svg").size }.uniq
          assert_includes Style.css(:grip).split, "touch-none"
          assert_includes Style.css(:grip).split, "[@media(scripting:none)]:hidden"
        end

        def test_a_rows_moves_stand_in_one_line_that_holds_its_forms_and_the_buttons_that_are_off
          held = movable.css('[data-slot="tree-item-moves"]')

          assert_equal 8, held.size
          assert_equal [["span", Style.css(:moves)]], held.map { |moves| [moves.name, moves["class"]] }.uniq
          assert_equal %w[form button button], move_parts(movable, 7), "Documents: a top row and the first"
          assert_equal %w[form form button], move_parts(movable, 8), "Report: out, and no sibling above"
          assert_equal %w[form form form], move_parts(movable, 9), "Budget: every move"
          assert_equal %w[form button form], move_parts(movable, 12), "Photos: a top row with one above"
          assert_equal %w[form button button], move_parts(movable, 13), "Locked: disabled"
        end

        def test_every_form_of_a_row_sends_a_patch_to_the_rows_own_url_with_no_javascript
          forms = movable.css('[data-slot="tree-item-form"]')

          assert_equal 16, forms.size, "a form for every row, and one for each Outdent and Indent a row can make"
          assert_equal(%w[/nodes/7 /nodes/8 /nodes/8 /nodes/9 /nodes/9 /nodes/9],
                       forms.first(6).map { |form| form["action"] })
          assert_equal [["form", "post", Style.css(:form)]],
                       forms.map { |form| [form.name, form["method"], form["class"]] }.uniq
          assert_equal ["patch"], forms.map { |form| form.at_css('input[name="_method"]')["value"] }.uniq
          assert_equal [["submit"]], forms.map { |form| form.css("button").map { |button| button["type"] }.uniq }.uniq
          assert_equal "contents", Style.css(:form)
        end

        def test_a_rows_first_form_holds_the_drag_field_the_parent_it_has_and_up_and_down
          first = rows(movable).map { |row| row.at_css('[data-slot="tree-item-form"]') }
          ours = first.map do |form|
            form.css("[data-slot], [data-move]").map { |part| part["data-move"] || part["data-slot"] }
          end

          assert_equal [%w[tree-item-field tree-item-parent up icon down icon]], ours.uniq
          assert_equal(["", "7", "7", "7", "10", "", "", ""],
                       first.map { |form| form.at_css('[data-slot="tree-item-parent"]')["value"] })
        end

        def test_the_drag_field_is_off_until_a_drag_sends_through_it
          fields = movable.css('[data-slot="tree-item-field"]')

          assert_equal 8, fields.size
          assert_equal [["input", "hidden", "position", true]],
                       fields.map { |field| [field.name, field["type"], field["name"], field.key?("disabled")] }.uniq
          assert_equal ["form"], fields.map { |field| field.parent.name }.uniq
        end

        def test_a_parent_field_is_a_hidden_field_that_is_sent_and_every_form_has_one
          rendered = movable
          parents = rendered.css('[data-slot="tree-item-parent"]')

          assert_equal 16, parents.size
          assert_equal [["input", "hidden", "parent_id", false]],
                       parents.map { |field| [field.name, field["type"], field["name"], field.key?("disabled")] }.uniq
          assert_equal [1], rendered.css('[data-slot="tree-item-form"]').map { |form|
            form.css('[data-slot="tree-item-parent"]').size
          }.uniq
          assert(parents.all? { |field| field.key?("value") }, "the top level is an empty value, not a missing one")
        end

        def test_param_names_the_position_and_parent_param_the_parent
          rendered = movable(param: "node[position]", parent_param: "node[parent_id]")
          positions = rendered.css('[data-slot="tree-item-field"], [data-move]:not([disabled])')
          usual = movable

          assert_equal ["node[position]"], positions.map { |control| control["name"] }.uniq
          assert_equal ["node[parent_id]"],
                       rendered.css('[data-slot="tree-item-parent"]').map { |control| control["name"] }.uniq
          assert_equal ["position"],
                       usual.css('[data-slot="tree-item-field"], [data-move]').map { |control| control["name"] }.uniq
        end

        def test_up_goes_before_the_sibling_above_and_down_after_the_sibling_below_under_the_parent_the_row_has
          rendered = movable

          assert_equal [:off, ['{"after":12}', ""]], moves(rendered, 7).values_at("up", "down")
          assert_equal [['{"before":7}', ""], ['{"after":13}', ""]], moves(rendered, 12).values_at("up", "down")
          assert_equal [['{"before":13}', ""], :off], moves(rendered, 14).values_at("up", "down")
          assert_equal [:off, ['{"after":9}', "7"]], moves(rendered, 8).values_at("up", "down")
          assert_equal [['{"before":8}', "7"], ['{"after":10}', "7"]], moves(rendered, 9).values_at("up", "down")
          assert_equal [['{"before":9}', "7"], :off], moves(rendered, 10).values_at("up", "down")
        end

        def test_outdent_goes_after_the_rows_parent_under_that_rows_own_parent
          rendered = movable

          assert_equal ['{"after":7}', ""], moves(rendered, 8)["outdent"], "out of a top row: the top level"
          assert_equal ['{"after":7}', ""], moves(rendered, 10)["outdent"]
          assert_equal ['{"after":10}', "7"], moves(rendered, 11)["outdent"], "out of a folder in a folder"
          assert_equal [:off], [7, 12, 14].map { |value| moves(rendered, value)["outdent"] }.uniq,
                       "a top row has no level to go out to"
        end

        def test_indent_goes_under_the_sibling_above_as_its_last
          rendered = movable

          assert_equal %w[last 8], moves(rendered, 9)["indent"]
          assert_equal %w[last 9], moves(rendered, 10)["indent"]
          assert_equal %w[last 7], moves(rendered, 12)["indent"]
          assert_equal %w[last 13], moves(rendered, 14)["indent"], "under a disabled row too: the server decides"
          assert_equal [:off], [7, 8, 11].map { |value| moves(rendered, value)["indent"] }.uniq,
                       "the first of its siblings has no row above to go under"
        end

        def test_a_row_alone_under_its_parent_only_moves_out_and_a_disabled_row_moves_nowhere
          rendered = movable

          assert_equal({ "up" => :off, "down" => :off, "outdent" => ['{"after":10}', "7"], "indent" => :off },
                       moves(rendered, 11))
          assert_equal({ "up" => :off, "down" => :off, "outdent" => :off, "indent" => :off }, moves(rendered, 13))
          assert_equal ['{"before":12}', '{"after":14}', nil, "last"],
                       move_buttons(rendered, 13).map { |button| button["value"] },
                       "a disabled row still says where its buttons would send it"
          assert_equal([nil, nil, '{"after":10}', nil], move_buttons(rendered, 11).map { |button| button["value"] })
        end

        def test_a_disabled_row_inside_a_folder_moves_nowhere_though_it_has_a_level_to_go_out_to
          rendered = tree(reorderable: true) do |files|
            files.with_item(text: "Folder", value: "folder", url: "/folder", expanded: true) do |folder|
              folder.with_item(text: "First", value: "first", url: "/first")
              folder.with_item(text: "Locked", value: "locked", url: "/locked", disabled: true)
              folder.with_item(text: "Last", value: "last", url: "/last")
            end
          end

          assert_equal({ "up" => :off, "down" => :off, "outdent" => :off, "indent" => :off }, moves(rendered, "locked"))
          assert_equal %w[form button button], move_parts(rendered, "locked")
          assert_equal ['{"after":"folder"}', ""], moves(rendered, "first")["outdent"]
        end

        def test_a_row_three_levels_down_goes_out_under_the_row_two_above_it_and_one_four_down_under_the_one_three_above
          rendered = tree(reorderable: true) do |files|
            files.with_item(text: "a", value: "a", url: "/a", expanded: true) do |a|
              a.with_item(text: "b", value: "b", url: "/b", expanded: true) do |b|
                b.with_item(text: "c", value: "c", url: "/c", expanded: true) do |c|
                  c.with_item(text: "d", value: "d", url: "/d")
                end
              end
            end
          end

          assert_equal([:off, ['{"after":"a"}', ""], ['{"after":"b"}', "a"], ['{"after":"c"}', "b"]],
                       %w[a b c d].map { |value| moves(rendered, value)["outdent"] })
          assert_equal(["", "a", "b", "c"],
                       rows(rendered).map { |row| row.at_css('[data-slot="tree-item-parent"]')["value"] })
        end

        def test_a_string_value_is_named_as_a_string
          rendered = tree(reorderable: true) do |files|
            files.with_item(text: "a", value: "alpha", url: "/a") { |a| a.with_item(text: "c", value: "c", url: "/c") }
            files.with_item(text: "b", value: "bravo", url: "/b")
          end

          assert_equal [:off, ['{"after":"bravo"}', ""]], moves(rendered, "alpha").values_at("up", "down")
          assert_equal [['{"before":"alpha"}', ""], %w[last alpha]], moves(rendered, "bravo").values_at("up", "indent")
          assert_equal ['{"after":"alpha"}', ""], moves(rendered, "c")["outdent"]
        end

        def test_the_moves_are_up_down_outdent_and_indent_each_with_its_icon
          buttons = move_buttons(movable, 9)

          assert_equal(%w[up down outdent indent], buttons.map { |button| button["data-move"] })
          assert_equal({ up: :"chevron-up", down: :"chevron-down", outdent: :"list-indent-decrease",
                         indent: :"list-indent-increase" }, Component::MOVES)
          assert_equal(["m18 15-6-6-6 6", "m6 9 6 6 6-6", "m7 8-4 4 4 4", "m3 8 4 4-4 4"],
                       buttons.map { |button| button.css("svg path").last["d"] })
        end

        def test_a_move_button_is_named_for_its_row_takes_no_tab_and_keeps_focus_on_the_row
          buttons = move_buttons(movable, 9)

          assert_equal(["Move Budget up", "Move Budget down", "Move Budget out a level", "Move Budget in a level"],
                       buttons.map { |button| button["aria-label"] })
          assert_equal(%i[up down outdent indent].map { |move| I18n.t("poetry.tree.#{move}", label: "Budget") },
                       buttons.map { |button| button["aria-label"] })
          assert_equal([%w[-1 ghost icon-xs button]],
                       buttons.map do |button|
                         button.to_h.values_at("tabindex", "data-variant", "data-size", "data-slot")
                       end.uniq)
          assert_equal ["pointerdown->poetry--core--tree#pressStart"], buttons.map { |button|
            button["data-action"]
          }.uniq
          assert_equal([[]], buttons.map { |button| Style.css(:move).split - button["class"].split }.uniq)
        end

        def test_a_move_a_row_cannot_make_is_a_button_that_is_off_with_no_form_around_it
          off = move_buttons(movable, 7).to_a.last(2)

          assert_equal([%w[outdent true], %w[indent true]], off.map do |button|
            [button["data-move"], button.key?("disabled").to_s]
          end)
          assert_equal(%w[span span], off.map { |button| button.parent.name })
          assert_equal(%w[tree-item-moves tree-item-moves], off.map { |button| button.parent["data-slot"] })
          assert_equal(["Move Documents out a level", "Move Documents in a level"], off.map do |button|
            button["aria-label"]
          end)
        end

        def test_rows_are_counted_as_siblings_within_a_group_and_within_each_run_outside_one
          rendered = tree(label: "Library", reorderable: true) do |library|
            library.with_item(text: "Home", value: "home", url: "/home")
            library.with_group(heading: "Favourites") do |group|
              group.with_item(text: "Inbox", value: "inbox", url: "/inbox")
              group.with_item(text: "Drafts", value: "drafts", url: "/drafts") do |drafts|
                drafts.with_item(text: "Old", value: "old", url: "/old")
              end
            end
            library.with_item(text: "Trash", value: "trash", url: "/trash")
            library.with_item(text: "Help", value: "help", url: "/help")
          end

          assert_equal({ "up" => :off, "down" => :off, "outdent" => :off, "indent" => :off }, moves(rendered, "home"),
                       "alone in its run, before a group")
          assert_equal [:off, ['{"after":"drafts"}', ""]], moves(rendered, "inbox").values_at("up", "down")
          assert_equal({ "up" => ['{"before":"inbox"}', ""], "down" => :off, "outdent" => :off,
                         "indent" => %w[last inbox] }, moves(rendered, "drafts"),
                       "a group's last row does not go under the row after the group, and its top rows go out nowhere")
          assert_equal ['{"after":"drafts"}', ""], moves(rendered, "old")["outdent"],
                       "out of a folder, inside its group"
          assert_equal [:off, ['{"after":"help"}', ""]], moves(rendered, "trash").values_at("up", "down")
          assert_equal %w[last trash], moves(rendered, "help")["indent"]
        end

        def test_a_group_of_a_reorderable_tree_stands_apart_from_a_row_below_it_and_never_from_the_status_row
          rendered = tree(label: "Library", reorderable: true) do |library|
            library.with_group(heading: "Favourites") do |group|
              group.with_item(text: "Inbox", value: "inbox", url: "/inbox")
            end
            library.with_item(text: "Trash", value: "trash", url: "/trash")
            library.with_group(heading: "Folders") do |group|
              group.with_item(text: "Work", value: "work", url: "/work")
            end
          end
          parts = rendered.css('[data-slot="tree"] > *')
          groups = rendered.css('[data-slot="tree-group"]')

          assert_equal(%w[tree-group tree-item tree-group tree-status], parts.map { |part| part["data-slot"] })
          assert_equal(%w[rowgroup row rowgroup row], parts.map { |part| part["role"] },
                       "the status row is a row of the grid, written directly below the last group")
          assert_equal([%w[data-slot class role aria-labelledby]],
                       groups.map { |group| group.attribute_nodes.map(&:name) }.uniq)
          assert_equal [Style.css(:movable_group)], groups.map { |group| group["class"] }.uniq
          assert_equal "flex flex-col gap-px not-first:mt-3 has-[+[data-slot=tree-item]]:mb-3",
                       Style.css(:movable_group)
          assert_equal Style.css(:group).split - %w[has-[+[role=row]]:mb-3],
                       Style.css(:movable_group).split - %w[has-[+[data-slot=tree-item]]:mb-3],
                       "the same group but for what it stands apart from"
        end

        def test_a_group_of_a_tree_that_is_not_reorderable_keeps_its_classes
          [{}, { reorderable: false }, { selection_mode: :multiple }].each do |given|
            groups = library(**given).css('[data-slot="tree-group"]')

            assert_equal ["flex flex-col gap-px not-first:mt-3 has-[+[role=row]]:mb-3"],
                         groups.map { |group| group["class"] }.uniq, given.inspect
          end
        end

        def test_every_row_of_a_reorderable_tree_adds_the_movable_class_after_its_other_marks
          rendered = movable(selection_mode: :single)
          current = tree(reorderable: true) { |files| files.with_item(text: "a", value: "a", url: "/a", current: true) }

          assert_equal [Style.css(:item, class: [Style.css(:selectable), Style.css(:movable)])],
                       rows(rendered).map { |row| row["class"] }.uniq
          assert_equal Style.css(:item, class: [Style.css(:current), Style.css(:movable)]), rows(current).first["class"]
          assert_includes Style.css(:movable).split, "relative"
        end

        def test_a_status_row_closes_a_reorderable_tree_and_holds_one_empty_cell_the_controller_writes_in
          root = movable.at_css('[data-slot="tree"]')
          status = root.element_children.last
          cell = status.element_children

          assert_equal ["div", "row", "tree-status", Style.css(:status)],
                       [status.name, status["role"], status["data-slot"], status["class"]]
          assert_equal 1, root.css('[data-slot="tree-status"]').size
          assert_equal([["span", "gridcell", "tree-status-text", "status", Style.css(:status_text)]],
                       cell.map do |part|
                         [part.name, part["role"], part["data-slot"], part["data-poetry--core--tree-target"],
                          part["class"]]
                       end)
          assert_equal "", cell.first.inner_html
          assert_nil status["data-poetry--core--tree-target"]
          assert_includes Style.css(:status).split, "has-[:empty]:hidden"
        end

        def test_the_status_row_has_an_id_as_every_row_has_so_a_morph_takes_it_for_no_row
          root = movable.at_css('[data-slot="tree"]')
          ids = root.element_children.map { |child| child["id"] }

          assert_equal "#{root["id"]}-status", ids.last
          assert_equal ids.compact.uniq, ids
        end

        def test_a_status_row_is_no_row_of_the_trees
          rendered = movable

          assert_equal 8, rows(rendered).size
          assert_empty rendered.css('[data-slot="tree-status"][aria-level], [data-slot="tree-status"][tabindex]')
        end

        def test_a_reorderable_tree_with_no_item_holds_the_one_row_that_says_so_and_no_status_row
          empty = render_inline(Component.new(label: "Files", reorderable: true))

          assert_equal [1, I18n.t("poetry.tree.empty")], [rows(empty).size, empty.text.strip]
          assert_empty empty.css('[data-slot="tree-status"], form, [data-slot="tree-item-grip"]')
          assert_equal "", empty.at_css('[data-slot="tree"]')["data-reorderable"]
        end

        def test_an_item_with_no_value_is_refused_by_name_in_a_reorderable_tree
          error = assert_raises(ArgumentError) do
            tree(reorderable: true) do |files|
              files.with_item(text: "Budget", value: 1, url: "/1")
              files.with_item(text: "Notes", url: "/2")
            end
          end
          blank = assert_raises(ArgumentError) do
            tree(reorderable: true) { |files| files.with_item(text: "Notes", value: " ", url: "/2") }
          end

          assert_equal 'Tree item "Notes" needs a value: - a move in a reorderable tree names a row by it',
                       error.message
          assert_equal error.message, blank.message
        end

        def test_a_tree_that_selects_and_reorders_refuses_a_valueless_item_in_the_selections_words
          error = assert_raises(ArgumentError) do
            tree(reorderable: true, selection_mode: :multiple) { |files| files.with_item(text: "Notes", url: "/2") }
          end

          assert_equal "Tree item \"Notes\" needs a value: - a selecting tree posts each selected row's value",
                       error.message
        end

        def test_an_item_with_no_url_is_refused_by_name_in_a_reorderable_tree_alone
          error = assert_raises(ArgumentError) do
            tree(reorderable: true) do |files|
              files.with_item(text: "Budget", value: 1, url: "/1") do |budget|
                budget.with_item(text: "Draft", value: 2, url: " ")
              end
            end
          end

          assert_equal 'Tree item "Draft" needs a url: - where a reorderable tree sends the row\'s move', error.message
          assert_equal 1, rows(tree { |files| files.with_item(text: "Budget", value: 1) }).size
        end

        def test_two_rows_with_one_value_are_refused_in_a_reorderable_tree
          error = assert_raises(ArgumentError) do
            tree(reorderable: true) do |files|
              files.with_item(text: "Budget", value: 1, url: "/1")
              files.with_item(text: "Notes", value: "1", url: "/2")
            end
          end

          assert_equal 'Tree items share the value "1" - in a reorderable tree a move names each row by a value ' \
                       "of its own", error.message
        end

        def test_a_row_with_no_url_is_named_before_two_rows_that_share_a_value
          error = assert_raises(ArgumentError) do
            tree(reorderable: true) do |files|
              files.with_item(text: "Budget", value: 1, url: "/1")
              files.with_item(text: "Notes", value: 1)
            end
          end

          assert_includes error.message, 'Tree item "Notes" needs a url:'
        end

        # The helper forwards its options and its block: a reorderable
        # tree written in a view renders as one written in Ruby does.
        def test_a_reorderable_tree_declared_in_a_view_through_the_helper_renders
          html = ApplicationController.renderer.render(inline: <<~ERB, layout: false)
            <%= poetry_tree(label: "Files", id: "files", reorderable: true, param: "place", parent_param: "folder") do |tree| %>
              <% tree.with_item(text: "Documents", value: 7, url: "/nodes/7", expanded: true) do |node| %>
                <% node.with_item(text: "Budget", value: 8, url: "/nodes/8") %>
              <% end %>
              <% tree.with_item(text: "Photos", value: 9, url: "/nodes/9") %>
            <% end %>
          ERB
          rendered = Nokogiri::HTML.fragment(html)

          assert_equal(%w[files-item-7 files-item-8 files-item-9], rows(rendered).map { |row| row["id"] })
          assert_equal(%w[/nodes/7 /nodes/8 /nodes/8 /nodes/9 /nodes/9],
                       rendered.css('[data-slot="tree-item-form"]').map { |form| form["action"] })
          assert_equal [:off, ['{"after":9}', ""]], moves(rendered, 7).values_at("up", "down")
          assert_equal ['{"after":7}', ""], moves(rendered, 8)["outdent"]
          assert_equal ["place"], rendered.css("[data-move]:not([disabled])").map { |button| button["name"] }.uniq
          assert_equal ["folder"], rendered.css('[data-slot="tree-item-parent"]').map { |field| field["name"] }.uniq
        end

        # Where text runs right to left a row indents from the right: no
        # utility of the tree's names left or right.
        def test_every_utility_that_names_a_side_names_the_start_or_the_end
          elements = %i[group movable_group group_heading item current current_ancestor selectable checkbox cell
                        toggle toggle_spacer label label_before_toggle movable grip moves form move status status_text]
          utilities = [Style.css, *elements.map { |element| Style.css(element) }].flat_map(&:split)
          side = /\A-?(p[lr]|m[lr]|left|right|(rounded|border|scroll-[mp])-[lr]|text-(left|right))(-|\z)/
          sided = utilities.select { |utility| utility.split(":").last.match?(side) }

          assert_empty sided
          assert_operator utilities.size, :>, 60
        end

        def test_a_row_indents_and_ends_by_the_start_and_the_end
          assert_includes Style.css(:item).split, "ps-[calc(0.5rem+(var(--poetry-tree-level)-1)*1.25rem)]"
          assert_includes Style.css(:item).split, "pe-2"
          assert_equal %w[before:end-2 before:start-[calc(0.5rem+(var(--poetry-tree-drop-level,1)-1)*1.25rem)]],
                       Style.css(:movable).split.grep(/\Abefore:(start|end)-/).sort
          assert_includes Style.css(:grip).split, "-ms-1"
          assert_equal %w[ms-auto ps-1], Style.css(:moves).split.grep(/\A[mp]s-/)
        end

        def test_a_closed_rows_chevron_turns_round_right_to_left_and_a_moves_picture_is_mirrored
          assert_equal %w[rtl:rotate-180 group-data-[expanded]/tree-item:rotate-90],
                       Style.css(:toggle).split.grep(/rotate/)
          assert_equal "text-muted-foreground rtl:[&_svg]:-scale-x-100", Style.css(:move)
          assert_equal [Style.css(:toggle)], rows(tree).filter_map { |row| row.at_css("button")&.[]("class") }.uniq
          wears = move_buttons(movable, 9).map { |button| Style.css(:move).split - button["class"].split }

          assert_equal [[]], wears.uniq
        end

        def test_the_rtl_preview_reads_right_to_left_with_an_open_parent_a_closed_one_and_a_row_alone
          fragment = render_preview(:rtl, from: Preview)
          root = fragment.at_css('[data-slot="tree"]')

          assert_equal ["الملفات", "rtl", nil], [root["aria-label"], root["dir"], root["data-reorderable"]]
          assert_equal [["المستندات", "true", false, "0", nil], ["التقارير", "false", false, "-1", nil],
                        ["الربع الأول", nil, true, "-1", nil], ["الميزانية", nil, false, "-1", nil],
                        ["الصور", "false", false, "-1", nil], ["الشاطئ", nil, true, "-1", nil],
                        ["ملاحظات", nil, false, "-1", nil]], shown(fragment)
          assert_equal %w[documents reports first-quarter budget photos beach notes], values(rows(fragment))
          assert_equal(%w[1 2 3 2 1 2 1], rows(fragment).map { |row| row["aria-level"] })
        end

        def test_the_rtl_reorderable_preview_reads_right_to_left_and_moves_its_rows
          fragment = render_preview(:rtl_reorderable, from: Preview)
          root = fragment.at_css('[data-slot="tree"]')

          assert_equal ["الملفات", "rtl", ""], [root["aria-label"], root["dir"], root["data-reorderable"]]
          assert_includes root["class"].split, "w-80"
          assert_equal [["المستندات", "1", "true", false, "/nodes/documents"],
                        ["التقرير", "2", nil, false, "/nodes/report"],
                        ["الميزانية", "2", nil, false, "/nodes/budget"],
                        ["ملاحظات", "1", nil, false, "/nodes/notes"]], placed(fragment)
          assert_equal %w[documents report budget notes], values(rows(fragment))
          assert_equal [%w[last report], ['{"after":"documents"}', ""]],
                       moves(fragment, "budget").values_at("indent", "outdent")
        end

        # The reorderable previews, row by row: its depth, whether it is
        # open, where its forms go, and what its four buttons send.
        def test_the_reorderable_preview_shows_an_open_folder_of_three_a_closed_folder_of_one_and_a_file
          fragment = render_preview(:reorderable, from: Preview)
          root = fragment.at_css('[data-slot="tree"]')

          assert_equal ["Files", ""], [root["aria-label"], root["data-reorderable"]]
          assert_includes root["class"].split, "w-80"
          assert_equal [["Documents", "1", "true", false, "/nodes/documents"],
                        ["Weekly Report", "2", nil, false, "/nodes/report"],
                        ["Budget", "2", nil, false, "/nodes/budget"],
                        ["Contract", "2", nil, false, "/nodes/contract"],
                        ["Archive", "1", "false", false, "/nodes/archive"],
                        ["2024", "2", nil, true, "/nodes/archive-2024"],
                        ["Notes.txt", "1", nil, false, "/nodes/notes"]], placed(fragment)
          assert_equal([[:off, ['{"after":"archive"}', ""], :off, :off],
                        [:off, ['{"after":"budget"}', "documents"], ['{"after":"documents"}', ""], :off],
                        [['{"before":"report"}', "documents"], ['{"after":"contract"}', "documents"],
                         ['{"after":"documents"}', ""], %w[last report]],
                        [['{"before":"budget"}', "documents"], :off, ['{"after":"documents"}', ""], %w[last budget]],
                        [['{"before":"documents"}', ""], ['{"after":"notes"}', ""], :off, %w[last documents]],
                        [:off, :off, ['{"after":"archive"}', ""], :off],
                        [['{"before":"archive"}', ""], :off, :off, %w[last archive]]],
                       values(rows(fragment)).map { |value| moves(fragment, value).values })
          assert_equal %w[documents report budget contract archive archive-2024 notes], values(rows(fragment))
        end

        def test_the_reorderable_with_selection_preview_shows_a_selected_row_and_a_disabled_one_that_moves_nowhere
          fragment = render_preview(:reorderable_with_selection, from: Preview)
          root = fragment.at_css('[data-slot="tree"]')

          assert_equal ["Files", "", "multiple"],
                       [root["aria-label"], root["data-reorderable"], root["data-selection-mode"]]
          assert_includes root["class"].split, "w-80"
          assert_equal [["Documents", "1", "true", false, "/nodes/documents"],
                        ["Weekly Report", "2", nil, false, "/nodes/report"],
                        ["Budget", "2", nil, false, "/nodes/budget"],
                        ["Shared", "1", nil, false, "/nodes/shared"]], placed(fragment)
          assert_equal([[:off, ['{"after":"shared"}', ""], :off, :off],
                        [:off, ['{"after":"budget"}', "documents"], ['{"after":"documents"}', ""], :off],
                        [['{"before":"report"}', "documents"], :off, ['{"after":"documents"}', ""], %w[last report]],
                        %i[off off off off]],
                       values(rows(fragment)).map { |value| moves(fragment, value).values })
          assert_equal %w[documents report budget shared], values(rows(fragment))
          assert_equal %w[budget], values(fragment.css('[data-slot="tree-item"][aria-selected="true"]'))
          assert_equal %w[shared], values(fragment.css("[data-disabled]"))
          assert_equal ["file_ids[]"], fragment.css('[data-slot="checkbox-input"]').map { |input| input["name"] }.uniq
          assert_equal(%w[tree-item-grip tree-item-checkbox],
                       rows(fragment).first.at_css('[role="gridcell"]').element_children.first(2).map do |part|
                         part["data-slot"]
                       end)
        end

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

        # A rendered tree of folders a person can reorder.
        def movable(**given)
          tree(reorderable: true, **given, &MOVABLE)
        end

        # The move buttons of the row with a value, in the order written.
        def move_buttons(rendered, value)
          rows(rendered).find { |row| row["data-value"] == value.to_s }.css("[data-move]")
        end

        # What stands in the moves of the row with a value, in the order
        # written: a form, or a button that is off.
        def move_parts(rendered, value)
          rows(rendered).find { |row| row["data-value"] == value.to_s }
                        .at_css('[data-slot="tree-item-moves"]').element_children.map(&:name)
        end

        # What the buttons of the row with a value send, by move: the
        # position and the parent its form names, or :off for a button
        # that is disabled.
        def moves(rendered, value)
          move_buttons(rendered, value).to_h do |button|
            form = button.ancestors("form").first
            sent = [button["value"], form&.at_css('[data-slot="tree-item-parent"]')&.[]("value")]
            [button["data-move"], button.key?("disabled") ? :off : sent]
          end
        end

        # Each row of a rendered reorderable tree as [text, depth,
        # aria-expanded, hidden, the address its forms share].
        def placed(rendered)
          rows(rendered).map do |row|
            addresses = row.css('[data-slot="tree-item-form"]').map { |form| form["action"] }.uniq
            [row.at_css('[data-slot="tree-item-label"]').text, row["aria-level"], row["aria-expanded"],
             row.key?("hidden"), addresses.sole]
          end
        end

        # A rendered library: two groups between rows outside any group.
        def library(**given)
          tree(label: "Library", **given, &LIBRARY)
        end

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
