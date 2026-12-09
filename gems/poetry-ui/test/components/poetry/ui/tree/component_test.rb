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

        private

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
      end
    end
  end
end
