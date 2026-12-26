# date_picker - poetry forms components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## date_picker (`poetry_date_picker`)

A date field that opens a calendar popover for selection.

Class: Poetry::Ui::DatePicker::Component - BEM block `poetry-ui-date_picker`.
- `caption_layout:` (symbol) - default "label" - Forwarded to the wrapped Calendar: :dropdown swaps the caption for month + year selects (the date-of-birth recipe - min:/max: bound the year list).
- `contiguous:` (boolean) - default true - Forwarded to the wrapped Calendar: in mode: :range, false lets a range run across unavailable days.
- `described_by:` (string) - Ids for aria-describedby (hint or error text). They describe the trigger, or the typed field under variant: :input, and each month's grid of the wrapped Calendar.
- `fixed_weeks:` (boolean) - default true - Forwarded to the wrapped Calendar: six weeks in every month, or false for only the weeks the month needs (four to six).
- `heading_level:` (symbol) - one of h2|h3|h4|h5|h6 - Forwarded to the wrapped Calendar: renders its month caption as this heading element (:h2 to :h6); unset, the caption is a plain div.
- `label:` (string) - The trigger's accessible name (aria-label).
- `labelled_by:` (string) - Ids for aria-labelledby (a field's label). They name the trigger together with the date it shows, the label first, or the typed field under variant: :input.
- `mode:` (symbol) - default "single" - :single or :range (two-date selection; the trigger shows the joined pair).
- `name:` (string) - required - The form field name - required; the chosen date posts as ISO.
- `number_of_months:` (integer) - default 1 - Forwarded to the wrapped Calendar: how many months the panel shows, month: the first of them. With several, the panel scrolls when the window is too short for it.
- `outside_days:` (symbol) - one of selectable|disabled, default "selectable" - Forwarded to the wrapped Calendar: :selectable keeps the neighbouring months' days live, :disabled draws them disabled.
- `paged_navigation:` (boolean) - default false - Forwarded to the wrapped Calendar: with several months, an arrow turns by the months shown rather than by one.
- `placeholder:` (string) - default "Pick a date" - Trigger text while nothing is chosen.
- `unavailable:` (any) - Forwarded to the wrapped Calendar: the days that cannot be picked, as a list of days, Ranges of days and weekday names (:sunday to :saturday). A pick on one is refused and the panel stays open; a typed date is not checked, so validate it in the model.
- `variant:` (symbol) - default "button" - :button (the default trigger) or :input - a text field that accepts a typed date (parseable text re-selects the calendar) with a calendar icon-button opening the popover. Single mode only.
- `weekday_format:` (symbol) - one of short|narrow, default "short" - Forwarded to the wrapped Calendar: :short (two-letter weekday labels) or :narrow (one letter); the headers keep the full day name for assistive technology either way.
- PART `date-picker` - Root wrapper - the glue controller (formats the trigger label, closes on pick) around the composed Popover + Calendar
- WIRING root: `poetry--core--date-picker` registers; values placeholder, mode (if range?); actions picked on poetry:calendar:change
- WIRING label: `poetry--core--date-picker` targets label
- WIRING input: `poetry--core--date-picker` actions inputChanged on input, inputKeydown on keydown; targets input
- WIRING trigger: `poetry--core--date-picker` actions triggerKeydown on keydown
- RULE: name: is REQUIRED - the chosen date posts as an ISO string (the Calendar's hidden input).
- RULE: value: preselects a date (a Date, Time, DateTime or ISO string; in range mode a Range, a pair or {start:, end:}, as Calendar's selected: takes) - the trigger shows it formatted, no JS needed.
- RULE: min:/max: bound the selectable range; the label + placeholder are the trigger's text.
- RULE: today:, heading_level:, fixed_weeks:, weekday_format: and outside_days: forward to the Calendar as they are (today: pins the marked day; without it the browser's local date is marked).
- RULE: number_of_months: 2 shows several months in the panel and paged_navigation: true turns them together, as on Calendar; the panel then scrolls when the window is too short for it.
- RULE: unavailable: (days, Ranges of days, weekday names) and contiguous: forward to the Calendar: a pick on an unavailable day is refused and the panel stays open. A typed date is not checked against the list (nor against min:/max:), so validate the date in the model.
- RULE: labelled_by: takes the id of a field's label: it names the trigger together with the date the trigger shows ("Due on June 12, 2026"), or the typed field under variant: :input. form.date_picker passes it; by hand, labelled_by: field.control_attributes["aria-labelledby"] in a poetry_field(group: true).
- RULE: described_by: takes the ids of a field's error and hint: they describe the trigger (the typed field under variant: :input) and each month's grid of the calendar, the elements a screen reader lands on. form.date_picker passes them; never write aria-describedby on the picker itself, whose root has no role.
- RULE: key:/id: forwards to the composed Popover and Calendar - a keyed DatePicker renders the same ids on every render: the popover's, and in mode: :range the id of the calendar's description of the range.
- RULE: variant: :input renders a text field with a calendar button - typed parseable dates re-select the calendar; single mode only.
- RULE: Alt with ArrowDown opens the calendar from the trigger (the calendar button too under variant: :input, whose typed field opens on ArrowDown alone); Enter and Space open it as on any button.
- RULE: For an always-visible grid use Calendar directly - DatePicker is the field+popover form.
