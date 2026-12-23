# frozen_string_literal: true

# The reorderable list gate (rake test:testers): a list whose order the
# server keeps, on the one layout that runs real Turbo and morphs a
# refresh. A move is answered the way an app answers it: 204 for Turbo
# (the list asks for a refresh), a 303 back for a form sent with no
# JavaScript, and 422 for the one row the gate will not move ("Pinned"),
# so a refused move can be proven. /rgate/reset puts the first order
# back and redirects to /rgate: a refresh visits the page's own address,
# so a reset in the page's query would undo every move.
class ReorderableListGateController < ApplicationController
  layout "stable_id_gate"

  ROWS = { "intro" => "Intro", "pricing" => "Pricing", "demo" => "Demo", "thanks" => "Thanks",
           "pinned" => "Pinned" }.freeze
  LOCK = Mutex.new
  @order = ROWS.keys

  class << self
    # The order the server keeps.
    def order = LOCK.synchronize { @order.dup }

    # Puts the first order back.
    def reset! = LOCK.synchronize { @order = ROWS.keys }

    # Makes one move, read as the positioning gem reads it; nil for a move
    # it will not make.
    def move(key, position)
      LOCK.synchronize do
        moved = moved(@order, key, position)
        @order = moved if moved
        moved
      end
    end

    private

    def moved(order, key, position)
      rest = order - [key]
      return if rest.size == order.size || key == "pinned"

      case position
      when "first" then [key, *rest]
      when "last" then [*rest, key]
      else
        side, other = JSON.parse(position.to_s).first
        index = rest.index(other.to_s)
        rest.insert(side == "before" ? index : index + 1, key) if index && %w[before after].include?(side)
      end
    rescue JSON::ParserError, NoMethodError
      nil
    end
  end

  def index
    @order = self.class.order
  end

  def reset
    self.class.reset!
    redirect_to "/rgate"
  end

  def update
    return head(:unprocessable_content) unless self.class.move(params[:id], params[:position])

    if request.headers["Accept"].to_s.include?("turbo-stream")
      head :no_content
    else
      redirect_to "/rgate", status: :see_other
    end
  end
end
