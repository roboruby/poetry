# message_scroller - poetry chat components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## message_scroller (`poetry_message_scroller`)

A streaming-aware transcript that keeps the latest message in view.

Class: Poetry::Ui::MessageScroller::Component - BEM block `poetry-ui-message_scroller`.
- `auto_scroll:` (boolean) - default true - Follows the newest message while the reader sits at the bottom; scrolling up releases the follow. Composes with anchor: true turns - a new anchored turn holds at the reading line while its reply streams, and following takes over once the reply fills the viewport.
- `content_id:` (string) - default "dynamic" - The content element's dom id - the Turbo Stream append target; defaults to "<id>-messages".
- `default_scroll_position:` (symbol) - one of start|end|last-anchor, default "end" - Where the viewport lands on connect: the newest message (:end), the oldest (:start), or the last anchor: true row (:"last-anchor").
- `id:` (string) - required - The transcript's stable identifier - the content element renders dom id "<id>-messages" for Turbo Streams to target (content_id: overrides it).
- `jump_button:` (boolean) - default true - Renders the floating jump-to-latest button (shown once the reader leaves the bottom). It says how many messages came below the reader and have not been in sight ("3 new messages").
- `preserve_scroll_on_prepend:` (boolean) - default true - Keeps the reading position stable when history prepends into the content element.
- `track_visibility:` (boolean) - default false - Opt-in observation of which rows are on screen - emits a visibility event as the visible set changes.
- PART `message-scroller` - The transcript root the controller drives - runtime scroll state is mirrored here | states: data-mode=following-bottom|free-scrolling|anchored-to-message|settling-jump (always once connected - the 4-state machine); data-scrollable (overflow exists - carries which edges have room (start, end, or both as a space-separated pair); end stays off while following the bottom, which is already closing the gap); data-new-messages (messages came below the reader and have not been in sight - carries how many); data-autoscrolling (a programmatic scroll is settling - the follow-bottom release is suppressed while set); data-pending-scroll (the opening-position hold - rendered for default_scroll_position :end / :"last-anchor", cleared once the position lands (at once for an empty transcript))
- PART `message-scroller-viewport` - The native scroll region (role=region, focusable) - the controller mirrors the same runtime attributes here | states: data-scrollable (overflow exists - the same edge tokens as the root); data-autoscrolling (a programmatic scroll is settling - the dictionary hides the scrollbar by colour while it is set, never by width (the rows would reflow at every scroll)); data-pending-scroll (the opening-position hold (the root's) - the dictionary hides the viewport while it is set)
- PART `message-scroller-content` - The row container and Turbo Stream append target (stable dom id <id>-messages); role=log announces additions
- PART `message-scroller-item` - One transcript row (poetry_message_scroller_item) - the id is how anchoring and Streams find it | states: data-message-id (always - the row's message id); data-streaming (streaming: true - the row is a reply still being written; it is rendered aria-live=off, so no drawing of it is read out); data-scroll-anchor (anchor: true - the turn the controller holds at the reading line)
- PART `message-scroller-spacer` - Tail spacer faking scroll room below a short anchored turn - hidden at height 0
In blocks: `chat` - for a screen, start from the block (MCP compose/describe_block, or `bin/rails g poetry:block`), not from scratch.
- WIRING root: `poetry--core--message-scroller` registers; values auto_scroll, default_scroll_position, preserve_scroll_on_prepend, track_visibility
- WIRING viewport: `poetry--core--message-scroller` targets viewport
- WIRING content: `poetry--core--message-scroller` targets content | `poetry--core--reply-announcer` registers; values replying
- WIRING spacer: `poetry--core--message-scroller` targets spacer
- WIRING jump_button: `poetry--core--message-scroller` actions jump; targets button
- RULE: Stream by drawing the reply's ROW again with more of its text (a replace or a morph of the row), never by appending a node per token.
- RULE: While a reply is being written, render its row with streaming: true (poetry_message_scroller_item(id:, streaming: true)), and render it once more without it when the reply ends or is stopped. A row drawn many times without it is read to a screen reader on every drawing; with it the transcript says once that a reply is being written and says the reply once, whole, when it is finished.
- RULE: Rows are poetry_message_scroller_item(id: message.id) - the id is how anchoring and Streams find them; dom_id: gives the row a DOM id (dom_id(message)) for replace/morph streams.
- RULE: Append new turns with a Turbo Stream targeting the content element's dom id - content_id:, "<id>-messages" by default.
- RULE: History loads PREPEND into the content element - the controller preserves the reading position.
- RULE: Never nest a second scroll container inside the viewport.
