# frozen_string_literal: true

# The Tree page's live example of rows a person moves: the server half of
# a reorderable tree. A move is answered with a Turbo Stream that morphs
# the tree into its new order, so the folders a person closed stay
# closed; a form sent with no JavaScript is answered with a redirect back
# to the page, its tree in the address. A move it cannot make is refused
# with 422, and the tree says so: a row sent under itself or under a row
# of its own among them.
#
# Nothing is stored: each row's address carries the whole tree, so the
# tree a move renders carries the next one. In an app the address is the
# record's own update route and the tree is in the database.
module Poetry
  module Docs
    class TreeDemoController < ApplicationController
      # The demo's rows, by key: each one's label.
      ROWS = {
        "documents" => "Documents", "report" => "Weekly Report", "budget" => "Budget", "contract" => "Contract",
        "archive" => "Archive", "old" => "2024", "taxes" => "Taxes", "notes" => "Notes.txt"
      }.freeze

      # The tree a first visit shows: each parent's rows in order, the top
      # level under "".
      FIRST = {
        "" => %w[documents archive notes], "documents" => %w[report budget contract], "archive" => %w[old taxes]
      }.freeze

      # The tree an address carries, when it is the demo's own rows, each
      # once and each reached from the top level; else the tree of a
      # first visit.
      #
      # @param value [String, nil] the tree as {address} writes it
      # @return [Hash{String => Array<String>}] each parent's rows in order
      def self.tree(value)
        given = value.to_s.split("_").to_h do |entry|
          parent, keys = entry.include?("-") ? entry.split("-", 2) : [ "", entry ]
          [ parent, keys.split(".") ]
        end
        once = given.values.flatten.sort == ROWS.keys.sort
        once && rows(given).size == ROWS.size ? given : FIRST
      end

      # A tree's rows top to bottom, each parent's rows under it.
      #
      # @param tree [Hash{String => Array<String>}]
      # @param parent [String] the row to start under, the top level unless named
      # @return [Array<String>]
      def self.rows(tree, parent = "")
        tree.fetch(parent, []).flat_map { |key| [ key, *rows(tree, key) ] }
      end

      # A tree as an address carries it: the top level's rows joined by
      # dots, then each parent, a dash and its rows, the lists joined by
      # underscores.
      #
      # @param tree [Hash{String => Array<String>}]
      # @return [String]
      def self.address(tree)
        tree.map { |parent, keys| [ parent.presence, keys.join(".") ].compact.join("-") }.join("_")
      end

      # The tree after one move: the row leaves the parent it has and
      # goes under the one named (the top level for none), at a position
      # read as the positioning gem reads it: "first", "last", or JSON
      # naming the sibling there it goes before or after.
      #
      # @param tree [Hash{String => Array<String>}]
      # @param key [String] the row that moves
      # @param position [String] the place among the new parent's rows
      # @param parent [String, nil] the new parent's key
      # @return [Hash{String => Array<String>}, nil] nil for a move that cannot be made: a row or a
      #   parent the demo does not have, a row under itself or under a row of its own, a sibling that
      #   is not one
      def self.move(tree, key, position, parent)
        from, = tree.find { |_parent, keys| keys.include?(key) }
        to = parent.to_s
        return if from.nil? || !(to.empty? || ROWS.key?(to)) || [ key, *rows(tree, key) ].include?(to)

        rest = tree.merge(from => tree.fetch(from) - [ key ])
        placed = ReorderableListDemoController.move([ *rest.fetch(to, []), key ], key, position)
        rest.merge(to => placed).reject { |_parent, keys| keys.empty? } if placed
      end

      # PATCH: one row moves.
      def update
        tree = self.class.move(self.class.tree(params[:tree]), params[:id], params[:position], params[:parent_id])
        return head(:unprocessable_content) unless tree

        respond_to do |format|
          format.turbo_stream do
            render turbo_stream: turbo_stream.replace("tree-demo", partial: "poetry/docs/tree_demo/tree",
                                                                   locals: { tree: tree }, method: :morph)
          end
          format.html do
            redirect_to "#{component_path("tree", tree: self.class.address(tree))}#tree-demo", status: :see_other
          end
        end
      end
    end
  end
end
