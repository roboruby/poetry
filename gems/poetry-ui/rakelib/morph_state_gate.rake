# frozen_string_literal: true

# The morph guard gate: proves in a real browser that the state the client
# changes on a keyed page survives a Turbo morphing refresh - the selected
# tab, a typed value, a composer's draft (with the emptiness its root
# reads from it), an expanded disclosure, a modal dialog - while a
# change the server made on purpose (the details cookie) still lands, and
# that a dialog closes on its own form's successful submission. Two refresh
# paths: the dialog's form posting and redirecting back, and a stream-style
# refresh (Turbo.session.refresh). A deferred region is held to the same:
# what it loaded stays on screen through the morph and is refreshed by
# morphing, and the region goes when the server stops rendering it. A
# table whose rows open keeps the rows a person opened open and the ones
# they closed closed, takes the folder the server opens, and shows a row
# the server adds under a folder the person opened, and the widths of the
# columns a person sized stay written. A form control says one thing in
# all it is made of - what it draws, its aria, what it posts - whether the
# person's or the server's, and a reset gives the server's last. Poetry's
# own controls over a hidden input are held to the same on a page of their
# own, with a table whose ticks stay with their rows
# (support/morph_choices.rb), the date and time fields, whose segments the
# browser builds, on another (support/morph_dates.rb), and the fields that
# draw what is typed into them, with a questionnaire, on a third
# (support/morph_fields.rb), and fields given no id, which a render puts
# in another order, on a fourth (support/morph_orders.rb), where a choice
# made in one with no id goes with it too (support/morph_moves.rb). An agent's
# calls to a tool of the page run once for one answer, on a fifth
# (support/morph_calls.rb). What is open - a popup out in its container, a
# dialog, a shared viewport's panel, a sidebar's mobile sheet - stays open
# where it is, with the server's content in it, on two pages more
# (support/morph_panels.rb). What controllers mark on their own elements,
# which the server cannot render, says the same after a render that
# changes nothing, on a page of its own (support/morph_marks.rb). What is
# typed and ticked in rows that post under one name goes with its row
# (support/morph_rows.rb), and the reader of a transcript is where they
# were when the page comes back (support/morph_thread.rb).
# Browser-gated like morph_identity.

require_relative "support/morph_calls"
require_relative "support/morph_choices"
require_relative "support/morph_dates"
require_relative "support/morph_fields"
require_relative "support/morph_moves"
require_relative "support/morph_orders"
require_relative "support/morph_panels"
require_relative "support/morph_marks"
require_relative "support/morph_rows"
require_relative "support/morph_thread"

namespace :test do
  desc "Morph state gate: client-changed state survives a Turbo morph, server changes still land"
  task morph_state: :"browser:assets" do
    session = poetry_ui_browser_session
    failures = []
    wait_ready = lambda do
      raise "gate page never booted" unless session.has_css?("html[data-poetry-ready]", wait: 10)
    end
    # The page's own counters: morphs landed, and what the dialog saw.
    morphs = -> { session.evaluate_script("window.__mgateMorphs || 0") }
    wait_morphs = lambda do |count|
      Timeout.timeout(10) { sleep 0.05 until morphs.call >= count }
    rescue Timeout::Error
      raise "morph #{count} never landed (#{morphs.call} so far)"
    end
    state = <<~JS
      (() => {
        const dialog = document.getElementById("gate-dialog-content")
        return {
          tabTwo: document.getElementById("gate-tabs-trigger-two").getAttribute("aria-selected"),
          panelTwoHidden: document.getElementById("gate-tabs-panel-two").hidden,
          input: document.getElementById("gate-input").value,
          draft: document.getElementById("gate-composer-input").value,
          composerEmpty: document.getElementById("gate-composer").hasAttribute("data-empty"),
          localOpen: document.getElementById("gate-local").hasAttribute("data-open"),
          localBodyHidden: document.getElementById("gate-local-content").hidden,
          detailsOpen: document.getElementById("gate-details").hasAttribute("data-open"),
          dialogOpen: dialog.open,
          dialogModal: dialog.matches(":modal"),
          details: document.getElementById("details-flag").dataset.details
        }
      })()
    JS
    instrument = <<~JS
      window.__mgateMorphs = 0; window.__mgateLog = []
      const log = (entry) => window.__mgateLog.push(entry)
      document.addEventListener("turbo:morph", () => { window.__mgateMorphs += 1; log("morph") })
      document.addEventListener("turbo:render", (e) => log("render:" + (e.detail && e.detail.renderMethod)))
      document.addEventListener("turbo:before-cache", () => log("before-cache"))
      document.addEventListener("turbo:before-morph-element", (e) => {
        if (e.target.id === "gate-dialog-content") log("dialog-element:" + (e.defaultPrevented ? "skipped" : "morphed"))
      })
      document.addEventListener("turbo:before-morph-attribute", (e) => {
        if (e.target.id === "gate-dialog-content") log(e.detail.attributeName + ":" + e.detail.mutationType + ":" + (e.defaultPrevented ? "kept" : "synced"))
      })
      document.getElementById("gate-dialog-content").addEventListener("close", () => log("dialog-close"))
    JS
    interact = <<~JS
      document.getElementById("gate-tabs-trigger-two").click();
      const input = document.getElementById("gate-input");
      input.value = "typed"; input.dispatchEvent(new Event("input", { bubbles: true }));
      const draft = document.getElementById("gate-composer-input");
      draft.value = "a draft"; draft.dispatchEvent(new Event("input", { bubbles: true }));
      document.querySelector("#gate-local [data-slot=collapsible-trigger]").click();
    JS
    open_dialog = "[...document.querySelectorAll('button')].find((b) => b.textContent.trim() === 'Open dialog').click()"

    session.visit("/mgate")
    wait_ready.call
    session.execute_script(instrument)
    session.execute_script(interact)
    session.execute_script(open_dialog)
    raise "setup: the dialog did not open" unless session.has_css?("#gate-dialog-content[open]", wait: 5)

    before = session.evaluate_script(state)
    raise "setup: the page did not take the client's state (#{before})" unless
      before["tabTwo"] == "true" && before["input"] == "typed" && before["localOpen"] &&
      before["draft"] == "a draft" && before["composerEmpty"] == false

    # Path 1: the dialog's own form posts and redirects back - a morph
    # refresh. The client's tab, value and disclosure survive, the server's
    # cookie-driven disclosure opens, the dialog closes (its own submit,
    # through its exit animation).
    session.execute_script("document.getElementById('gate-save').click()")
    wait_morphs.call(1)
    raise "form path: the cookie never reached the page" unless
      session.has_css?("#details-flag[data-details='1']", wait: 10)

    closed = session.has_no_css?("#gate-dialog-content[open]", wait: 5)
    after = session.evaluate_script(state)
    failures << "form path: tab two was reset" unless after["tabTwo"] == "true" && after["panelTwoHidden"] == false
    failures << "form path: the typed value was reset" unless after["input"] == "typed"
    failures << "form path: the composer's draft was reset" unless after["draft"] == "a draft"
    failures << "form path: the composer reads empty over a draft" if after["composerEmpty"]
    failures << "form path: the disclosure closed" unless after["localOpen"] && after["localBodyHidden"] == false
    failures << "form path: the server's disclosure did not open (a server change was blocked)" unless
      after["detailsOpen"]
    failures << "form path: the dialog stayed open after its own submit" unless closed

    # Path 2: a stream-style refresh with the dialog open again - no
    # snapshot, no before-cache close - keeps the modal dialog and the rest.
    session.execute_script(open_dialog)
    raise "refresh path: the dialog did not reopen" unless session.has_css?("#gate-dialog-content[open]", wait: 5)

    landed = morphs.call
    session.execute_script("Turbo.session.refresh(location.href)")
    wait_morphs.call(landed + 1)
    final = session.evaluate_script(state)
    failures << "refresh path: the modal dialog closed" unless final["dialogOpen"] && final["dialogModal"]
    failures << "refresh path: tab two was reset" unless final["tabTwo"] == "true" && final["panelTwoHidden"] == false
    failures << "refresh path: the typed value was reset" unless final["input"] == "typed"
    failures << "refresh path: the composer's draft was reset" unless final["draft"] == "a draft"
    failures << "refresh path: the composer reads empty over a draft" if final["composerEmpty"]
    failures << "refresh path: the expanded disclosure closed" unless final["localOpen"]
    failures << "refresh path: the server's disclosure closed" unless final["detailsOpen"]

    # Path 3: the server's word on a dialog with no trigger (open: from the
    # notice cookie). A render that turns it on opens it as a modal, the
    # next render leaves it so, a person's close outlasts a render that
    # still says open, a page that arrives with it on opens it, and a
    # render that turns it off closes it.
    notice = <<~JS
      (() => {
        const dialog = document.getElementById("gate-notice-content")
        let modal = false
        try { modal = dialog.matches(":modal") } catch (error) { modal = false }
        return { open: dialog.open, modal: modal, marked: dialog.hasAttribute("data-open") }
      })()
    JS
    refresh = lambda do
      landed = morphs.call
      session.execute_script("Turbo.session.refresh(location.href)")
      wait_morphs.call(landed + 1)
    end
    notice_open = -> { session.has_css?("#gate-notice-content[open][data-open]", wait: 5) }
    notice_closed = -> { session.has_no_css?("#gate-notice-content[open]", visible: :all, wait: 5) }
    close_notice = "document.querySelector('#gate-notice-content [data-slot=dialog-close]').click()"

    session.execute_script("document.querySelector('#gate-dialog-content [data-slot=dialog-close]').click()")
    raise "server path: the first dialog did not close" unless
      session.has_no_css?("#gate-dialog-content[open]", visible: :all, wait: 5)
    raise "server path: the notice was open before the server said so" if session.evaluate_script(notice)["open"]

    session.execute_script("document.cookie = 'notice=1; path=/'")
    refresh.call
    failures << "server path: a render that turned open on did not open the dialog" unless notice_open.call
    failures << "server path: the dialog the server opened is not modal" unless session.evaluate_script(notice)["modal"]

    refresh.call
    held = session.evaluate_script(notice)
    failures << "server path: the next render closed the dialog the server opened (#{held})" unless
      held["open"] && held["modal"] && held["marked"]

    session.execute_script(close_notice)
    raise "server path: the notice did not close on its own button" unless notice_closed.call

    refresh.call
    failures << "server path: a render that still says open reopened what the person closed" if
      session.evaluate_script(notice)["open"]

    session.visit("/mgate")
    wait_ready.call
    session.execute_script(instrument)
    failures << "server path: a page that arrived with open on did not open the dialog" unless notice_open.call
    failures << "server path: the dialog opened on arrival is not modal" unless session.evaluate_script(notice)["modal"]

    refresh.call
    arrived = session.evaluate_script(notice)
    failures << "server path: a render closed the dialog opened on arrival (#{arrived})" unless
      arrived["open"] && arrived["modal"] && arrived["marked"]

    session.execute_script("document.cookie = 'notice=0; path=/'")
    refresh.call
    failures << "server path: a render that turned open off did not close the dialog" unless notice_closed.call

    # Path 4: a dialog that arrives already open and has no trigger on the
    # page - loaded into a Turbo Frame (and loaded again, a new element
    # each time), then appended by a Turbo Stream. Each opens as it lands.
    landed_open = lambda do |id|
      session.has_css?("##{id}-content[open][data-open]", wait: 5) && session.evaluate_script(<<~JS)
        (() => {
          try { return document.getElementById("#{id}-content").matches(":modal") } catch (error) { return false }
        })()
      JS
    end
    close_landed = lambda do |id|
      session.execute_script("document.querySelector('##{id}-content [data-slot=dialog-close]').click()")
      raise "arrival path: #{id} did not close on its own button" unless
        session.has_no_css?("##{id}-content[open]", visible: :all, wait: 5)
    end

    session.execute_script("document.getElementById('gate-frame-link').click()")
    failures << "arrival path: a dialog loaded into a frame did not open as a modal" unless
      landed_open.call("gate-framed")
    close_landed.call("gate-framed")
    session.execute_script("document.getElementById('gate-frame-link').click()")
    failures << "arrival path: the frame loaded again did not open its dialog again" unless
      landed_open.call("gate-framed")
    close_landed.call("gate-framed")

    session.execute_script("document.getElementById('gate-stream-link').click()")
    failures << "arrival path: a dialog appended by a stream did not open as a modal" unless
      landed_open.call("gate-streamed")

    # Path 5: a deferred region. The region cookie puts it on the page; it
    # loads; the reader opens a disclosure and types in it. A morphing
    # refresh then leaves what it loaded on screen (never the placeholder
    # again), keeps the same elements and what the reader did, and brings
    # the server's change in by morphing the frame. A render without the
    # region takes it off the page, and a render with it again loads it new.
    region = <<~JS
      (() => {
        const frame = document.getElementById("gate-region")
        if (!frame) return { present: false }
        const count = document.getElementById("gate-region-count")
        const local = document.getElementById("gate-region-local")
        const body = document.getElementById("gate-region-local-content")
        const field = document.getElementById("gate-region-input")
        return {
          present: true, complete: frame.hasAttribute("complete"), refresh: frame.getAttribute("refresh"),
          count: count ? Number(count.dataset.count) : null,
          sameNode: !!window.__mgateRegionNode && window.__mgateRegionNode.isConnected,
          gone: window.__mgateRegionGone || 0, frameMorphs: window.__mgateFrameMorphs || 0,
          open: !!local && local.hasAttribute("data-open"), bodyHidden: body ? body.hidden : null,
          input: field ? field.value : null
        }
      })()
    JS
    watch_region = <<~JS
      const frame = document.getElementById("gate-region")
      window.__mgateRegionNode = document.getElementById("gate-region-local")
      window.__mgateRegionGone = 0; window.__mgateFrameMorphs = 0
      new MutationObserver(() => {
        if (!document.getElementById("gate-region-count")) window.__mgateRegionGone += 1
      }).observe(frame, { childList: true, subtree: true })
      document.addEventListener("turbo:before-frame-morph", (e) => {
        if (e.target.id === "gate-region") window.__mgateFrameMorphs += 1
      })
      document.querySelector("#gate-region-local [data-slot=collapsible-trigger]").click()
      const field = document.getElementById("gate-region-input")
      field.value = "typed"; field.dispatchEvent(new Event("input", { bubbles: true }))
    JS
    region_loaded = lambda do
      session.execute_script("document.getElementById('gate-region')?.scrollIntoView({ block: 'center' })")
      session.has_css?("#gate-region[complete] #gate-region-count", wait: 5)
    end
    region_count = -> { session.evaluate_script(region)["count"] }

    session.visit("/mgate")
    wait_ready.call
    session.execute_script(instrument)
    session.execute_script("document.cookie = 'region=1; path=/'")
    refresh.call
    raise "region path: the deferred region never loaded" unless region_loaded.call

    first = region_count.call
    session.execute_script(watch_region)
    refresh.call
    begin
      Timeout.timeout(10) { sleep 0.05 until region_count.call == first + 1 }
    rescue Timeout::Error
      raise "region path: the region was not loaded again after the refresh (#{session.evaluate_script(region)})"
    end
    raise "region path: the refreshed region never finished loading" unless
      session.has_css?("#gate-region[complete]", wait: 5)

    kept = session.evaluate_script(region)
    failures << "region path: the loaded content left the screen during the refresh (#{kept})" unless kept["gone"].zero?
    failures << "region path: the region's elements were replaced (#{kept})" unless kept["sameNode"]
    failures << "region path: the frame was not refreshed by morphing (#{kept})" unless kept["frameMorphs"] >= 1
    failures << "region path: the disclosure in the region closed (#{kept})" unless
      kept["open"] && kept["bodyHidden"] == false
    failures << "region path: the value typed in the region was reset (#{kept})" unless kept["input"] == "typed"
    failures << "region path: the frame is left asking Turbo to refresh it (#{kept})" unless
      kept["refresh"].nil? && kept["complete"]

    # The second region was two screens down through both refreshes and has
    # loaded nothing: reached now, it loads.
    failures << "region path: the far region loaded before it was reached" if
      session.has_css?("#gate-region-far[complete]", wait: 0)
    session.execute_script("document.getElementById('gate-region-far').scrollIntoView({ block: 'center' })")
    failures << "region path: a region not yet loaded at the refresh never loaded once reached" unless
      session.has_css?("#gate-region-far[complete] #gate-region-far-count", wait: 5)

    session.execute_script("document.cookie = 'region=0; path=/'")
    refresh.call
    failures << "region path: a render without the regions left one on the page" unless
      session.has_no_css?("#gate-region, #gate-region-far", visible: :all, wait: 5)

    session.execute_script("document.cookie = 'region=1; path=/'")
    refresh.call
    failures << "region path: a render with the region again did not load it" unless region_loaded.call
    again = session.evaluate_script(region)
    failures << "region path: the region loaded again came back with the old state (#{again})" if again["open"]

    # Path 6: a table whose rows open. The server renders Docs and Photos
    # closed. A person opens Docs; a morph leaves it open, its chevron
    # named for what a press does next and its row marked. The files_open
    # cookie then has the server open Photos, which the person never
    # touched: that lands. The person closes Photos; a render that still
    # says open leaves it closed. And a file the server adds to Docs, which
    # the server still renders closed and so renders hidden, shows.
    files = <<~JS
      (() => {
        const rows = [...document.querySelectorAll("#gate-files tbody tr")]
        const says = (id) => {
          const toggle = document.getElementById(id + "-toggle")
          return [toggle.getAttribute("aria-expanded"), toggle.getAttribute("aria-label"),
                  document.getElementById(id).hasAttribute("data-expanded")]
        }
        return {
          showing: rows.filter((row) => row.getClientRects().length > 0)
                       .map((row) => row.querySelector("[data-slot=data-table-tree-label]").textContent),
          docs: says("gate-files-row-1"), photos: says("gate-files-row-2")
        }
      })()
    JS
    press_chevron = lambda do |row|
      session.execute_script("document.getElementById('gate-files-row-#{row}-toggle').click()")
    end
    open_folder = ["true", "Collapse", true]
    shut_folder = ["false", "Expand", false]

    session.visit("/mgate")
    wait_ready.call
    session.execute_script(instrument)
    session.execute_script("document.cookie = 'region=0; path=/'; document.cookie = 'files_open=; path=/'; " \
                           "document.cookie = 'files_extra=0; path=/'")
    refresh.call
    rows_first = session.evaluate_script(files)
    raise "rows path: the table did not arrive with both folders closed (#{rows_first})" unless
      rows_first["showing"] == %w[Docs Photos Readme]

    press_chevron.call("1")
    rows_opened = session.evaluate_script(files)
    raise "rows path: a press did not open Docs (#{rows_opened})" unless
      rows_opened["showing"] == %w[Docs Plans Budget Photos Readme] && rows_opened["docs"] == open_folder

    refresh.call
    rows_kept = session.evaluate_script(files)
    failures << "rows path: the rows a person opened were hidden by the morph (#{rows_kept})" unless
      rows_kept["showing"] == %w[Docs Plans Budget Photos Readme]
    failures << "rows path: the open folder lost its state, its name or its mark (#{rows_kept})" unless
      rows_kept["docs"] == open_folder

    session.execute_script("document.cookie = 'files_open=Photos; path=/'")
    refresh.call
    rows_served = session.evaluate_script(files)
    failures << "rows path: the folder the server opened did not open, a server change blocked (#{rows_served})" unless
      rows_served["showing"] == %w[Docs Plans Budget Photos Harbour Readme] && rows_served["photos"] == open_folder
    failures << "rows path: the folder the person opened closed when the server opened another (#{rows_served})" unless
      rows_served["docs"] == open_folder

    press_chevron.call("2")
    refresh.call
    rows_closed = session.evaluate_script(files)
    failures << "rows path: a render that still says open reopened the folder a person closed (#{rows_closed})" unless
      rows_closed["showing"] == %w[Docs Plans Budget Photos Readme] && rows_closed["photos"] == shut_folder

    session.execute_script("document.cookie = 'files_extra=1; path=/'")
    refresh.call
    rows_added = session.evaluate_script(files)
    failures << "rows path: a row the server added under an opened folder stayed hidden (#{rows_added})" unless
      rows_added["showing"] == %w[Docs Plans Budget Notes Photos Readme]

    refresh.call
    rows_held = session.evaluate_script(files)
    failures << "rows path: the added row was hidden by the next morph (#{rows_held})" unless
      rows_held["showing"] == %w[Docs Plans Budget Notes Photos Readme]
    session.execute_script("document.cookie = 'files_open=; path=/'; document.cookie = 'files_extra=0; path=/'")

    # Path 7: columns a person sizes, on the same table. Nothing is written
    # until a handle is used. A person widens the first column with the
    # keys; a morph keeps the widths written on the table and its header
    # cells (the server renders no style there, and would take them away),
    # and each handle says its width again. A row the server adds, and a
    # folder it opens, still land.
    sized = <<~JS
      (() => {
        const table = document.querySelector("#gate-files table")
        const heads = [...table.querySelectorAll("thead th")]
        const handle = table.querySelector("[data-slot=table-resizer]")
        return {
          written: heads.map((head) => head.style.width).concat([table.style.width, table.style.tableLayout]),
          drawn: heads.map((head) => Math.round(head.getBoundingClientRect().width)),
          says: [handle.getAttribute("aria-valuenow"), handle.getAttribute("aria-valuetext")],
          rows: table.querySelectorAll("tbody tr").length
        }
      })()
    JS

    session.visit("/mgate")
    wait_ready.call
    session.execute_script(instrument)
    columns_first = session.evaluate_script(sized)
    raise "columns path: widths were written before a handle was used (#{columns_first})" unless
      columns_first["written"] == ["", "", "", ""]

    session.execute_script("document.querySelector('#gate-files [data-slot=table-resizer]').focus()")
    3.times { session.driver.browser.keyboard.type(:Right) }
    columns_sized = session.evaluate_script(sized)
    raise "columns path: the keys did not size the column (#{columns_first} then #{columns_sized})" unless
      columns_sized["drawn"][0] == columns_first["drawn"][0] + 30 && columns_sized["written"].last == "fixed"

    refresh.call
    columns_kept = session.evaluate_script(sized)
    failures << "columns path: the morph took the widths away (#{columns_sized} then #{columns_kept})" unless
      columns_kept["written"] == columns_sized["written"] && columns_kept["drawn"] == columns_sized["drawn"]
    failures << "columns path: the handle no longer says its column's width (#{columns_kept})" unless
      columns_kept["says"] == columns_sized["says"]

    session.execute_script("document.cookie = 'files_extra=1; path=/'")
    refresh.call
    columns_served = session.evaluate_script(sized)
    failures << "columns path: a row the server added did not land in a sized table (#{columns_served})" unless
      columns_served["rows"] == columns_kept["rows"] + 1 && columns_served["written"] == columns_sized["written"]
    session.execute_script("document.cookie = 'files_extra=0; path=/'")

    # Path 8: controls that post, all rendered by the picks cookie. What a
    # control draws, says and posts is one state: the server's while no
    # one has touched it, the person's while it differs from the server's,
    # and the server's again once it was changed back or the server came
    # to agree. A reset after any of these gives the server's last.
    picks = <<~JS
      (() => {
        const posted = new FormData(document.getElementById("gate-picks"))
        const names = ["checked", "unchecked", "indeterminate"]
        const wears = (part) => names.filter((name) => part.hasAttribute("data-" + name)).join("+")
        const said = { true: "checked", false: "unchecked", mixed: "indeterminate" }
        const box = (name) => {
          const control = document.getElementById("gate-" + name)
          const input = document.getElementById(control.getAttribute("data-poetry--core--checked-input-id-value"))
          const held = input.indeterminate ? "indeterminate" : input.checked ? "checked" : "unchecked"
          const all = [said[control.getAttribute("aria-checked")], wears(control), held,
                       ...[...control.children].map(wears)]
          const posts = posted.getAll(name).includes("1")
          const one = new Set(all).size === 1 && posts === (all[0] === "checked")
          return one ? all[0] : all.join("/") + (posts ? " posts" : " posts nothing")
        }
        const drawn = [...document.querySelectorAll("#gate-tags [data-selected]")].map((tag) => tag.dataset.value).join()
        const tags = posted.getAll("tag[]").concat(posted.getAll("tag")).join()
        return {
          box: box("box"), switch: box("switch"),
          group: ["all", "one", "two", "three"].map(box),
          tag: drawn === tags ? drawn : drawn + " posts " + tags,
          radio: posted.get("radio"), select: posted.get("select"), text: posted.get("text"), area: posted.get("area")
        }
      })()
    JS
    on = "checked"
    off = "unchecked"
    mixed = "indeterminate"
    natives = ->(value) { %w[tag radio select text area].to_h { |name| [name, value] } }
    rendered = {
      "a" => { "box" => off, "switch" => on, "group" => [off, off, off, off], **natives.call("a") },
      "b" => { "box" => on, "switch" => off, "group" => [mixed, on, off, off], **natives.call("b") },
      "c" => { "box" => mixed, "switch" => on, "group" => [on, on, on, on], **natives.call("c") }
    }
    serve_picks = lambda do |value|
      session.execute_script("document.cookie = 'picks=#{value}; path=/'")
      refresh.call
    end
    start_picks = lambda do |value|
      session.execute_script("document.cookie = 'picks=#{value}; path=/'")
      session.visit("/mgate")
      wait_ready.call
      session.execute_script(instrument)
      raise "picks path: the form did not arrive as rendered (#{session.evaluate_script(picks)})" unless
        session.evaluate_script(picks) == rendered[value]
    end
    pick = lambda do |value, *boxes|
      session.execute_script(<<~JS)
        for (const name of #{boxes.to_json}) document.getElementById("gate-" + name).click()
        document.querySelector("#gate-tags [data-value='#{value}']").click()
        const form = document.getElementById("gate-picks")
        form.querySelector("[name=radio][value='#{value}']").click()
        for (const name of ["select", "text", "area"]) form.elements[name].value = "#{value}"
      JS
    end
    expect_picks = lambda do |step, wanted|
      found = session.evaluate_script(picks)
      wrong = wanted.reject { |name, state| found[name] == state }
      return if wrong.empty?

      said = wrong.map { |name, state| "#{name} is #{found[name]}, not #{state}" }
      failures << "picks path: #{step}: #{said.join("; ")}"
    end
    reset_picks = lambda do |step, value|
      session.evaluate_async_script(<<~JS)
        document.getElementById("gate-picks").reset()
        requestAnimationFrame(() => requestAnimationFrame(() => arguments[0]()))
      JS
      expect_picks.call("#{step}, then a reset", rendered[value])
    end

    %w[a b c].permutation(2) do |from, to|
      start_picks.call(from)
      serve_picks.call(to)
      expect_picks.call("untouched, #{from} to #{to}", rendered[to])
      reset_picks.call("untouched, #{from} to #{to}", to)
    end

    # The person's: the box and the switch pressed, the second row ticked.
    mine = { "box" => on, "switch" => off, "group" => [mixed, off, on, off], **natives.call("b") }
    start_picks.call("a")
    pick.call("b", "box", "switch", "two")
    expect_picks.call("as the person left it", mine)
    serve_picks.call("a")
    expect_picks.call("the person's, the server says the same again", mine)
    serve_picks.call("c")
    # The rows no one touched are the server's; the parent says so.
    expect_picks.call("the person's, the server says another", mine.merge("group" => [on, on, on, on]))
    reset_picks.call("the person's, the server says another", "c")

    start_picks.call("a")
    pick.call("b", "box", "switch", "two")
    pick.call("a", "box", "switch", "two")
    expect_picks.call("changed and changed back", rendered["a"])
    serve_picks.call("b")
    expect_picks.call("changed and changed back, then the server's", rendered["b"])

    start_picks.call("a")
    pick.call("b", "box", "switch", "one")
    serve_picks.call("b")
    expect_picks.call("the server came to agree", rendered["b"])
    serve_picks.call("c")
    expect_picks.call("the server came to agree, then says another", rendered["c"])
    reset_picks.call("the server came to agree, then says another", "c")
    session.execute_script("document.cookie = 'picks=a; path=/'")
    log = session.evaluate_script("window.__mgateLog")

    failures.concat(PoetryMorphChoices.new(session).failures)
    failures.concat(PoetryMorphDates.new(session).failures)
    failures.concat(PoetryMorphFields.new(session).failures)
    failures.concat(PoetryMorphOrders.new(session).failures)
    failures.concat(PoetryMorphMoves.new(session).failures)
    failures.concat(PoetryMorphCalls.new(session).failures)
    failures.concat(PoetryMorphPanels.new(session).failures)
    failures.concat(PoetryMorphMarks.new(session).failures)
    failures.concat(PoetryMorphRows.new(session).failures)
    failures.concat(PoetryMorphThread.new(session).failures)

    if failures.any?
      abort "Morph state gate FAILED:\n  #{failures.join("\n  ")}\n  after: #{after.inspect}\n  " \
            "final: #{final.inspect}\n  log: #{log.inspect}"
    end

    puts "Morph state gate: date and time fields keep their segments, what a person typed in them, whole " \
         "or half, and their focus, and take what the server changes; the client's tab, value, " \
         "disclosure and modal dialog survive a Turbo morph; " \
         "the server's change lands; the dialog closes on its own submit; a dialog the server opens is " \
         "modal, stays through the next render, stays closed once a person closes it, and closes when " \
         "the server says so; a dialog that lands in a frame or a stream already open opens as a modal; " \
         "a deferred region keeps what it loaded through a morph, is refreshed by morphing, still " \
         "loads when the refresh came before it was reached, and goes when the server stops rendering it; " \
         "a table whose rows open keeps what a person opened and closed, takes the folder the server " \
         "opens, and shows a row the server adds under a folder the person opened; the widths of " \
         "columns a person sized stay written through a morph, and what the server adds still lands; " \
         "a box, a switch, a select-all box, a tag and the browser's own controls each draw, say and post " \
         "one state through a morph, the person's while it differs from the server's, and a reset gives " \
         "the server's last; so does each control Poetry draws over a hidden input; and a tick in a table " \
         "stays with its row whatever the render adds, takes away or moves; a code, a masked field and a " \
         "questionnaire draw what they post, a caret stays where it was, and the question a person went to stays " \
         "open; text typed in a field with no id stays with that field, and with it the focus, wherever a render " \
         "puts it; a tick, a pick, a list, a slider, a tag and a day chosen in a field with no id stay with that " \
         "field or are let go, never in another; " \
         "an agent's call runs once for one answer, and one the server changed asks again; " \
         "everything that opens stays open through a morph of the page, a frame or a stream, with ids a caller " \
         "gave or ids made anew, with its focus, its layers and the server's new content; and what controllers " \
         "mark on their own elements says the same after a render that changes nothing"
  end
end
