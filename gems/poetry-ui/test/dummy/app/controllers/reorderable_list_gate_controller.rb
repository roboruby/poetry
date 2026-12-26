# frozen_string_literal: true

# The reorderable list gate (rake test:testers): a list whose order the
# server keeps, on the one layout that runs real Turbo and morphs a
# refresh. A move is answered the way an app answers it: 204 for Turbo
# (the list asks for a refresh), a 303 back for a form sent with no
# JavaScript, and 422 for the one row the gate will not move ("Pinned"),
# so a refused move can be proven. A refusal carries nothing, as a bare
# status does; after /rgate/reset?refusal=stream it carries a Turbo
# Stream that writes why in the page's notice, until the next reset. A
# move the gate makes is answered 204; after /rgate/reset?accepted=empty
# it is answered 200, typed as a Turbo Stream with nothing in it, which
# is what a bare `head :ok` sends where Turbo's own format is known.
# /rgate/reset puts the first order back and redirects to /rgate: a
# refresh visits the page's own address, so a reset in the page's query
# would undo every move.
class ReorderableListGateController < ApplicationController
  layout "stable_id_gate"

  ROWS = { "intro" => "Intro", "pricing" => "Pricing", "demo" => "Demo", "thanks" => "Thanks",
           "pinned" => "Pinned" }.freeze
  LOCK = Mutex.new
  @order = ROWS.keys
  @refusal = nil
  @accepted = nil

  class << self
    # The order the server keeps.
    def order = LOCK.synchronize { @order.dup }

    # What a refusal carries: "stream" for a Turbo Stream, else nothing.
    def refusal = LOCK.synchronize { @refusal }

    # What a move the gate makes is answered with: "empty" for a 200
    # with nothing in it, else a 204.
    def accepted = LOCK.synchronize { @accepted }

    # Puts the first order back, and takes what a refusal carries and what
    # a move made is answered with from now on.
    def reset!(refusal = nil, accepted = nil)
      LOCK.synchronize do
        @order = ROWS.keys
        @refusal = refusal
        @accepted = accepted
      end
    end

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
    self.class.reset!(params[:refusal], params[:accepted])
    redirect_to "/rgate"
  end

  def update
    return refuse unless self.class.move(params[:id], params[:position])

    if request.headers["Accept"].to_s.include?("turbo-stream")
      accept
    else
      redirect_to "/rgate", status: :see_other
    end
  end

  private

  # A move made: 204, or a 200 typed as a Turbo Stream with nothing in
  # it when the gate was reset to answer so. The list asks for the page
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
