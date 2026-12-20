# poetry feedback components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/feedback/<name>.md`.

- alert (`poetry_alert`): A callout that highlights an important inline message.
- deferred (`poetry_deferred`): A region that lazily loads its content on visibility, with skeleton and error states. [requires: `src:`]
- progress (`poetry_progress`): A progress bar toward task completion, or a sliding one while the amount is not known. [requires: `label:`; one of value: / indeterminate: (the bar's amount, or indeterminate: true when it is not known)]
- skeleton (`poetry_skeleton`): A pulsing placeholder shown while content loads.
- spinner (`poetry_spinner`): An indeterminate loading indicator that announces itself.
- toast (`poetry_toast`): A brief, auto-dismissing notification message. [requires: `with_title`]
- toast_trigger (`poetry_toast_trigger`): A button that shows a toast from the page, with no server round-trip. [requires: `template:`]
- toaster (`poetry_toaster`): The region that stacks and manages toast notifications.
