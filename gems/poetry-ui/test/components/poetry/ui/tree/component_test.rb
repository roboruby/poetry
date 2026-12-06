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

        private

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
