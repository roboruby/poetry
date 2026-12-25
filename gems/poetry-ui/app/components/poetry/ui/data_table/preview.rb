# frozen_string_literal: true

module Poetry
  module Ui
    module DataTable
      # The DataTable preview: a small invoices dataset in the three states
      # a host sees - sorted, filtered+paginated, and empty - and a small
      # folder of files for the rows that open.
      class Preview < Poetry::Core::Preview::Base
        Invoice = Struct.new(:number, :customer, :amount, keyword_init: true)

        ROWS = [
          Invoice.new(number: "INV-001", customer: "Acme", amount: "$250.00"),
          Invoice.new(number: "INV-002", customer: "Globex", amount: "$1,150.00"),
          Invoice.new(number: "INV-003", customer: "Initech", amount: "$420.00")
        ].freeze

        Entry = Struct.new(:name, :kind, :weight, :children, keyword_init: true)

        # Folders two deep: one open with a closed folder in it, one closed,
        # and a file beside them.
        FILES = [
          Entry.new(name: "Documents", kind: "Folder", weight: "3 items", children: [
                      Entry.new(name: "Contracts", kind: "Folder", weight: "1 item", children: [
                                  Entry.new(name: "Lease.pdf", kind: "PDF", weight: "240 KB", children: [])
                                ]),
                      Entry.new(name: "Budget.xlsx", kind: "Spreadsheet", weight: "88 KB", children: []),
                      Entry.new(name: "Notes.txt", kind: "Text", weight: "2 KB", children: [])
                    ]),
          Entry.new(name: "Photos", kind: "Folder", weight: "1 item", children: [
                      Entry.new(name: "Harbour.jpg", kind: "Image", weight: "1.2 MB", children: [])
                    ]),
          Entry.new(name: "Readme.md", kind: "Text", weight: "1 KB", children: [])
        ].freeze

        def default
          render_component(rows: ROWS, state: state(sort: "number", dir: "asc"),
                           path: path, caption: "A list of recent invoices.") do |table|
            columns(table)
          end
        end

        # Row selection: selectable: maps rows to ids; the header
        # checkbox tri-states, shift-click ranges, the checkboxes ARE the
        # selected_ids[] form value. Pair with the action-bar block.
        def selectable
          render_component(rows: ROWS, state: state(sort: "number", dir: "asc"),
                           path: path, caption: "A list of recent invoices.",
                           selectable: ->(invoice) { invoice.number }) do |table| # rubocop:disable Style/SymbolProc
            columns(table)
          end
        end

        # select_on_row_click: a click anywhere on a row toggles its
        # checkbox; links and buttons in the row keep their own jobs.
        def select_on_row_click
          render_component(rows: ROWS, state: state(sort: "number", dir: "asc"),
                           path: path, caption: "A list of recent invoices.",
                           selectable: ->(invoice) { invoice.number }, # rubocop:disable Style/SymbolProc
                           select_on_row_click: true) do |table|
            columns(table)
          end
        end

        # Rows that open: children: maps a row to the rows under it, and
        # expanded: says which render open. Every row is on the page; a
        # press on a chevron shows or hides the rows under its row.
        def tree_rows
          render_component(rows: FILES, state: state, path: path, caption: "Files, in folders that open.",
                           filter: false, children: ->(entry) { entry.children }, # rubocop:disable Style/SymbolProc
                           expanded: ->(entry) { entry.name == "Documents" }) do |table|
            file_columns(table)
          end
        end

        # Rows that open in a table that selects: each row's box posts the
        # id selectable: gives it, which is also what the toggle event names
        # the row by, and a Shift range passes over the rows that are hidden.
        def tree_rows_selectable
          render_component(rows: FILES, state: state, path: path, caption: "Files, in folders that open.",
                           filter: false, children: ->(entry) { entry.children }, # rubocop:disable Style/SymbolProc
                           expanded: ->(entry) { entry.name == "Documents" },
                           selectable: ->(entry) { entry.name.downcase }, selection_name: "file_ids") do |table|
            file_columns(table)
          end
        end

        # Columns a person sizes: resizable: true on the table gives every
        # column a handle at the end edge of its header. The first column
        # is held between 120 and 480 pixels, and the last stays out.
        def resizable_columns
          render_component(rows: ROWS, state: state(sort: "number", dir: "asc"), path: path,
                           caption: "A list of recent invoices.", filter: false, resizable: true) do |table|
            table.with_column("Invoice", key: :number, sortable: true, min_size: 120, max_size: 480, &:number)
            table.with_column("Customer", key: :customer, sortable: true, &:customer)
            table.with_column("Amount", classes: "text-right", resizable: false, &:amount)
          end
        end

        def filtered_and_paginated
          render_component(rows: ROWS.first(2), total: 3,
                           state: state(q: "inv", sort: "customer", dir: "desc", page: 2),
                           path: path, caption: "A list of recent invoices.") do |table|
            columns(table)
          end
        end

        def empty
          render_component(rows: [], state: state(q: "zzz"), path: path,
                           caption: "A list of recent invoices.") do |table|
            columns(table)
          end
        end

        private

        def columns(table)
          table.with_column("Invoice", key: :number, sortable: true, &:number)
          table.with_column("Customer", key: :customer, sortable: true, &:customer)
          table.with_column("Amount", classes: "text-right", &:amount)
        end

        def file_columns(table)
          table.with_column("Name", &:name)
          table.with_column("Kind", &:kind)
          table.with_column("Size", classes: "text-right", &:weight)
        end

        def state(**params)
          State.from_params(params, sortable: %w[number customer])
        end

        def path
          ->(params) { "?#{params.to_query}" }
        end
      end
    end
  end
end
