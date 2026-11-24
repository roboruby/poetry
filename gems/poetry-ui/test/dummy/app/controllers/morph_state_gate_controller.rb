# frozen_string_literal: true

# The morph state gate (rake test:morph_state): a keyed page under a Turbo
# morphing refresh whose state the client changes - a tab, a typed value,
# a disclosure, a modal dialog with a form - across two refresh paths: the
# dialog's form posting and redirecting back (the optimistic-forms shape),
# and a stream-style refresh. The details cookie is the change the server
# makes on purpose, which the morph guard must let through. The notice
# cookie is the server's word on a second dialog, one with no trigger: the
# server opens it and closes it.
class MorphStateGateController < ApplicationController
  layout "stable_id_gate"

  def index
    @details = cookies[:details] == "1"
    @notice = cookies[:notice] == "1"
  end

  def save
    cookies[:details] = params[:details].presence || "1"
    redirect_to "/mgate", status: :see_other
  end

  # A dialog rendered open inside a Turbo Frame: it opens as it lands.
  def framed
    render layout: false
  end

  # The same in a Turbo Stream that appends it to the page.
  def streamed
    render layout: false, content_type: "text/vnd.turbo-stream.html"
  end
end
