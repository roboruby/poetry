---
name: poetry
description: >-
  Build Rails views with the Poetry component library: helper
  contracts, options, slots, blocks, and the check workflow. Use
  whenever writing or editing ERB/UI in an app that has Poetry
  installed.
---

# poetry - component usage

Generated from the Poetry registry (96 components + 13 chart components + 21 motion effects + 1 island component + 11 blocks). After updating
Poetry gems, regenerate with `bin/rails g poetry:skill`.

## Guardrails

- FIRST MOVE, for every brief: call the poetry MCP `compose` tool
  with the task text, before writing any ERB. It routes you to the
  matching vetted block (source included, adapt in place - the
  known winning path for screens) or to the right components for
  single-component work. No MCP? `bin/poetry start <the task>`
  gives the same answer from a shell, and `bin/poetry` lists what
  else it has (both come with the poetry-agent gem); with no
  `bin/poetry` in the app or no poetry-agent in its bundle, open
  `references/blocks.md`, the list of blocks (a block's source is
  `references/blocks/<name>.md`), and run
  `bin/rails g poetry:block --list`. Composing a screen from
  scratch when a block matched is the known losing path.
- Compose with the `poetry_<name>` helpers; never hand-write `cn-*`
  classes, raw hex/oklch colors, or off-scale arbitrary values -
  tokens and variants carry the design.
- Options are keywords; content is the block. Helpers take at most
  the positional arguments their contract lists - most take none.
- A typed slot renders another component: the call takes THAT
  component's props, never a render block.
- Icon names are kebab-case symbols: `:"circle-check"`, never
  `:circle_check`.
- Status reads as a set: one badge treatment family per surface -
  never mix solid (default/destructive) and soft
  (success/warning/info) pills in one table.
- Page framing: a section that IS the page's subject keeps its
  container and breathing room (`mx-auto max-w-* p-6`); a bare
  component at the viewport origin reads cramped. Drop the wrapper
  when composing into an already-padded frame.
- One visual theme per app (chosen at install); components read
  tokens, never restate them.
- Browser agents (WebMCP): opt a rendered component into the user's
  own agent with `webmcp: "name"` on the call - only components that
  declare tools (Combobox, Composer, Dialog, Sheet, Drawer, Tabs; `describe_component`
  at `full` lists them); a form becomes a tool with
  `poetry_webmcp_form(tool: { name:, description: })` (autosubmit is
  GET-only). Needs the poetry-agent gem; check gates the opt-ins.
- Check comes LAST: run `bin/poetry check <the files you wrote>` (or
  the poetry MCP `check` tool; neither boots the app) as the FINAL action, after
  your last edit. No `bin/poetry` in the app yet, or no poetry-agent
  in its bundle: `bin/rails poetry:check`. An edit made after your last check is
  unverified markup - re-run check before finishing, every time.

## Find your component

Not sure WHICH component the job calls for? Open
`references/deciding.md` first - the decision tree matches the
INTERACTION MODEL (what the user does), never the visual look.

Every component has a file of its own that holds its full contract
(options, variants, slots, parts, wiring, RULE and TROUBLE lines), at
`references/<family>/<name>.md` (autocomplete: `references/forms/autocomplete.md`).
The lines below give each family and its names. Open the files of
the components you are composing with, and only those. A family's
own file is an index, one line a component, for choosing among
them. A block's file holds its source.

- **forms** (`references/forms.md`): autocomplete, button, button_group, calendar, checkbox, combobox, date_field, date_picker, date_time_field, field, field_group, field_separator, fieldset, file_input, input, input_group, input_otp, label, native_select, number_field, questionnaire, radio_group, search_field, select, sensitive_input, slider, switch, textarea, time_field, toggle, toggle_group, form_builder (the form builder's rules)
- **overlays** (`references/overlays.md`): alert_dialog, command, command_dialog, context_menu, dialog, drawer, dropdown_menu, hover_card, menubar, popover, sheet, tooltip
- **data** (`references/data.md`): accordion, avatar, badge, card, carousel, clipboard_text, code_block, collapsible, data_table, empty, item, metadata_list, meter, reorderable_list, sparkline, stat, table, tag_group, timeline, toolbar, tree, typeset
- **feedback** (`references/feedback.md`): alert, deferred, progress, skeleton, spinner, toast, toast_trigger, toaster
- **navigation** (`references/navigation.md`): breadcrumb, navigation_menu, pagination, sidebar, tabs
- **foundations** (`references/foundations.md`): icon, inbox_link, kbd, link, marker, separator
- **chat** (`references/chat.md`): attachment, bubble, citation, composer, markdown, message, message_scroller, sources, trace
- **layout** (`references/layout.md`): aspect_ratio, resizable, scroll_area
- **blocks** (`references/blocks.md`): action-bar, app-shell, chat, dashboard, data-index, destructive-panel, page-header, pricing, section-card, stepper, top-nav
- **charts** (`references/charts.md`): adapter_chart, area_chart, bar_chart, composed_chart, container, legend_content, line_chart, pie_chart, radar_chart, radial_bar_chart, scatter_chart, tooltip_content, tooltip_layer
- **motion** (`references/motion.md`): animated_list, background, confetti, dock, draggable, globe, layout_group, magnetic, marquee, number_ticker, parallax, particles, scramble, scroll_progress, shared_element, spotlight_card, swipe_cards, text_reveal, tilt_card, typewriter, word_rotate
- **islands** (`references/islands.md`): island

## Composing a page? Load poetry-design

Building or restyling a full page, screen, or dashboard - not a
lone component? Load the `poetry-design` skill BEFORE composing:
theme fit, page macrostructure, hierarchy, status color, and the
finishing audit live there. Component contracts alone do not make
a composed page - and neither does guidance: start the page from
`compose`'s block match and adapt, don't rebuild its advice from
a blank file.

## Authoring a component? Load poetry-component

Building a component of your own - one this catalog doesn't
cover? Load the `poetry-component` skill BEFORE writing the
class: the canonical anatomy (section order), the documentation
standard, and the audit checklist live there.
