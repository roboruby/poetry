# frozen_string_literal: true

# The morph state gate (rake test:morph_state): a keyed page under a Turbo
# morphing refresh whose state the client changes - a tab, a typed value,
# a disclosure, a modal dialog with a form - across two refresh paths: the
# dialog's form posting and redirecting back (the optimistic-forms shape),
# and a stream-style refresh. The details cookie is the change the server
# makes on purpose, which the morph guard must let through. The notice
# cookie is the server's word on a second dialog, one with no trigger: the
# server opens it and closes it. The region cookie puts a deferred region
# on the page and takes it off again. The files_open cookie names the
# folders the server renders open in a table whose rows open, and the
# files_extra cookie adds a file to the first of them. The picks cookie
# (a, b or c) is what the server has chosen in a form of boxes, tags and
# native controls.
class MorphStateGateController < ApplicationController
  layout "stable_id_gate"

  def index
    @details = cookies[:details] == "1"
    @notice = cookies[:notice] == "1"
    @region = cookies[:region] == "1"
    @files_state = Poetry::Ui::DataTable::State.from_params({}, sortable: [])
    @files_open = cookies[:files_open].to_s.split(",")
    @picks = cookies[:picks].presence || "a"
    @files = gate_files(extra: cookies[:files_extra] == "1")
  end

  # Poetry's own choices, by the picks cookie, and a table of rows to
  # tick, by the rows cookie.
  def choices
    @picks = cookies[:picks].presence || "a"
    @files_state = Poetry::Ui::DataTable::State.from_params({}, sortable: [])
    @rows = (cookies[:rows].presence || "one.two.three").split(".")
  end

  def save
    cookies[:details] = params[:details].presence || "1"
    redirect_to "/mgate", status: :see_other
  end

  # A dialog rendered open inside a Turbo Frame: it opens as it lands.
  def framed
    render layout: false
  end

  # What a deferred region loads, for whichever frame asks: a count of its
  # own renders (the change the server makes each time it is asked), a
  # disclosure and a field.
  def region
    @frame = request.headers["Turbo-Frame"].presence || "gate-region"
    @renders = cookies[:region_renders].to_i + 1
    cookies[:region_renders] = @renders
    render layout: false
  end

  # The same in a Turbo Stream that appends it to the page.
  def streamed
    render layout: false, content_type: "text/vnd.turbo-stream.html"
  end

  private

  # Two folders and a file. Docs holds a folder (which holds a file) and a
  # file, and with extra: a second file after them; Photos holds one.
  def gate_files(extra:)
    docs = [{ name: "Plans", children: [{ name: "Q1" }] }, { name: "Budget" }]
    docs << { name: "Notes" } if extra
    [{ name: "Docs", children: docs }, { name: "Photos", children: [{ name: "Harbour" }] }, { name: "Readme" }]
  end
end
