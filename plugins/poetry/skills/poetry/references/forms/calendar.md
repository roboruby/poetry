# calendar - poetry forms components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## calendar (`poetry_calendar`)

A month grid for selecting single dates or ranges.

Class: Poetry::Ui::Calendar::Component - BEM block `poetry-ui-calendar`.
- `caption_layout:` (symbol) - default "label" - :label shows the month text; :dropdown swaps it for month + year selects (jump navigation).
- `contiguous:` (boolean) - default true - In mode: :range, whether a range must be free of unavailable days: true starts a new range at a pick that would run across one, false lets a range run across them.
- `described_by:` (string) - Ids for aria-describedby (hint or error text). They describe each month's grid, the element a screen reader lands on, after the grid's own description of the chosen range in mode: :range.
- `fixed_weeks:` (boolean) - default true - Draws six weeks in every month, so the grid keeps one height; false draws only the weeks the month needs (four to six).
- `heading_level:` (symbol) - one of h2|h3|h4|h5|h6 - Renders the month caption as this heading element (:h2 to :h6) so it joins the page's outline; unset, the caption is a plain div. Under caption_layout: :dropdown the caption holds the selects and stays a div.
- `labelled_by:` (string) - Ids for aria-labelledby (a field's label). They name each month's grid together with the month it shows: the label first, then the month.
- `mode:` (symbol) - default "single" - Picks one date (:single) or a span (:range). Range selection completes on the second click; a click before the start swaps, a re-click clears.
- `name:` (string) - Makes the calendar a form control: the pick posts as an ISO string in a hidden input; range mode posts name[start] + name[end].
- `number_of_months:` (integer) - default 1 - How many months show, month: the first of them and the following ones after it: stacked on a narrow screen, in a row from the md breakpoint. The previous arrow sits in the first month's header and the next arrow in the last one's. Not with caption_layout: :dropdown.
- `outside_days:` (symbol) - one of selectable|disabled, default "selectable" - The neighbouring months' days that fill the first and last weeks: :selectable keeps them live buttons, :disabled draws them disabled (out of the tab order, not selectable, announced unavailable).
- `paged_navigation:` (boolean) - default false - With several months, an arrow turns by the months shown (two at a time under number_of_months: 2); false turns one month.
- `unavailable:` (any) - The days that cannot be picked, as a list: a day (a Date, Time, DateTime or date text), a Range of days, or a weekday name (:sunday to :saturday). Such a day is not disabled: it keeps focus and the arrow keys, is announced unavailable (aria-disabled) and drawn struck through, and a pick on it is refused. The calendar stops the pick, never a request, so validate the date in the model too.
- `week_numbers:` (boolean) - default false - Adds the ISO week-number column (each row's Thursday decides the number).
- `week_start:` (integer) - default 0 - The first weekday column (0 = Sunday .. 6 = Saturday).
- `weekday_format:` (symbol) - one of short|narrow, default "short" - The weekday column labels: :short is two letters of the locale's abbreviated name (Su, Mo), :narrow one (S, M). Either way each header is named by the full day name for assistive technology.
- PART `calendar` - Root wrapper - the calendar controller (navigation, selection, roving arrow keys) rides here
- PART `calendar-months` - Several months only (number_of_months: above 1): the wrapper that lays the months out, stacked below the md breakpoint and in a row from it
- PART `calendar-month` - Several months only: one month, its own calendar-nav over its own calendar-grid
- PART `calendar-nav` - The header row - previous/next month Buttons around the caption; with several months each month has one, the previous Button in the first only and the next Button in the last only
- PART `calendar-caption` - The month label ('July 2026'), a div or the heading heading_level: names - the controller rewrites it on navigation from the localized month names; under caption_layout: :dropdown it holds the month/year NativeSelect pair instead (the controller reflects navigation into them)
- PART `calendar-week-number` - The ISO week column (week_numbers:) - a columnheader stub plus one muted rowheader number per week; non-interactive
- PART `calendar-dropdown` - One caption dropdown unit (caption_layout: :dropdown) - the visible label with the real <select> stretched invisibly over it (the invisible-overlay pattern) | states: data-calendar-unit=month|year (always - which unit this select drives)
- PART `calendar-caption-label` - The visible text + chevron of a caption dropdown (aria-hidden - the overlaid select carries the value)
- PART `calendar-dropdown-value` - The label's text span - the controller rewrites it on navigation (month name or year)
- PART `calendar-grid` - The role=grid, named by the month shown (each month's own, with several), after the ids labelled_by: gives, and described by the ids described_by: gives - the weekday header row plus six week rows (42 cells, always full weeks); with fixed_weeks: false the rows the month does not need are hidden
- PART `calendar-weekdays` - The role=row of weekday column headers
- PART `calendar-weekday` - One role=columnheader day label, two letters or one (weekday_format:), named by the full day name
- PART `calendar-week` - One role=row of seven day cells (hidden when fixed_weeks: false and the month does not reach it)
- PART `calendar-day-cell` - The role=gridcell wrapper - aria-selected lives HERE (the ARIA grid contract; it is not valid on the button)
- PART `calendar-day` - One day <button>, named by its full date with the weekday - the selection vocabulary and the roving tab stop ride here | states: data-date (always - the day's ISO date (the controller's selection key)); data-selected (the day is the single-mode pick, or a start-only range pick (bare; a complete range wears the range-* trio instead)); data-range-start (the day starts a COMPLETE range); data-range-end (the day ends a COMPLETE range); data-range-middle (the day sits strictly inside a complete range); data-today (the day is today (aria-current=date rides along)); data-outside (the day belongs to a neighbouring month (leading/trailing fill); disabled as well under outside_days: :disabled); data-unavailable (the day is in unavailable: (aria-disabled=true rides along; the button is not disabled, so it takes focus and refuses a pick))
- PART `calendar-day-label` - The day-number span inside the button
- PART `calendar-selection` - Range mode only: the visually hidden description of the chosen range ('Selected range: Friday, June 5, 2026 to Thursday, June 18, 2026', empty until the range completes) the grid names with aria-describedby; the controller rewrites it as the range changes
- WIRING root: `poetry--core--calendar` registers; values month, selected, mode (if range?), range_start (if range?), range_end (if range?), week_start, min, max, today (if today_given?), fixed_weeks (unless fixed_weeks), outside_days (if outside_days_disabled?), paged_navigation (if paged_navigation), unavailable (if unavailable_given?), contiguous (unless contiguous), month_names, day_names, day_label_format, range_description (if range?)
- WIRING day: `poetry--core--calendar` actions select on click; targets day
- WIRING nav_previous: `poetry--core--calendar` actions previousMonth on click; targets previousButton
- WIRING nav_next: `poetry--core--calendar` actions nextMonth on click; targets nextButton
- WIRING dropdown: `poetry--core--calendar` actions jump on change
- WIRING grid: `poetry--core--calendar` actions keydown on keydown; targets grid
- WIRING caption: `poetry--core--calendar` targets caption
- WIRING start_input: `poetry--core--calendar` targets startInput
- WIRING end_input: `poetry--core--calendar` targets endInput
- WIRING hidden_input: `poetry--core--calendar` targets input
- WIRING selection: `poetry--core--calendar` targets selection
- RULE: name: makes it a form control (the chosen date posts as an ISO string in a hidden input; range mode posts name[start] + name[end]).
- RULE: month:/selected:/min:/max:/today: accept a Date, Time, DateTime or ISO string (nil or blank is no date); min:/max: bound the selectable range.
- RULE: mode: :range selects a span - selected: takes a Range (an exclusive Date...Date ends the day before), [start, end], or {start:, end:}; the second click completes, click-before-start swaps, re-click clears.
- RULE: The grid is server-rendered - it shows a valid month with no JS; the controller adds navigation + selection.
- RULE: For a text-field + popover, use DatePicker (it composes this) - a bare Calendar is the always-visible grid.
- RULE: caption_layout: :dropdown swaps the month label for month + year selects (jump navigation); the year list derives from min:/max: when both are set, else ten years around the initial month.
- RULE: week_numbers: true adds the ISO week column (each row's Thursday decides the number).
- RULE: fixed_weeks: false draws only the weeks the month needs (six, the default, keeps one height); weekday_format: :narrow draws one-letter weekday headers; outside_days: :disabled makes the neighbouring months' days unselectable; heading_level: renders the month caption as a heading.
- RULE: Each day is named with its weekday (poetry.calendar.day_label, a strftime format) and the grid by the month shown; the arrows turn aria-disabled when min:/max: leaves nothing to reach that way.
- RULE: Range mode describes the chosen range to assistive technology (poetry.calendar.selected_range, on the grid's aria-describedby); give a calendar in a loop a key: so its description's id stays stable.
- RULE: labelled_by: takes the id of a field's label and names each month's grid by it, together with the month the grid shows ("Starts on June 2026"): the grid gets an id of its own and is labelled by the label, then by itself. form.calendar passes it; by hand, labelled_by: field.control_attributes["aria-labelledby"] in a poetry_field(group: true).
- RULE: described_by: takes the ids of a field's error and hint and describes each month's grid by them, after the range's own description: the grid is what a screen reader lands on. form.calendar passes them; by hand, described_by: field.control_attributes["aria-describedby"]. Never write aria-describedby on the calendar itself: its root has no role, so nothing reads a description there.
- RULE: number_of_months: 2 shows several months, month: the first of them: each has its own caption and its own grid, stacked on a narrow screen and in a row from the md breakpoint, with the previous arrow in the first month's header and the next arrow in the last one's. A day both months show is drawn in both, one day in the whole calendar takes Tab, and the arrow keys cross from month to month. paged_navigation: true turns the arrows by the months shown, not by one. Not with caption_layout: :dropdown.
- RULE: unavailable: lists the days that cannot be picked - a day, a Range of days or a weekday name (:sunday to :saturday) - as a second state beside disabled: the day keeps focus and the arrow keys, says aria-disabled, wears data-unavailable, is drawn struck through and refuses a pick. The list is rendered into the page, so a rule it cannot say is Ruby over the days in reach (unavailable: days.reject { |day| open_on?(day) }); the calendar stops a pick, never a request, so validate the date in the model too.
- RULE: contiguous: (default true) keeps a range free of unavailable days: a pick that would run across one starts a new range at the picked day. contiguous: false lets a range run across, and the unavailable days inside keep the range's marks.
