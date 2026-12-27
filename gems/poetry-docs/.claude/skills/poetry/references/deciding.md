# deciding - which component

Match the INTERACTION MODEL first - what the user does - and the
visual treatment second. The look is the theme's job; the
component's job is behavior. When a whole screen is the brief,
the `compose` MCP tool routes to a vetted block BEFORE any of
this (see `references/blocks.md`).

## Options are VALUES vs options DO things

- Choosing writes a form value: Select (closed pick), Select
  `multiple:` (pick several from a short list - the labels in
  the trigger), NativeSelect (zero-JS forms), Combobox (filter
  to pick), Combobox `multiple:` (type to filter and pick
  several - chips), RadioGroup (few always-visible exclusive
  choices), ToggleGroup `type: :single` (exclusive UI state, no
  form machinery).
- Choosing runs an action: DropdownMenu (per-item actions),
  ContextMenu (right-click/long-press), Menubar (app-wide command
  strip), Command (searchable palette).
- The rule: if the choice submits, it is never a menu; if it
  navigates or mutates, it is never a select.

## Overlays

- Dialog: interrupt for a task; focus trapped; explicit close.
- AlertDialog: confirm a destructive or irreversible act - no
  light dismiss, the cancel action is the default focus.
- Sheet: a side panel for secondary work while the page stays
  visible; Drawer: the bottom-edge mobile-first surface.
- Popover: a light-dismiss micro-surface anchored to its trigger.
- HoverCard: a hover PREVIEW - never interactive controls.
- Tooltip: one line of labeling; never actions, never required
  information.

## Chips, toggles, badges

- Exists until removed (recipients, filters): TagGroup.
- A choice among chips that exist, one or several, in a grid a
  screen reader walks, and it can post: TagGroup
  `selection_mode:` (`selection_name:` posts it).
- On/off UI state: Toggle; a row of pressed buttons that holds
  interface state and posts nothing: ToggleGroup.
- Picked from a list that is not all on screen: Combobox
  `multiple:` (its chips remove back into the option list;
  TagGroup chips are just gone).
- Static status: Badge - never clickable.

## Quantity, progress, waiting

- A quantity within a known range (disk, seats, strength): Meter.
- An operation completing over time: Progress (determinate only).
- Unknown duration: Spinner; structure-shaped waits: Skeleton;
  Turbo-loaded regions: Deferred.

## Text and value entry

- One line: Input; multi-line: Textarea; search: SearchField
  (Escape clears, the clear affordance rides it).
- Fixed format: Input `mask:`; numbers: NumberField; one-time
  codes: InputOtp.
- Dates and times: DateField / TimeField (segmented editing);
  DatePicker when a calendar aids the pick; Calendar alone for
  in-page selection; Slider / range for magnitudes.
- File upload: FileInput (`variant: :dropzone` when dragging is
  the point).

## Structure and records

- Tabular records with sort/filter/page: DataTable
  (server-driven URL state); plain semantics: Table.
- Label:value facts on a detail page: MetadataList; one KPI:
  Stat; grouped content: Card; freeform rows: Item.
- Hierarchy that expands and collapses: Tree; app navigation:
  Sidebar (shell) / NavigationMenu (site) / Tabs (views of one
  thing); progressive disclosure: Accordion (a one-off:
  Collapsible).
- Grouped controls in ONE Tab stop: Toolbar; visually fused
  buttons: ButtonGroup.

## Chat and agent replies

- The message form: Composer (a growing field; the server turns
  Send into Stop while a reply runs). It is a form of its own,
  never a field inside another form.
- One turn: Message (author, avatar, content) holding a Bubble
  (aligned to its sender); MessageScroller keeps the newest turn in
  view.
- The reply's text: Markdown (rendered safely, a reply still
  streaming included); a claim's source: Citation in the sentence
  and Sources under the reply.
- The steps an agent took (tool calls, searches, a reasoning
  summary): Trace, one line per step.
- Files sent with a message: Attachment; code in a reply:
  CodeBlock.

## Suggestions while typing

- The text itself is the value and the suggestions only help
  type it (a search box, a city): Autocomplete.
- The value must be one of the options (an assignee, a country):
  Combobox.

## Motion and islands

- Motion (the poetry-motion gem) decorates content that already
  reads: the server renders every effect's finished state, so pick
  an effect only when its movement says something (a figure that
  changed, a list that reordered) and never to carry information
  alone.
- Reduced motion is honoured for you: every component is stilled
  for a person who asked for it (the system's setting, or
  `data-motion="reduce"` on `<html>`), so never add a motion class
  to a Poetry helper. Motion on an element of your own is yours to
  still with `motion-off:` (`motion-off:transition-none`), which reads
  both; Tailwind's `motion-reduce:` reads the system alone.
- State that lives on the client and changes many times a second
  (an editor, a map, a canvas) is an island (the poetry-island
  gem, `poetry_island`); everything else stays a component with a
  Stimulus behavior.

## When two still fit

Prefer the narrower component (Stat over a hand-built Card;
SearchField over Input-plus-button), and prefer the one whose
KEYBOARD contract matches what the user expects to press. If the
answer still is not obvious, the block catalog probably already
composed it - check `references/blocks.md` before building.
