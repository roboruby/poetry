# poetry feedback components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## alert (`poetry_alert`)

A callout that highlights an important inline message.

Class: Poetry::Ui::Alert::Component - BEM block `poetry-ui-alert`.
- `variant:` (symbol) - one of default|destructive, default "default", required - The intent axis; :destructive marks errors and announces assertively.
Slots: icon (Optional leading icon; pass icon props (e.g. name: :"triangle-alert"), not a block.; takes poetry_icon props, not a block), title (The heading line of the callout.), action (Optional corner action (a dismiss button or link), pinned to the top-right.).
- PART `alert` - The callout root - role rides the variant (destructive announces assertively via role=alert; default is a polite role=status) | states: data-variant=default|destructive (always - the resolved variant)
- PART `alert-title` - The heading line, rendered when the title slot is set
- PART `alert-action` - The corner action well (with_action) - a dismiss or link pinned to the top-right by the theme
- PART `alert-description` - The body copy - the content block renders here
In blocks: `destructive-panel` - for a screen, start from the block (MCP compose/describe_block, or `bin/rails g poetry:block`), not from scratch.
- RULE: Use poetry_alert for inline callouts - it carries role/aria-live; never a hand-rolled div.
- RULE: destructive announces assertively (role=alert) - reserve it for errors, not emphasis.

## deferred (`poetry_deferred`)

A region that lazily loads its content on visibility, with skeleton and error states.

Class: Poetry::Ui::Deferred::Component - BEM block `poetry-ui-deferred`.
- `loading:` (symbol) - default "lazy" - :lazy fetches when the frame becomes visible; :eager fetches right after paint.
- `src:` (string) - required - The URL to fetch - required; rendering without it raises.
- PART `deferred` - The <turbo-frame> root - src is armed at connect(); failure is a state reflected here, never silent blankness | states: data-error (a frame fetch failed (error response, missing frame, or network error) - the controller stamps the error card; retry clears it)
- PART `deferred-error` - The retryable error card, stamped into the frame from the slotted <template> on failure
- WIRING root: `poetry--core--deferred` registers; values src
- WIRING placeholder: `poetry--core--deferred` targets placeholder
- WIRING error_template: `poetry--core--deferred` targets error
- WIRING retry: `poetry--core--deferred` actions retry on click
- RULE: Use poetry_deferred(src:) for expensive regions - never a spinner div + a hand-rolled fetch.
- RULE: loading: :lazy (the default) fetches on visibility: a deferred region inside a hidden Tabs panel (with_tab defer:) or HoverCard (defer:) loads on first reveal for free.
- RULE: The block is the placeholder (a Skeleton renders when absent); failure shows a retryable error card automatically - never hand-wire loading or error states around it.

## progress (`poetry_progress`)

A progress bar toward task completion, or a sliding one while the amount is not known.

Class: Poetry::Ui::Progress::Component - BEM block `poetry-ui-progress`.
REQUIRED - one of value: / indeterminate: (the bar's amount, or indeterminate: true when it is not known); a call satisfying none raises.
- `indeterminate:` (boolean) - default false - Set true when the amount is not known: a segment slides along the track (it pulses in place under reduced motion), aria-valuenow is left out and the percent readout with it.
- `label:` (string) - required - The progressbar's accessible name and visible caption.
- `max:` (integer) - default 100 - The completion value.
- `show_label:` (boolean) - default true - Set false to keep label: as the accessible name only, with no visible caption - for a bar beside text that already names it.
- `show_value:` (boolean) - default true - Set false to hide the readout.
- `value:` (integer) - The current progress, clamped into 0..max:. Required unless indeterminate: true, which ignores it.
- `value_text:` (string) - The readout's words in place of the percent ("3 of 8 files"), verbatim; also the bar's aria-valuetext. Shown on an indeterminate bar too, which otherwise has no readout.
- `variant:` (symbol) - one of default|success|warning|info|destructive, default "default" - The bar's color by state; default is the theme's primary.
- PART `progress` - Root (role=progressbar, aria-value* and the accessible name) - label, value readout, and track stack here | states: data-variant=default|success|warning|info|destructive (always - the resolved variant); data-indeterminate (indeterminate: true - the amount is not known (no aria-valuenow))
- PART `progress-label` - The visible caption span (label:) - renders unless show_label: false
- PART `progress-value` - The tabular readout - value_text: verbatim, else the percent; renders unless show_value: false, and on an indeterminate bar only with value_text:
- PART `progress-track` - The full-width rail the indicator fills
- PART `progress-indicator` - The filled bar - sized by an inline width percentage computed from value:/max:; indeterminate, a 40% segment sliding along the track
In blocks: `dashboard` - for a screen, start from the block (MCP compose/describe_block, or `bin/rails g poetry:block`), not from scratch.
- RULE: label: is REQUIRED - it is the progressbar's accessible name and, by default, the visible caption.
- RULE: value: is the current progress (0..max:, default max 100); the component computes the width.
- RULE: When the amount is NOT known yet, pass indeterminate: true instead of a made-up value: - the bar slides and aria-valuenow is left out. A small wait inside a button or a row is still a Spinner.
- RULE: value_text: words the readout and aria-valuetext ("3 of 8 files", "1.2 MB of 4 MB") - give it whenever the percent alone says less than the numbers do.
- RULE: Beside text that already names the thing (a row's title, a card's title), pass show_label: false - the name stays for assistive technology and is not printed a second time.
- RULE: variant: colors the bar by state (success / warning / info / destructive), Badge's status words: a bar beside a status badge takes that badge's variant, so a row reads as one state.

## skeleton (`poetry_skeleton`)

A pulsing placeholder shown while content loads.

Class: Poetry::Ui::Skeleton::Component - BEM block `poetry-ui-skeleton`.
- PART `skeleton` - The pulsing placeholder box itself - sized entirely by utility classes
- RULE: Skeleton is a loading placeholder - size it with classes (h-4 w-32); it has no content of its own.
- RULE: Mark the live region that will replace it (aria-busy on the container), not the skeleton.

## spinner (`poetry_spinner`)

An indeterminate loading indicator that announces itself.

Class: Poetry::Ui::Spinner::Component - BEM block `poetry-ui-spinner`.
- `label:` (string) - default "Loading" - What assistive tech announces - name the loading context.
- PART `spinner` - The spinning <svg> itself (the lucide loader-circle) - announces as role=status with aria-label from label:
- RULE: Spinner announces itself (role=status + aria-label) - never a bare spinning div.
- RULE: Set label: for the loading context ('Saving…'); the default is 'Loading'.

## toast (`poetry_toast`)

A brief, auto-dismissing notification message.

Class: Poetry::Ui::Toast::Component - BEM block `poetry-ui-toast`.
Slot REQUIRED: with_title (the message) - a call without it raises.
- `variant:` (symbol) - one of default|success|info|warning|destructive|loading, default "default", required - The intent axis: it picks the icon, and :destructive announces assertively while :loading defaults to persistent.
- `duration:` (integer) - nil = derived: 5000ms, or PERSISTENT when an action slot is present (the missable-undo guard). <= 0 = persistent.
- `politeness:` (symbol) - one of polite|assertive, default "dynamic" - Derived from the variant: destructive announces assertively.
- `show_close_button:` (boolean) - default true - The corner dismiss button - named as the dialog family names it.
Slots: title (The message (REQUIRED - the announced payload's first line).), description (Supporting copy under the title.), action (Typed Button slot (undo / view / retry): clicking it dismisses the toast with reason "action". Its presence makes the toast persistent by default.; takes poetry_button props, not a block; with_action yields NOTHING to the block - no |param|, write content directly).
- PART `toast` - The notification item itself (<li>, role=status) - variant, open state, and the toaster's stack facts all ride here | states: data-open (toast is showing (the server-rendered state; the dismiss exit flips the pair before removal)); data-closed (toast is animating out); data-variant=default|success|info|warning|destructive|loading (always - the resolved variant); data-queued (the toaster holds it hidden past the visible limit (timer paused until a slot frees up)) | vars: --poetry-toast-index (stack position written by the toaster's reflow (newest visible toast = 0))
- PART `toast-icon` - The variant's icon well (aria-hidden; the default variant renders none)
- PART `toast-title` - The message - the announced payload's first line (required slot)
- PART `toast-description` - Supporting copy under the title
- WIRING root: `poetry--core--toast` registers; values duration, politeness; actions pause on mouseenter/focusin, resume on mouseleave/focusout
- WIRING action: `poetry--core--toast` actions dismiss on click; targets action
- WIRING close: `poetry--core--toast` actions dismiss on click; targets close
- RULE: Server-side toasts go through turbo_stream.poetry_toast / the flash recipe - never hand-append into #poetry-toaster.
- RULE: Undo/consequence toasts MUST carry an action slot - action-bearing toasts default to persistent (duration nil); give an explicit duration only when missing the action is safe.
- RULE: variant: :destructive is for failures the user must hear about (it announces ASSERTIVELY); do not use it for styling.
- RULE: Never put required interactions in a toast (toasts are missable) - that is AlertDialog.
- RULE: Toasts are supplementary: never the only place an outcome is recorded.

## toast_trigger (`poetry_toast_trigger`)

A button that shows a toast from the page, with no server round-trip.

Class: Poetry::Ui::ToastTrigger::Component - BEM block `poetry-ui-toast_trigger`.
- `size:` (symbol) - default "default" - The Button size the trigger renders at.
- `template:` (string) - required - The id of the <template> element holding the rendered toast to stamp.
- `toaster:` (string) - Scopes the stamp to one toaster region id on multi-toaster pages; omit for the page's toaster.
- `variant:` (symbol) - default "outline" - The Button variant the trigger renders at.
- PART `toast-trigger` - The stamping button - press clones the template's toast into the toaster region | states: data-variant (always - the Button variant the trigger renders at); data-size (always - the Button size the trigger renders at)
- PART `label` - The Button's label span (the trigger renders AS a poetry Button)
- WIRING root: `poetry--core--toast-trigger` registers; values template, toaster (if); actions fire on click
- RULE: template: names a <template> element id holding ONE rendered poetry_toast - the trigger stamps a clone into the toaster on press.
- RULE: toaster: scopes the stamp to one region id on multi-toaster pages; omit it for the page's toaster.
- RULE: Give the templated toast a duration (auto-dismiss) - repeated presses stack persistent toasts.
- RULE: Server round-trips keep using turbo_stream.poetry_toast - this trigger is for purely client-side moments (copied, undone, queued).

## toaster (`poetry_toaster`)

The region that stacks and manages toast notifications.

Class: Poetry::Ui::Toaster::Component - BEM block `poetry-ui-toaster`.
- `position:` (symbol) - one of top-left|top-center|top-right|bottom-left|bottom-center|bottom-right, default "bottom-right", required - The stack's corner - set here, not per toast; each toast's slide direction follows it.
- `hotkey:` (string) - default "F8" - The keyboard shortcut that focuses the most recent toast.
- `limit:` (integer) - default 3 - The maximum visible toasts; overflow queues hidden with timers held.
- PART `toaster` - The toast viewport itself (<ol>, role=region, data-turbo-permanent) - the corner geometry and the Turbo Stream append target ride here | states: data-position=top-left|top-center|top-right|bottom-left|bottom-center|bottom-right (always - the corner; each toast's slide direction keys off it via group/toaster); data-poetry-top-layer (always - the dismissal layer exempts presses here, so clicking a toast never dismisses the overlay under it)
- WIRING root: `poetry--core--toaster` registers; values hotkey, limit, position
- RULE: Exactly ONE poetry_toaster per layout; it is data-turbo-permanent.
- RULE: Server-side toasts go through turbo_stream.poetry_toast / the flash recipe - never hand-append into #poetry-toaster.
- RULE: Client-side (no round-trip) toasts go through poetry_toast_trigger(template:) + a <template> holding the rendered poetry_toast - the trigger stamps it into the region.
- RULE: Do not announce() toast content yourself - the toast controller already does; double-announcing is a regression.


