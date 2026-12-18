# composer - poetry chat components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## composer (`poetry_composer`)

A chat message form with a growing field and a Send button the server turns into Stop while a reply runs.

Class: Poetry::Ui::Composer::Component - BEM block `poetry-ui-composer`.
- `accept:` (string) - The accepted file types, in the native accept grammar ("image/*,.pdf"); other files are refused at intake with a message.
- `attach_label:` (string) - The paperclip button's accessible name. Defaults to the locale's "Attach files".
- `attachments:` (boolean) - default false - Files join the message: a paperclip button, a drop on the composer and a paste into the field, each file a chip above the field.
- `attachments_name:` (string) - default "attachments[]" - The param key the files arrive under - ending in [] for Rails params, since a message may carry several.
- `autofocus:` (boolean) - default false - Puts the caret in the field when the page opens (the native autofocus attribute) - for a page that is the conversation, one composer at most.
- `dictate_label:` (string) - The microphone button's accessible name. Defaults to the locale's "Dictate".
- `dictation:` (boolean) - default false - A microphone that writes what is said into the field, through the browser's own speech recognition; shown only where the browser has one. The browser decides where the sound is processed (Chrome sends it to Google's service).
- `dictation_lang:` (string) - The language to listen for, as a BCP 47 tag ("en-US"). Defaults to the page's lang, then the browser's.
- `direct_upload:` (boolean) - default false - Uploads the files straight to storage through Active Storage's direct uploads, so the message posts signed ids instead of bytes.
- `direct_upload_url:` (string) - A direct uploads endpoint other than Rails' own (an authenticated or scoped route); it turns direct uploads on.
- `disabled:` (boolean) - default false - Disables the field and the Send button.
- `http_method:` (symbol) - default "post" - The form's HTTP verb. Named http_method (not method:) - an option named `method` would shadow Object#method.
- `id:` (string) - required - The composer's DOM id. The parts derive theirs from it: "<id>-form", "<id>-input", "<id>-stop", and "<id>-action" - the slot a Turbo Stream replaces.
- `input_class:` (string) - Classes merged onto the field - min-h-24 opens it taller, max-h-80 raises the ceiling it grows to before it scrolls.
- `label:` (string) - The field's accessible name (aria-label). Defaults to the locale's "Message".
- `max_files:` (integer) - The most files one message holds; the surplus is refused with a message.
- `max_size:` (integer) - The largest file a message takes, in bytes (10.megabytes).
- `name:` (string) - default "message" - The param key the message text arrives under.
- `placeholder:` (string) - Hint text shown while the field is empty - never a substitute for label:.
- `send_label:` (string) - The Send button's accessible name. Defaults to the locale's "Send message".
- `status:` (symbol) - one of idle|running|stopping, default "idle" - What the action slot shows: Send (:idle), Stop (:running), or Stop busy and disabled (:stopping). Render it from your own record of the reply.
- `stop_label:` (string) - The Stop button's accessible name. Defaults to the locale's "Stop".
- `stop_url:` (string) - Where the Stop button posts. Required for any status but :idle; the composer renders a hidden form for it beside the message form.
- `submit_on_enter:` (boolean) - default true - Enter sends and Shift+Enter breaks the line. false makes Enter a line break; Cmd/Ctrl+Enter sends either way.
- `upload:` (symbol) - one of on_submit|immediate, default "on_submit" - When direct uploads run: :on_submit as the message is sent (Rails' own flow), :immediate as each file lands, with progress, retry and remove on its chip.
- `url:` (string) - required - Where the message posts - the form's action.
- `value:` (string) - A draft to open with, rendered as the field's content.
- `version:` (integer) - A number that rises with every status change, rendered on the action slot as data-version for a versioned replace to compare. Leave it out when one ordered channel carries the status.
- PART `composer` - The root - holds the message form and the Stop form; the controller and the emptiness state ride here | states: data-empty (the field holds nothing but whitespace and no file is attached (server-set, controller-kept) - the Send button dims); data-populated (a file is attached (controller-set, with attachments:)); data-dragging (files are dragged over the composer (controller-set) - the field surface takes the drop tint); data-drag-reject (the dragged files would be refused (controller-set) - the tint turns destructive)
- PART `composer-form` - The message <form> - never replaced. Turbo marks it aria-busy while a send is in flight
- PART `composer-group` - The bordered field surface - InputGroup's chrome, focus ring keyed on the control inside
- PART `input-group-control` - The native <textarea> - InputGroup's control slot (the themes' focus-ring hook); grows with its content by CSS up to a ceiling
- PART `input-group-addon` - The footer row under the field - the tools (block content) and the action slot | states: data-align=block-end (always - the row sits under the field)
- PART `composer-action` - The slot the server redraws (dom id <id>-action) - holds Send or Stop. poetry_composer_action renders exactly this element | states: data-running (status :running or :stopping - a Stop button is in the slot); data-stopping (status :stopping - the Stop button is busy and disabled); data-version (version: was given - the number a versioned replace compares)
- PART `composer-stop-form` - The hidden <form> the Stop button submits (dom id <id>-stop) - rendered when stop_url: is given
- PART `composer-attachments` - The chips' row above the field (attachments:) - one Attachment per file, filled by the controller; hidden while empty | states: data-align=block-start (always - the row sits over the field)
- PART `composer-attachments-control` - The hidden native <input type=file> (dom id <id>-attachments) - the files' form value; the paperclip opens its picker
- PART `composer-attachment-template` - The <template> holding one Attachment chip the controller clones per file
- PART `composer-errors` - The rejections <ul> (role=alert) under the field surface - one line per refused file; hidden until a file is refused
- PART `composer-menu` - One menu's popup over the composer (with_menu) - hidden until the word at the caret starts with its trigger | states: data-open (the word at the caret starts with the trigger and an option matches it); data-closed (the menu is not showing (server default)); data-trigger (always - the character that opens the menu); data-inserts=text|chip (always - what a choice puts in the message); data-at=word|start (always - where the trigger opens the menu); data-name (name: given - the param key a chip menu's hidden fields post under); data-loading (a server-fed menu is to ask, or has asked, about the word being typed and the answer has not landed (controller-set)); data-src (src: given - the address the menu asks about the word being typed); data-param (src: given - the query key the word arrives under)
- PART `composer-menu-list` - The menu's listbox (dom id <id>-menu-<n>, named by label:) - holds options only; the field's aria-controls names it. With src: it is the <turbo-frame> the server's answers land in | states: data-query (a server-fed list holds options - the word they answer (empty for the bare trigger; controller-set after each answer))
- PART `composer-menu-option` - One option (role=option) - the field's aria-activedescendant names the highlighted one | states: data-highlighted (the option Enter, Tab or a click would choose (controller-set)); data-value (always - what the server receives for the choice); data-label (always - the option's name, and a chip's text); data-filter-value (always - what the typed word is matched against); data-keywords (always - the value and any keywords:, matched as well); data-insert (insert: given - the exact text a text menu writes); data-run (run: true - the choice is only reported)
- PART `composer-menu-option-label` - The option's name
- PART `composer-menu-option-description` - Muted text beside the name (description:)
- PART `composer-references` - The chips' row for chosen references (a chip menu) - filled by the controller, each chip holding its hidden field; hidden while empty | states: data-align=block-start (always - the row sits over the field)
- PART `composer-reference-template` - The <template> holding one reference chip the controller clones per choice
- PART `composer-dictation-status` - Why dictation is not writing (dictation:) - a role=alert line under the field surface, hidden until the microphone is refused, missing or hears nothing
In blocks: `chat` - for a screen, start from the block (MCP compose/describe_block, or `bin/rails g poetry:block`), not from scratch.
- WIRING send: `poetry--core--composer` actions holdFocus on pointerdown; targets send
- WIRING stop: `poetry--core--composer` actions holdFocus on pointerdown, returnFocus on click; targets stop
- WIRING prompt: `poetry--core--composer-prompt` registers; values composer, text, send (if prompt_writes_only?); actions write on click
- WIRING root: `poetry--core--file-drop` (if attachments) registers; values accept, multiple, max_files, max_size, paste, messages | `poetry--core--file-input` (if attachments) registers; values multiple, upload, name, url, preview, messages; actions files on poetry:file-drop:files, discard on poetry:composer:sent | `poetry--core--composer-menu` (if menus?) registers; values messages; actions sent on poetry:composer:sent, restore on turbo:morph-element | `poetry--core--composer` registers; values submit_on_enter; actions changed on turbo:morph-element | `poetry--core--dictation` (if dictation) registers; values lang, messages; actions sent on poetry:composer:sent, restore on turbo:morph-element
- WIRING form: `poetry--core--composer` actions guard on submit, settle on turbo:submit-end; targets form
- WIRING input: `poetry--core--composer-menu` (if menus?) actions keydown on keydown, track on input/keyup/click/focus, blurred on blur; targets input | `poetry--core--composer` actions keydown on keydown, changed on input; targets input | `poetry--core--dictation` (if dictation) actions typed on input; targets input
- WIRING menu: `poetry--core--composer-menu` actions hold on pointerdown, pick on click, point on pointermove, loaded on turbo:frame-load, answered on turbo:before-fetch-response, failed on turbo:frame-missing/turbo:fetch-request-error; targets menu
- WIRING references: `poetry--core--composer-menu` actions keep on turbo:before-morph-element; targets chips
- WIRING reference_template: `poetry--core--composer-menu` targets template
- WIRING reference_remove: `poetry--core--composer-menu` actions remove on click
- WIRING attachments_control: `poetry--core--file-drop` targets input | `poetry--core--file-input` targets input | `poetry--core--composer` actions changed on change; targets attachments
- WIRING attach: `poetry--core--file-drop` actions open on click | `poetry--core--composer` actions holdFocus on pointerdown
- WIRING dictate: `poetry--core--dictation` actions toggle on click; targets button | `poetry--core--composer` actions holdFocus on pointerdown
- WIRING dictation_status: `poetry--core--dictation` targets status
- WIRING attachments: `poetry--core--file-input` actions keep on turbo:before-morph-element; targets items
- WIRING attachment_template: `poetry--core--file-input` targets template
- WIRING attachment_errors: `poetry--core--file-input` targets errors
- WIRING attachment_remove: `poetry--core--file-input` actions remove on click
- WIRING attachment_retry: `poetry--core--file-input` actions retry on click
- BEHAVIOR file_drop (on root) - Files arrive by drop, picker or paste and are checked against accept, size and count before they land in the native input.
- tool set_text (mutating; params: text (string, required)) - Write the message's text into the field, replacing the draft. It does not send. [opt in with webmcp: "name" on the call; dispatches poetry--core--composer#setText]
- tool send (mutating, consequential) - Send the message in the field, as a press of Send would. Nothing goes while the field is blank, a reply is running or a send is on its way; the answer says which. [opt in with webmcp: "name" on the call; dispatches poetry--core--composer#send]
- tool stop (mutating) - Stop the reply that is being written, as a press of Stop would. [opt in with webmcp: "name" on the call; dispatches poetry--core--composer#stop]
- RULE: Client-side accept, size and count limits are advisory: validate the attachment on the model as well.
- RULE: The SERVER holds the running state: render status: from your record (:idle, :running, :stopping) and redraw the slot alone with poetry_composer_action(id:, status:) in a Turbo Stream replace of "<id>-action" - never replace the form or the field, the draft lives there.
- RULE: Send every status change down ONE ordered channel (the broadcast), or pass version: and use a versioned replace - a form's answer and a broadcast can arrive out of order and leave Stop on screen.
- RULE: stop_url: is a POST endpoint that asks the reply to stop; a status other than :idle needs it. The Stop button submits a form of its own, so the draft is never sent with it.
- RULE: Refuse a send on the server while a reply runs (answer 409 or 422): the field keeps its text whenever the answer is not a success, and clears the sent text when it is.
- RULE: Block content is the tools row beside Send (a model picker, a mode toggle) - buttons there are type: :button so they never submit the message.
- RULE: Files in a message are attachments: true - the paperclip, drop, paste and the chips are the composer's own; never put a FileInput or a hand-rolled file button in the tools row. The files arrive under attachments_name: ("attachments[]"), or as signed ids with direct_upload: true.
- RULE: accept:, max_size: and max_files: refuse a file at intake and are advisory: validate the attachment on the model as well.
- RULE: A mention or command menu is composer.with_menu(trigger:, label:) with menu.with_item per option: the server renders every option and the composer filters them as the word is typed. Never hand-roll a popup over the field or swap the textarea for an editable div.
- RULE: What a menu sends is plain: a text menu leaves "@value " in the message (or the item's insert:), a chip menu (inserts: :chip, name:) posts the chosen values as hidden fields under name: and leaves the text clean. Never invent bracket or directive syntax for a reference, and look the handle or the value up again on the server.
- RULE: A menu too large to render with the page takes src: (an address) and the view there answers with poetry_composer_menu_options and one with_item per match: the server decides what matches and the order, and Turbo carries the request. Never fetch options with hand-written JavaScript, and scope the answer to what the person may see, as with any search endpoint.
- RULE: Commands: at: :start opens the menu only on the message's first word; insert: "/summarize " leaves text the server reads from the start of the message, and run: true takes the typed word out and only reports the choice (the poetry:composer-menu:choose event).
- RULE: A suggested prompt (a chip under an empty conversation, a quick reply) is poetry_composer_prompt(composer: "<id>", text:): pressed, the composer writes the text and sends it through its own gate; submit: false only writes it. Never reach into the composer's controller or set the field's value from page script.
- RULE: dictation: true adds a microphone over the browser's own speech recognition; the browser decides where the sound is processed and Chrome sends it to Google, so add it only when the app accepts that. Never hand-roll a microphone button or a recorder in the tools row.
- RULE: webmcp: "name" lets an in-page agent write the text, send and stop through the composer's own gate; leave it off unless the page means an agent to speak for the person.
- RULE: name: is the message's param key; label: is the field's accessible name - the placeholder is not a label.
