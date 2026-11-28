# AGENTS.md — poetry-figma

The Figma gem, at the S0 spike. Read the README first; the plan lives in the
Poetry notes (Components Library - Figma Integration Plan).

## Rules

- **Never delete and recreate a main component.** Update it in place (clear its
  children, rebuild, keep the node). Its key is what every instance in every
  other file links to.
- Every object the applier makes carries its plan id in shared plugin data
  (namespace `poetry`); lookups go by that id first, then by name.
- A binding is kept only when the token's value is what Chrome drew. Never bind
  by matching values alone, except where Chrome's protocol cannot trace a
  declaration (an input's `::placeholder`), and then only on an exact, unique
  match, marked `"matched": "value"`.
- The plugin must stay TypeScript (Figma requires JavaScript); everything that
  can run outside Figma is Ruby.

## Figma behaviors measured here (2026-11-28, Starter plan)

- `networkAccess.allowedDomains` rejects IP addresses; list `http://localhost:4141`.
- A paint bound to a color variable takes the variable's alpha when first
  assigned; assign again with the opacity to keep it (`setPaints` in apply.ts).
- A variant cannot read `componentPropertyDefinitions`; its set owns them.
- `createSlot()` names its property after the layer; rename after building. Renaming the
  property renames the slot layer too, so slots read back by their property name.
- Starter allows one mode per collection (`addMode` throws "Limited to 1 modes only").
- `new Function` runs in the plugin sandbox, so `eval` works on every plan.
- Figma reloads a development plugin's code only when the plugin is launched;
  send the applier with `--code` to iterate without a relaunch.

## Gates

`bundle exec rake` (tests + RuboCop) and `bundle exec rake plugin:test`.
