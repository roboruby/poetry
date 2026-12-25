# frozen_string_literal: true

# The tree gate (rake test:testers): a reorderable tree whose rows the
# server keeps, each in its place under its parent, on the one layout
# that runs real Turbo and morphs a refresh. A move is answered the way
# an app answers it: 204 for Turbo (the tree asks for a refresh), a 303
# back for a form sent with no JavaScript, and 422 for a move the gate
# will not make: the one row it never moves ("Pinned"), a row it does
# not have, a sibling that is not one, and a row sent under itself.
# /tgate/reset puts the first tree back and redirects to /tgate: a
# refresh visits the page's own address, so a reset in the page's query
# would undo every move.
class TreeGateController < ApplicationController
  layout "stable_id_gate"

  # Every row by its key: its label.
  ROWS = { "docs" => "Documents", "report" => "Report", "budget" => "Budget", "contract" => "Contract",
           "photos" => "Photos", "beach" => "Beach", "notes" => "Notes", "pinned" => "Pinned" }.freeze
  # The first tree: each parent's rows in order, the top level under "".
  FIRST = { "" => %w[docs photos notes pinned], "docs" => %w[report budget contract],
            "photos" => %w[beach] }.freeze
  LOCK = Mutex.new
  @tree = FIRST.transform_values(&:dup)

  class << self
    # The tree the server keeps: each parent's rows in order.
    def tree = LOCK.synchronize { @tree.transform_values(&:dup) }

    # Puts the first tree back.
    def reset! = LOCK.synchronize { @tree = FIRST.transform_values(&:dup) }

    # Makes one move, read as the positioning gem reads it; nil for a
    # move it will not make. parent is the new parent's key, "" for the
    # top level, and nil for the parent the row has.
    def move(key, position, parent = nil)
      LOCK.synchronize do
        moved = moved(@tree, key, position, parent)
        @tree = moved if moved
        moved
      end
    end

    private

    def moved(tree, key, position, parent)
      from = tree.find { |_parent, keys| keys.include?(key) }&.first
      to = parent || from
      return if from.nil? || key == "pinned" || !(to.empty? || ROWS.key?(to)) || under?(tree, key, to)

      rest = tree.merge(from => tree.fetch(from) - [key])
      placed = placed(rest.fetch(to, []), key, position)
      rest.merge(to => placed).reject { |_parent, keys| keys.empty? } if placed
    end

    # Whether a parent is the row itself or stands somewhere under it.
    def under?(tree, key, parent)
      parent == key || tree.fetch(key, []).any? { |child| under?(tree, child, parent) }
    end

    def placed(siblings, key, position)
      case position
      when "first" then [key, *siblings]
      when "last" then [*siblings, key]
      else
        side, other = JSON.parse(position.to_s).first
        index = siblings.index(other.to_s)
        siblings.dup.insert(side == "before" ? index : index + 1, key) if index && %w[before after].include?(side)
      end
    rescue JSON::ParserError, NoMethodError
      nil
    end
  end

  def index
    @tree = self.class.tree
  end

  def reset
    self.class.reset!
    redirect_to "/tgate"
  end

  def update
    return head(:unprocessable_content) unless self.class.move(params[:id], params[:position], params[:parent_id])

    if request.headers["Accept"].to_s.include?("turbo-stream")
      head :no_content
    else
      redirect_to "/tgate", status: :see_other
    end
  end
end
