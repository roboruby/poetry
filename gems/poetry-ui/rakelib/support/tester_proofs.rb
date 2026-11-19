# frozen_string_literal: true

require "tmpdir"

# The shipped interaction testers (lib/poetry/ui/testing) proven against
# poetry's own preview pages (and, for what needs Turbo, the dummy host's
# composer menu gate): one method per proof, each driving a
# component through the tester consumers will use and raising on any
# outcome the dommy tier pins - if a controller contract drifts, the
# tester (and every consumer test written through it) fails here first.
class PoetryTesterProofs
  # Each proof method with the name its result prints under.
  PROOFS = {
    select_mouse_sequence: "select drives the full mouse sequence",
    select_popup_height: "select popup opens to its list, never the trigger height",
    select_keyboard_sequence: "select drives the keyboard sequence",
    menu_sequence: "menu opens, activates, and closes",
    dialog_keyboard_and_escape: "dialog opens by keyboard, Escape returns focus to the trigger",
    combobox_filter_and_commit: "combobox filters and commits",
    checkbox_toggles_by_keyboard_and_pointer: "checkbox checks by keyboard, unchecks by pointer, reports its value",
    checkbox_reports_what_the_form_submits: "checkbox reports what the form submits: in a field, disabled, " \
                                            "visual-only",
    composer_writes_and_sends: "composer writes its text, reflects emptiness and submits by key and by button",
    composer_reads_the_status: "composer reads idle, running and stopping from the slot, and presses Stop",
    composer_attaches_files: "composer attaches a file, lists it and removes it",
    composer_chooses_from_menus: "composer chooses a mention by keyboard and a reference by pointer",
    composer_chooses_from_a_server_fed_menu: "composer chooses from a menu the server feeds: its answer as it " \
                                             "came, the newest word's, and options the page rendered",
    composer_keeps_the_page_when_a_menus_server_fails: "composer keeps the page and the draft when a menu's " \
                                                       "server answers with an error or without the frame",
    composer_takes_a_suggested_prompt: "composer takes a suggested prompt: one writes and sends, one only writes",
    composer_dictates_at_the_caret: "composer dictation writes what a scripted recognizer hears at the caret, " \
                                    "keeps focus in the field, wakes Send and stops on a second press",
    composer_dictation_yields_and_says_why: "composer dictation ends when the field is typed in, and says on the " \
                                            "page why it cannot listen",
    radio_group_chooses_by_keyboard_and_pointer: "radio group chooses by arrow key and by pointer, and reports " \
                                                 "what the form submits",
    radio_group_refuses_a_disabled_item: "radio group refuses a disabled item and names a value it does not have",
    tabs_activate_by_keyboard_and_pointer: "tabs activate by arrow key and by pointer, by value or by label, and " \
                                           "show the active panel",
    tabs_walk_a_vertical_list_past_a_disabled_tab: "tabs walk a vertical list past a disabled tab",
    tree_opens_and_closes_a_parent: "tree opens a parent by keyboard and closes it by its toggle, showing and " \
                                    "hiding the rows under it",
    accordion_opens_one_and_closes_the_other: "accordion opens an item by keyboard and closes the one that was " \
                                              "open; a single one keeps its open item open",
    accordion_holds_several_open: "accordion on multiple holds several items open and closes one by pointer",
    data_table_selects_rows: "data table selects a row by keyboard, a Shift range and every row, and reads the " \
                             "header's mixed state",
    data_table_follows_sort_and_filter: "data table reads the sorted column, follows a heading's link and " \
                                        "submits the filter",
    registration_guard_passes: "registration guard finds every poetry controller registered",
    registration_guard_names_the_stray: "registration guard names an unregistered poetry controller"
  }.freeze

  # Proofs driven through the browser session.
  def initialize(session)
    @session = session
  end

  # The select through its mouse sequence: closed at birth, options listed, a pick commits.
  def select_mouse_sequence
    visit("/previews/poetry/ui/select/default")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)

    raise "born open" if select.open?
    raise "options missing Apple: #{select.options}" unless select.options.include?("Apple")

    select.select_option("Banana")
    raise "native value #{select.value.inspect}" unless select.value == "banana"
    raise "value text #{select.text.inspect}" unless select.text == "Banana"
  end

  # The open popup sizes to its list. Five ~32px items cannot fit a
  # trigger-height popup (the collapse class, a hard height on the
  # viewport). Goldens never see open popups; this proof does.
  def select_popup_height
    visit("/previews/poetry/ui/select/default")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)

    select.open
    popup_height, item_count = @session.evaluate_script(<<~JS)
      [document.querySelector('[data-slot="select-content"][data-open]')?.getBoundingClientRect()?.height || 0,
       document.querySelectorAll('[data-slot="select-item"]').length]
    JS
    raise "popup #{popup_height}px for #{item_count} items - collapsed to trigger height" if popup_height < 100
  end

  # The select through its keyboard sequence.
  def select_keyboard_sequence
    visit("/previews/poetry/ui/select/default")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)

    select.select_option("Blueberry", via: :keyboard)
    raise "native value #{select.value.inspect}" unless select.value == "blueberry"
  end

  # The menu lists items, activates one, and settles closed.
  def menu_sequence
    visit("/previews/poetry/ui/dropdown_menu/default")
    menu = Poetry::Ui::Testing::Menu.new(root_for("dropdown_menu"), session: @session)

    raise "items empty" if menu.items.empty?

    menu.choose("Billing")
    menu.close if menu.open? # plain items may or may not auto-close; either way close settles
    raise "still open" if menu.open?
  end

  # The dialog opens from the keyboard and Escape hands focus back to the trigger.
  def dialog_keyboard_and_escape
    visit("/previews/poetry/ui/dialog/default")
    dialog = Poetry::Ui::Testing::Dialog.new(root_for("dialog"), session: @session)

    dialog.open(via: :keyboard)
    raise "not open" unless dialog.open?

    dialog.close
    focused_action = @session.evaluate_script(
      "document.activeElement && document.activeElement.getAttribute('data-action')"
    )
    raise "focus not returned to the trigger" unless focused_action.to_s.include?("#open")
  end

  # The checkbox checks from the keyboard (Space), unchecks from the
  # pointer, and reports what the form would submit either way.
  def checkbox_toggles_by_keyboard_and_pointer
    visit("/previews/poetry/ui/checkbox/default")
    checkbox = Poetry::Ui::Testing::Checkbox.new(root_for("checkbox"), session: @session)

    raise "checked at birth" if checkbox.checked?

    checkbox.check(via: :keyboard)
    raise "not checked after Space" unless checkbox.checked?
    raise "checked value #{checkbox.value.inspect}" unless checkbox.value == "1"

    checkbox.uncheck
    raise "still checked after the press" if checkbox.checked?
    raise "unchecked value #{checkbox.value.inspect}" unless checkbox.value == "0"
  end

  # The value is what the form submits: the same answers when the root is
  # an element around the control, nothing from a disabled control (checked
  # or not), nothing from a control with no input behind it.
  def checkbox_reports_what_the_form_submits
    visit("/previews/poetry/ui/checkbox/in_a_field")
    field = Poetry::Ui::Testing::Checkbox.new("[data-slot='field']", session: @session)
    raise "field: checked value #{field.value.inspect}" unless field.value == "1"

    field.uncheck
    raise "field: unchecked value #{field.value.inspect}" unless field.value == "0"

    visit("/previews/poetry/ui/checkbox/disabled_checked")
    locked = Poetry::Ui::Testing::Checkbox.new(root_for("checkbox"), session: @session)
    raise "disabled and checked reads as unchecked" unless locked.checked?
    raise "disabled value #{locked.value.inspect}" unless locked.value.nil?

    visit("/previews/poetry/ui/checkbox/visual_only")
    bare = Poetry::Ui::Testing::Checkbox.new(root_for("checkbox"), session: @session)
    raise "visual-only value #{bare.value.inspect}" unless bare.value.nil?
  end

  # The combobox filters on typed text and commits the pick to the native value.
  def combobox_filter_and_commit
    visit("/previews/poetry/ui/combobox/default")
    combobox = Poetry::Ui::Testing::Combobox.new(root_for("combobox"), session: @session)

    combobox.filter("re")
    combobox.select_option("Remix")
    raise "native value #{combobox.value.inspect}" unless combobox.value.to_s == "remix"
  end

  # The composer takes text, follows it with its emptiness, and both
  # ways of sending reach the message form once each.
  def composer_writes_and_sends
    visit("/previews/poetry/ui/composer/default")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    raise "empty at birth expected" unless composer.empty? && composer.status == :idle

    composer.write("Hello there")
    raise "text #{composer.text.inspect}" unless composer.text == "Hello there"
    raise "still empty with text" if composer.empty?

    count_composer_submits
    composer.send_message
    composer.send_message(via: :mouse)
    submits = @session.evaluate_script("window.__composerSubmits")
    raise "submits #{submits.inspect}" unless submits == %w[composer-form composer-form]

    composer.write("")
    raise "not empty after clearing" unless composer.empty?
  end

  # The slot's three states read back, and Stop submits its own form.
  def composer_reads_the_status
    visit("/previews/poetry/ui/composer/stopping")
    stopping = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    raise "stopping read as #{stopping.status.inspect}" unless stopping.status == :stopping

    visit("/previews/poetry/ui/composer/running")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    raise "running read as #{composer.status.inspect}" unless composer.status == :running && composer.running?
    raise "idle? while running" if composer.idle?

    count_composer_submits
    composer.stop
    submits = @session.evaluate_script("window.__composerSubmits")
    raise "stop submitted #{submits.inspect}" unless submits == ["composer-running-stop"]
  end

  # A file attached through the composer's input shows as a chip, makes
  # the message sendable, and leaves by its remove button.
  def composer_attaches_files
    visit("/previews/poetry/ui/composer/with_attachments")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)

    Dir.mktmpdir("poetry-composer") do |dir|
      file = File.join(dir, "plan.pdf")
      File.binwrite(file, "%PDF-1.4\n%%EOF\n")
      composer.attach(file)
    end
    raise "attachments #{composer.attachments.inspect}" unless composer.attachments == ["plan.pdf"]
    raise "files alone should not be empty" if composer.empty?

    composer.remove_attachment("plan.pdf")
    raise "still attached: #{composer.attachments.inspect}" unless composer.attachments.empty? && composer.empty?
  end

  # A typed trigger opens its menu; the keyboard writes a mention as
  # text, and the pointer adds a reference as a chip.
  def composer_chooses_from_menus
    visit("/previews/poetry/ui/composer/with_menus")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)

    composer.choose("@", "Jordan Lee")
    raise "mention text #{composer.text.inspect}" unless composer.text == "@jordan "
    raise "menu left open" if composer.menu_open?

    composer.choose("#", "Roadmap.md", via: :mouse)
    raise "references #{composer.references.inspect}" unless composer.references == ["Roadmap.md"]
    raise "text after a chip #{composer.text.inspect}" unless composer.text == "@jordan "

    composer.remove_reference("Roadmap.md")
    raise "still referenced: #{composer.references.inspect}" unless composer.references.empty?
  end

  # A menu the server feeds, under real Turbo. A match by an address the
  # page never holds proves the answer is shown as it came. The word "r"
  # is answered late: the request for it is dropped when "ro" is asked
  # about, so the list is the newer word's and stays so. Options the page
  # rendered answer the bare trigger with no request.
  def composer_chooses_from_a_server_fed_menu
    visit("/cgate")
    composer = Poetry::Ui::Testing::Composer.new(@session.find("#people-composer"), session: @session)

    composer.choose("@pri", "Priya Shah")
    raise "mention text #{composer.text.inspect}" unless composer.text == "@priya "

    composer.choose("@acme", "Jordan Lee", via: :mouse)
    raise "text after a match by address #{composer.text.inspect}" unless composer.text == "@priya @jordan "

    composer.write("")
    field = @session.find("#people-composer textarea")
    field.send_keys("@r")
    sleep 0.3
    field.send_keys("o")
    newest = composer.options
    raise "the newer word's answer #{newest.inspect}" unless newest == ["Rosa Park", "Rob Lin"]

    sleep 0.8
    raise "a dropped answer landed: #{composer.options.inspect}" unless composer.options == newest

    recent = Poetry::Ui::Testing::Composer.new(@session.find("#recent-composer"), session: @session)
    asked = "performance.getEntriesByType('resource').filter((entry) => entry.name.includes('/cgate/people')).length"
    requests = -> { @session.evaluate_script(asked) }
    before = requests.call
    @session.find("#recent-composer textarea").send_keys("@")
    raise "rendered options #{recent.options.inspect}" unless recent.options == ["Ana Diaz", "Rob Lin"]
    raise "the bare trigger asked the server" unless requests.call == before

    recent.write("")
    recent.choose("@rosa", "Rosa Park")
    raise "a server's person in a menu with rendered options #{recent.text.inspect}" unless recent.text == "@rosa "
  end

  # A menu whose server fails. Left to Turbo, an error page that asks for
  # a full visit (Rails' own, in development) takes the page and the draft
  # with it, and an answer with no frame puts "Content missing" where the
  # options go. Neither happens: the page and the draft stay, the list
  # holds nothing, and no list opens.
  def composer_keeps_the_page_when_a_menus_server_fails
    visit("/cgate")
    composer = Poetry::Ui::Testing::Composer.new(@session.find("#broken-composer"), session: @session)
    field = @session.find("#broken-composer textarea")

    { "@" => "an error answer", "#" => "an answer without the frame" }.each do |trigger, answer|
      composer.write("")
      field.send_keys("#{trigger}ana")
      @session.assert_no_selector("#broken-composer [data-slot='composer-menu'][data-loading]", visible: :all)
      sleep 0.3
      raise "#{answer}: path #{@session.current_path.inspect}" unless @session.current_path == "/cgate"
      raise "#{answer}: draft #{composer.text.inspect}" unless composer.text == "#{trigger}ana"
      raise "#{answer} opened a list" if composer.menu_open?

      written = @session.evaluate_script(
        "Array.from(document.querySelectorAll('#broken-composer [role=listbox]'))" \
        ".map((list) => list.textContent.trim()).join('')"
      )
      raise "#{answer}: Turbo wrote #{written.inspect} into a list" unless written.empty?
    end
  end

  # Suggested prompts, buttons outside the composer: the first writes its
  # text and sends it; the second only writes and leaves the caret in the
  # field after the text.
  def composer_takes_a_suggested_prompt
    visit("/previews/poetry/ui/composer/with_prompts")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    sends, writes = @session.all("button[data-slot='composer-prompt']").to_a

    count_composer_submits
    sends.click
    submits = @session.evaluate_script("window.__composerSubmits")
    sent = "Summarize the open pull requests"
    raise "the sending prompt's text #{composer.text.inspect}" unless composer.text == sent
    raise "the sending prompt's submits #{submits.inspect}" unless submits == %w[composer-prompts-form]

    writes.click
    raise "the writing prompt's text #{composer.text.inspect}" unless composer.text == "Compare "
    raise "the writing prompt sent" unless @session.evaluate_script("window.__composerSubmits").size == 1

    caret = @session.evaluate_script(<<~JS)
      (() => { const f = document.activeElement; return f.tagName === "TEXTAREA" ? [f.selectionStart, f.selectionEnd] : null })()
    JS
    raise "the caret after a writing prompt #{caret.inspect}" unless caret == [8, 8]
  end

  # A recognizer the proof scripts, in the place the browser's own would
  # be: the controller takes whichever the page has when the button is
  # pressed. Real speech cannot be proven here; what the controller does
  # with what a recognizer reports can.
  SCRIPTED_RECOGNIZER = <<~JS
    window.SpeechRecognition = class {
      constructor() { window.__recognizer = this; this.calls = [] }
      start() { this.calls.push("start") }
      stop() { this.calls.push("stop") }
      abort() { this.calls.push("abort") }
      hears(...phrases) {
        this.onresult({ results: phrases.map(([transcript, isFinal]) => Object.assign([{ transcript }], { isFinal })) })
      }
    }
  JS

  # Dictation with a scripted recognizer: the microphone shows, a pointer
  # press leaves focus in the field, the words land where the caret was
  # and wake Send, and a second press stops.
  def composer_dictates_at_the_caret
    visit("/previews/poetry/ui/composer/with_dictation")
    composer = Poetry::Ui::Testing::Composer.new("#composer-dictation", session: @session)
    mic = @session.find("[data-slot='composer-dictate']")
    field = @session.find("#composer-dictation textarea")
    raise "the microphone is born pressed" unless mic["aria-pressed"] == "false"

    @session.execute_script(SCRIPTED_RECOGNIZER)
    composer.write("Call Lumen about the delay")
    @session.execute_script("arguments[0].setSelectionRange(10, 10)", field)
    mic.click
    held = @session.evaluate_script("document.activeElement === arguments[0]", field)
    raise "a press took focus from the field" unless held
    raise "pressed before the recognizer listens" unless mic["aria-pressed"] == "false"

    @session.execute_script("window.__recognizer.onstart()")
    raise "not pressed while listening" unless mic["aria-pressed"] == "true"

    @session.execute_script("window.__recognizer.hears(['labs', false])")
    @session.execute_script("window.__recognizer.hears(['Labs today', true])")
    raise "the field holds #{field.value.inspect}" unless field.value == "Call Lumen Labs today about the delay"

    caret = @session.evaluate_script("arguments[0].selectionStart", field)
    raise "the caret is at #{caret}" unless field.value[0, caret] == "Call Lumen Labs today"

    composer.write("")
    @session.execute_script("window.__recognizer.onend()")
    mic.click
    @session.execute_script("window.__recognizer.onstart(); window.__recognizer.hears(['two orders are late', true])")
    raise "dictated words did not wake Send" if @session.has_css?("#composer-dictation[data-empty]", wait: 0)

    mic.click
    calls = @session.evaluate_script("window.__recognizer.calls")
    raise "a second press did not stop: #{calls.inspect}" unless calls == %w[start stop]

    @session.execute_script("window.__recognizer.onend()")
    raise "still pressed after it stopped" unless mic["aria-pressed"] == "false"
    raise "stopping lost the words: #{field.value.inspect}" unless field.value == "two orders are late"
  end

  # Typing while it listens ends dictation and keeps what was typed; a
  # microphone the browser refuses is said on the page, and the next
  # press clears it.
  def composer_dictation_yields_and_says_why
    visit("/previews/poetry/ui/composer/with_dictation")
    mic = @session.find("[data-slot='composer-dictate']")
    field = @session.find("#composer-dictation textarea")
    status = @session.find("[data-slot='composer-dictation-status']", visible: :all)

    @session.execute_script(SCRIPTED_RECOGNIZER)
    mic.click
    @session.execute_script("window.__recognizer.onstart(); window.__recognizer.hears(['call the', false])")
    field.send_keys(" warehouse")
    calls = @session.evaluate_script("window.__recognizer.calls")
    raise "typing did not end it: #{calls.inspect}" unless calls == %w[start abort] && mic["aria-pressed"] == "false"

    @session.execute_script("window.__recognizer.hears(['call the office', true])")
    raise "a late phrase wrote over what was typed: #{field.value.inspect}" unless field.value == "call the warehouse"

    mic.click
    @session.execute_script("window.__recognizer.onerror({ error: 'not-allowed' }); window.__recognizer.onend()")
    raise "a refused microphone is not said: #{status.text(:all).inspect}" unless
      status.visible? && status.text.include?("not allowed") && status["role"] == "alert"
    raise "pressed with nothing listening" unless mic["aria-pressed"] == "false"

    mic.click
    raise "the reason outlived the next press" if status.visible?
  end

  # The radio group through both paths: the arrow keys choose as they
  # move, a press chooses the pressed item, and the native radio follows.
  def radio_group_chooses_by_keyboard_and_pointer
    visit("/previews/poetry/ui/radio_group/default")
    group = Poetry::Ui::Testing::RadioGroup.new(root_for("radio_group"), session: @session)

    raise "values #{group.values.inspect}" unless group.values == %w[default comfortable compact]
    raise "born with #{group.value.inspect}" unless group.value == "comfortable" && group.submitted == "comfortable"

    group.choose("compact", via: :keyboard)
    raise "keyboard left #{group.value.inspect}, form #{group.submitted.inspect}" unless group.submitted == "compact"

    group.choose("default", via: :keyboard)
    raise "the arrows did not wrap to #{group.value.inspect}" unless group.value == "default"

    group.choose(:comfortable)
    raise "pointer left #{group.value.inspect}, form #{group.submitted.inspect}" unless group.submitted == "comfortable"
  end

  # A disabled item is reported, not pressed; a value that is not there is named.
  def radio_group_refuses_a_disabled_item
    visit("/previews/poetry/ui/radio_group/disabled_item")
    group = Poetry::Ui::Testing::RadioGroup.new(root_for("radio_group"), session: @session)
    locked = group.values.find { |value| group.disabled?(value) } or raise "the preview has no disabled item"
    before = group.value

    refused = begin
      group.choose(locked)
      false
    rescue Capybara::ExpectationNotMet => e
      e.message.include?("disabled")
    end
    raise "a disabled item was chosen" unless refused && group.value == before

    named = begin
      group.choose("nowhere")
      false
    rescue Capybara::ElementNotFound => e
      e.message.include?(group.values.inspect)
    end
    raise "a missing value did not list the values" unless named
  end

  # The tabs through both paths, a tab named by value and by label.
  def tabs_activate_by_keyboard_and_pointer
    visit("/previews/poetry/ui/tabs/default")
    tabs = Poetry::Ui::Testing::Tabs.new(root_for("tabs"), session: @session)

    raise "labels #{tabs.labels.inspect}" unless tabs.labels == %w[Account Password]
    raise "born on #{tabs.active.inspect}" unless tabs.active == "account"
    raise "account panel #{tabs.panel_text.inspect}" unless tabs.panel_text.include?("account")

    tabs.activate("Password", via: :keyboard)
    raise "keyboard left #{tabs.active.inspect}" unless tabs.active == "password"
    raise "password panel #{tabs.panel_text.inspect}" unless tabs.panel_text.include?("password")

    tabs.activate("account")
    raise "pointer left #{tabs.active.inspect}" unless tabs.active == "account"
    raise "the other panel is still showing" if @session.has_text?("Change your password here.", wait: 0)
  end

  # A vertical list moves on Down, and the walk steps over a disabled tab.
  def tabs_walk_a_vertical_list_past_a_disabled_tab
    visit("/previews/poetry/ui/tabs/vertical_with_disabled")
    tabs = Poetry::Ui::Testing::Tabs.new(root_for("tabs"), session: @session)
    locked = tabs.values.find { |value| tabs.disabled?(value) } or raise "the preview has no disabled tab"
    last = (tabs.values - [locked]).last
    raise "the disabled tab is not between two others: #{tabs.values.inspect}" if last == tabs.active

    tabs.activate(last, via: :keyboard)
    raise "the walk ended on #{tabs.active.inspect}" unless tabs.active == last

    refused = begin
      tabs.activate(locked)
      false
    rescue Capybara::ExpectationNotMet
      true
    end
    raise "a disabled tab was activated" unless refused && tabs.active == last
  end

  # The tree: a closed parent hides its rows, opens from the keyboard and
  # closes from its toggle.
  def tree_opens_and_closes_a_parent
    visit("/previews/poetry/ui/tree/default")
    tree = Poetry::Ui::Testing::Tree.new(root_for("tree"), session: @session)

    raise "rows #{tree.rows.inspect}" unless tree.rows == %w[docs guides README.md src LICENSE]
    raise "src is not a closed parent" unless tree.parent?("src") && !tree.expanded?("src")
    raise "main.rb shows under a closed parent" if tree.showing?("main")
    raise "levels #{[tree.level("docs"), tree.level("guides"), tree.level("intro")].inspect}" unless
      [tree.level("docs"), tree.level("guides"), tree.level("intro")] == [1, 2, 3]

    tree.expand("src", via: :keyboard)
    raise "src did not open: #{tree.rows.inspect}" unless tree.expanded?("src") && tree.rows.include?("main.rb")

    tree.collapse("docs")
    raise "docs did not close: #{tree.rows.inspect}" unless tree.rows == %w[docs src main.rb LICENSE]

    tree.expand("docs").expand("guides", via: :keyboard).collapse("guides", via: :keyboard)
    raise "guides did not close: #{tree.rows.inspect}" if tree.showing?("intro")

    leaf = begin
      tree.expand("LICENSE")
      false
    rescue Capybara::ExpectationNotMet => e
      e.message.include?("no rows under it")
    end
    raise "a row with nothing under it was opened" unless leaf
  end

  # A single accordion: opening one closes the other, and the open one
  # stays open when it is pressed again.
  def accordion_opens_one_and_closes_the_other
    visit("/previews/poetry/ui/accordion/default")
    accordion = Poetry::Ui::Testing::Accordion.new(root_for("accordion"), session: @session)

    raise "values #{accordion.values.inspect}" unless accordion.values == %w[shipping returns warranty]
    raise "born with #{accordion.open.inspect} open" unless accordion.open == %w[shipping]

    accordion.expand("returns", via: :keyboard)
    raise "keyboard left #{accordion.open.inspect} open" unless accordion.open == %w[returns]
    raise "the panel has no text" if accordion.panel_text("returns").empty?

    kept = begin
      accordion.collapse("returns")
      false
    rescue Capybara::ExpectationNotMet => e
      e.message.include?("collapsible")
    end
    raise "a single accordion let its open item close" unless kept && accordion.open?("returns")

    accordion.expand(accordion.labels.last)
    raise "a label did not name the item: #{accordion.open.inspect}" unless accordion.open == %w[warranty]
  end

  # On multiple, items open beside each other and close one at a time.
  def accordion_holds_several_open
    visit("/previews/poetry/ui/accordion/multiple")
    accordion = Poetry::Ui::Testing::Accordion.new(root_for("accordion"), session: @session)
    values = accordion.values

    values.each { |value| accordion.expand(value, via: :keyboard) }
    raise "not every item opened: #{accordion.open.inspect}" unless accordion.open == values

    accordion.collapse(values.first)
    raise "closing one left #{accordion.open.inspect}" unless accordion.open == values.drop(1)
  end

  # Selection: one row from the keyboard, a Shift range, every row, none.
  def data_table_selects_rows
    visit("/previews/poetry/ui/data_table/selectable")
    table = Poetry::Ui::Testing::DataTable.new(root_for("data_table"), session: @session)

    raise "headers #{table.headers.inspect}" unless table.headers == %w[Invoice Customer Amount]
    raise "rows #{table.rows.inspect}" unless table.rows.first == ["INV-001", "Acme", "$250.00"]
    raise "born with #{table.selected.inspect}" unless table.selected.empty? && table.all_state == "false"

    table.select("INV-002", via: :keyboard)
    raise "one row: #{table.selected.inspect}, header #{table.all_state}" unless
      table.selected == %w[INV-002] && table.all_state == "mixed"
    raise "the row does not say it is selected" unless @session.has_css?("tr[aria-selected='true']", count: 1)

    table.deselect("INV-002").select_range("INV-001", "INV-003")
    raise "the range: #{table.selected.inspect}" unless table.selected == %w[INV-001 INV-002 INV-003]
    raise "the header over every row: #{table.all_state}" unless table.all_state == "true"

    table.deselect("INV-002")
    table.deselect_all
    raise "cleared: #{table.selected.inspect}, header #{table.all_state}" unless
      table.selected.empty? && table.all_state == "false"

    table.select_all(via: :keyboard)
    raise "every row: #{table.selected.inspect}" unless table.selected.size == 3
  end

  # The server's half: the sorted column is read from the headings, a
  # heading's link is followed and the filter submitted, each to the
  # address it names.
  def data_table_follows_sort_and_filter
    visit("/previews/poetry/ui/data_table/default")
    table = Poetry::Ui::Testing::DataTable.new(root_for("data_table"), session: @session)

    raise "sorted #{table.sorted.inspect}" unless table.sorted == %w[Invoice ascending]

    table.sort_by("Customer")
    raise "the address after sorting: #{@session.current_url}" unless
      @session.current_url.include?("sort=customer") && @session.current_url.include?("dir=asc")

    table.filter("acme")
    raise "the address after filtering: #{@session.current_url}" unless @session.current_url.include?("q=acme")

    unknown = begin
      table.sort_by("Amount")
      false
    rescue Capybara::ElementNotFound => e
      e.message.include?("no sortable column")
    end
    raise "a column with no sort link was sorted" unless unknown
  end

  # The registration guard finds nothing missing on a healthy page.
  def registration_guard_passes
    visit("/previews/poetry/ui/dialog/default")
    testing = Object.new.extend(Poetry::Ui::Testing)
    missing = testing.poetry_unregistered_controllers(session: @session)
    raise "unregistered on a healthy page: #{missing.inspect}" unless missing.empty?
    raise "assertion did not pass" unless testing.assert_poetry_controllers_registered(session: @session)
  end

  # The registration guard names an injected unregistered poetry controller.
  def registration_guard_names_the_stray
    visit("/previews/poetry/ui/dialog/default")
    @session.execute_script(<<~JS)
      document.body.insertAdjacentHTML("beforeend", '<div data-controller="poetry--core--nope host--fine"></div>')
    JS
    testing = Object.new.extend(Poetry::Ui::Testing)
    missing = testing.poetry_unregistered_controllers(session: @session)
    raise "expected the injected identifier, got #{missing.inspect}" unless missing == ["poetry--core--nope"]

    begin
      testing.assert_poetry_controllers_registered(session: @session)
      raise "assertion passed with an unregistered controller on the page"
    rescue Poetry::Ui::Testing::RegistrationError => e
      raise "message lacks the identifier: #{e.message}" unless e.message.include?("poetry--core--nope")
    end
  end

  private

  # Records each form submission's form id and holds it there, so a
  # preview page (which has no server behind its forms) stays put.
  def count_composer_submits
    @session.execute_script(<<~JS)
      window.__composerSubmits = []
      document.addEventListener("submit", (event) => {
        window.__composerSubmits.push(event.target.id)
        event.preventDefault()
      }, true)
    JS
  end

  # The first rendered root of a component on the page.
  def root_for(component)
    @session.find("[data-component='#{component}']", match: :first)
  end

  # Visits a preview and waits for the network to go idle: data-poetry-ready
  # flips when Stimulus boots, but the compiled stylesheet can still be in
  # flight, and a click aimed at pre-CSS geometry lands outside the settled
  # layout (Cuprite hit-tests the real point).
  def visit(url)
    poetry_ui_visit_preview(@session, url)
    @session.driver.wait_for_network_idle
  end
end
