# frozen_string_literal: true

module Poetry
  module Ui
    module Tree
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(label: "Files") do |tree|
            tree.with_item(text: "docs", value: "docs", expanded: true) do |docs|
              docs.with_item(text: "guides", value: "guides") do |guides|
                guides.with_item(text: "intro.md", value: "intro")
                guides.with_item(text: "advanced.md", value: "advanced")
              end
              docs.with_item(text: "README.md", value: "docs-readme")
            end
            tree.with_item(text: "src", value: "src") do |src|
              src.with_item(text: "main.rb", value: "main")
            end
            tree.with_item(text: "LICENSE", value: "license")
          end
        end

        # Server-persisted expansion: collapsed parents render their
        # subtree hidden; nested collapsed state survives cycles.
        def deeply_nested
          render_component(label: "Organization") do |tree|
            tree.with_item(text: "Engineering", value: "eng", expanded: true) do |eng|
              eng.with_item(text: "Platform", value: "platform", expanded: true) do |platform|
                platform.with_item(text: "Infra", value: "infra") do |infra|
                  infra.with_item(text: "On-call", value: "oncall")
                end
              end
              eng.with_item(text: "Product", value: "product", disabled: true)
            end
            tree.with_item(text: "Design", value: "design")
          end
        end

        # href: items render their labels as links (a file navigator).
        def with_links
          render_component(label: "Pages") do |tree|
            tree.with_item(text: "Getting started", value: "start", expanded: true) do |start|
              start.with_item(text: "Install", value: "install", href: "#install")
              start.with_item(text: "Theming", value: "theming", href: "#theming")
            end
          end
        end

        # current: true marks the page being shown: its label says
        # aria-current="page", its row takes the accent, and Tab lands on it.
        def current_page
          render_component(label: "Guides") do |tree|
            tree.with_item(text: "Getting started", value: "start", href: "#start", expanded: true) do |start|
              start.with_item(text: "Install", value: "install", href: "#install", current: true)
              start.with_item(text: "Theming", value: "theming", href: "#theming")
            end
            tree.with_item(text: "Components", value: "components", href: "#components") do |components|
              components.with_item(text: "Tree", value: "tree", href: "#tree")
            end
          end
        end

        # The current page under a collapsed row: the row holds it
        # (data-current-ancestor), is drawn heavier while closed, and is the
        # stop Tab lands on.
        def current_page_collapsed
          render_component(label: "Guides") do |tree|
            tree.with_item(text: "Getting started", value: "start", href: "#start") do |start|
              start.with_item(text: "Install", value: "install", href: "#install", current: true)
              start.with_item(text: "Theming", value: "theming", href: "#theming")
            end
            tree.with_item(text: "Components", value: "components", href: "#components") do |components|
              components.with_item(text: "Tree", value: "tree", href: "#tree")
            end
          end
        end

        # selection_mode: :multiple puts a Checkbox in every row. A press on
        # a row selects it, Shift with a press or an arrow selects a run,
        # and the values post as file_ids[]. Two selected rows that show
        # one above the other join their corners; a row a closed parent
        # hides stays selected; a disabled row cannot be selected or let
        # go, and one rendered selected posts nothing.
        def selection
          render_component(label: "Files", selection_mode: :multiple, selection_name: "file_ids",
                           selected: %w[report budget archive-2024 notes template]) do |tree|
            tree.with_item(text: "Documents", value: "documents", expanded: true) do |documents|
              documents.with_item(text: "Weekly Report", value: "report")
              documents.with_item(text: "Budget", value: "budget")
              documents.with_item(text: "Contract", value: "contract")
            end
            tree.with_item(text: "Archive", value: "archive") do |archive|
              archive.with_item(text: "2024", value: "archive-2024")
            end
            tree.with_item(text: "Notes.txt", value: "notes")
            tree.with_item(text: "Shared", value: "shared", disabled: true)
            tree.with_item(text: "Template.docx", value: "template", disabled: true)
          end
        end

        # selection_mode: :single keeps one row: selecting another lets the
        # first go, and the value posts as plan.
        def single_selection
          render_component(label: "Plans", selection_mode: :single, selection_name: "plan",
                           selected: "team") do |tree|
            tree.with_item(text: "Personal", value: "personal")
            tree.with_item(text: "Business", value: "business", expanded: true) do |business|
              business.with_item(text: "Team", value: "team")
              business.with_item(text: "Enterprise", value: "enterprise")
            end
          end
        end

        # Link rows in a selecting tree: the link's text follows the link,
        # as Enter does, and the rest of the row selects, as Space does.
        def selection_with_links
          render_component(label: "Pages", selection_mode: :multiple, selection_name: "page_ids",
                           selected: %w[install]) do |tree|
            tree.with_item(text: "Getting started", value: "start", expanded: true) do |start|
              start.with_item(text: "Install", value: "install", href: "#install")
              start.with_item(text: "Theming", value: "theming", href: "#theming")
            end
          end
        end

        # with_group(heading:) holds rows in groups of one tree, each a
        # rowgroup named by its heading row. The tree is still one Tab
        # stop - here the current page, in the second group - and the
        # arrow keys cross from one group into the next.
        def groups
          render_component(label: "Library") do |tree|
            tree.with_group(heading: "Favourites") do |group|
              group.with_item(text: "Inbox", value: "inbox")
              group.with_item(text: "Starred", value: "starred")
            end
            tree.with_group(heading: "Folders") do |group|
              group.with_item(text: "Work", value: "work", expanded: true) do |work|
                work.with_item(text: "Reports", value: "reports", current: true)
                work.with_item(text: "Invoices", value: "invoices")
              end
              group.with_item(text: "Travel", value: "travel") do |travel|
                travel.with_item(text: "Tickets", value: "tickets")
              end
            end
          end
        end

        # Groups in a selecting tree, with a row outside any group after
        # them. A Shift run crosses a heading row, and two selected rows on
        # either side of a group's edge keep their own corners: Starred
        # and Work, Travel and Trash.
        def groups_with_selection
          render_component(label: "Library", selection_mode: :multiple, selection_name: "file_ids",
                           selected: %w[starred work reports travel trash]) do |tree|
            tree.with_group(heading: "Favourites") do |group|
              group.with_item(text: "Inbox", value: "inbox")
              group.with_item(text: "Starred", value: "starred")
            end
            tree.with_group(heading: "Folders") do |group|
              group.with_item(text: "Work", value: "work", expanded: true) do |work|
                work.with_item(text: "Reports", value: "reports")
                work.with_item(text: "Invoices", value: "invoices")
              end
              group.with_item(text: "Travel", value: "travel")
            end
            tree.with_item(text: "Trash", value: "trash")
          end
        end

        def empty
          render_component(label: "Files")
        end
      end
    end
  end
end
