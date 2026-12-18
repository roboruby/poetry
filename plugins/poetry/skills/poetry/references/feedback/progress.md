# progress - poetry feedback components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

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
