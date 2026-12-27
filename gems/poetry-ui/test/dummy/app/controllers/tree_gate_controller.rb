# frozen_string_literal: true

# The tree gate (rake test:testers): a reorderable tree whose rows the
# server keeps, each in its place under its parent, on the one layout
# that runs real Turbo and morphs a refresh. A move is answered the way
# an app answers it: 204 for Turbo (the tree asks for a refresh), a 303
# back for a form sent with no JavaScript, and 422 for a move the gate
# will not make: the one row it never moves ("Pinned"), a row it does
# not have, a sibling that is not one, and a row sent under itself. A
# refusal carries nothing, as a bare status does; after
# /tgate/reset?refusal=stream it carries a Turbo Stream that writes why
# in the page's notice, until the next reset. A move the gate makes is
# answered 204; after /tgate/reset?accepted=empty it is answered 200,
# typed as a Turbo Stream with nothing in it, which is what a bare
# `head :ok` sends where Turbo's own format is known.
# /tgate/reset puts the first tree back and redirects to /tgate: a
# refresh visits the page's own address, so a reset in the page's query
# would undo every move.
# /tgate/kept renders whatever tree the kept_tree cookie describes, as
# JSON: poetry_tree's options, and the rows, each its value (its text
# too), its options and the rows under it, or a group, its heading among
# its options. A proof writes the cookie again and refreshes the page: a
# change the server made, morphed in.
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
  @refusal = nil
  @accepted = nil

  class << self
    # The tree the server keeps: each parent's rows in order.
    def tree = LOCK.synchronize { @tree.transform_values(&:dup) }

    # What a refusal carries: "stream" for a Turbo Stream, else nothing.
    def refusal = LOCK.synchronize { @refusal }

    # What a move the gate makes is answered with: "empty" for a 200
    # with nothing in it, else a 204.
    def accepted = LOCK.synchronize { @accepted }

    # Puts the first tree back, and takes what a refusal carries and what
    # a move made is answered with from now on.
    def reset!(refusal = nil, accepted = nil)
      LOCK.synchronize do
        @tree = FIRST.transform_values(&:dup)
        @refusal = refusal
        @accepted = accepted
      end
    end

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
    self.class.reset!(params[:refusal], params[:accepted])
    redirect_to "/tgate"
  end

  def kept
    @kept = JSON.parse(cookies[:kept_tree], symbolize_names: true)
  end

  def update
    return refuse unless self.class.move(params[:id], params[:position], params[:parent_id])

    if request.headers["Accept"].to_s.include?("turbo-stream")
      accept
    else
      redirect_to "/tgate", status: :see_other
    end
  end

  private

  # A move made: 204, or a 200 typed as a Turbo Stream with nothing in
  # it when the gate was reset to answer so. The tree asks for the page
  # after either.
  def accept
    return head(:no_content) unless self.class.accepted == "empty"

    head :ok, content_type: "text/vnd.turbo-stream.html"
  end

  # A refusal: 422 with nothing, or with a stream that writes why in the
  # page's notice when the gate was reset to carry one.
  def refuse
    return head(:unprocessable_content) unless self.class.refusal == "stream"

    why = ERB::Util.html_escape("#{ROWS.fetch(params[:id], "That row")} stays where it is.")
    render body: %(<turbo-stream action="update" target="gate-notice"><template>#{why}</template></turbo-stream>),
           content_type: "text/vnd.turbo-stream.html", status: :unprocessable_content
  end
end
