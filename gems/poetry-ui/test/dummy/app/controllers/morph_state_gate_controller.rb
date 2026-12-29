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
# native controls. The fields cookie says what the server renders of the
# date and time fields, on a page of their own. The order cookie names
# the fields given no id, in their order, on another. The calls cookie
# is the argument of the tool calls the server asks the page to run.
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

  # The date and time fields, by the fields cookie: what it says of a
  # field is added to the value it has when nothing is said.
  def dates
    said = JSON.parse(cookies[:fields].presence || "{}")
    served = { "extra" => nil, "due" => { value: "2026-06-10" }, "empty" => {}, "at" => { value: "09:30" },
               "starts" => { value: "2026-06-10T09:30" }, "plain" => { value: "2026-06-10" } }
    @order = said.fetch("order", served.keys)
    @due_label = said.fetch("label", "Due")
    @fields = served.to_h do |name, options|
      [name, said.key?(name) ? said[name] && (options || {}).merge(said[name].symbolize_keys) : options]
    end
  end

  # The fields that draw what is typed, and a questionnaire, by the picks
  # cookie; the question cookie names the question the server opens, and
  # the code cookie a code of its own.
  def fields
    @code = cookies[:code].presence
    @picks = cookies[:picks].presence || "a"
    @question = cookies[:question].presence || "one"
  end

  # Fields given no id, in the order the order cookie names.
  def orders
    @order = cookies[:order].to_s.split(",")
  end

  # An agent's calls to a tool of the page, by the calls cookie: one that
  # asks the person and one that does not, on the page and in a frame. The
  # server goes on rendering them whatever the page answered.
  def calls
    @tab = cookies[:calls].presence || "pricing"
  end

  def framed_calls
    @tab = cookies[:calls].presence || "pricing"
    render layout: false
  end

  # What the page posts once a call is answered.
  def answer_call = head(:no_content)

  # A page without calls, to go to and come back from.
  def away
    render html: "Away", layout: true
  end

  # Everything that opens, by the round cookie, which its text names, and
  # the ids cookie: with changing in it no caller gives an id, so each
  # render makes new ones. The open cookie names what the server renders
  # open, and the twins cookie adds popovers and dialogs no one can tell
  # apart. The record cookie adds a dialog that deletes a record and a menu
  # of its actions, and says which record.
  def panels
    panel_cookies
    @open = cookies[:open]
    @twins = cookies[:twins] == "1"
    @record = cookies[:record].presence
  end

  # A shell with a sidebar, by the same two cookies.
  def shell
    panel_cookies
  end

  # What controllers mark on their own elements, by the marks cookie.
  def marks
    @marks = cookies[:marks].presence || "a"
  end

  # A transcript, by the thread cookie: where it opens and how many
  # messages it has.
  def thread
    opens, messages = cookies[:thread].to_s.split(".")
    @opens = (opens.presence || "end").to_sym
    @messages = (messages || 30).to_i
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

  def panel_cookies
    @round = cookies[:round].to_i
    @named = cookies[:ids] != "changing"
  end

  # Two folders and a file. Docs holds a folder (which holds a file) and a
  # file, and with extra: a second file after them; Photos holds one.
  def gate_files(extra:)
    docs = [{ name: "Plans", children: [{ name: "Q1" }] }, { name: "Budget" }]
    docs << { name: "Notes" } if extra
    [{ name: "Docs", children: docs }, { name: "Photos", children: [{ name: "Harbour" }] }, { name: "Readme" }]
  end
end
