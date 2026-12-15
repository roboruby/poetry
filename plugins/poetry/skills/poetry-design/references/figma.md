# figma - bring a Figma design into Poetry

Two doors, independent. Take the first for a palette/theme handoff; the
second when a whole frame must become working components. Both translate
INTO Poetry primitives and tokens - never transcribe Figma's absolute
positions, raw hex, or pixel gaps into markup.

## Door 1: variables -> an AA-gated theme (no paywall, no MCP)

Figma variables become Poetry token overrides through the same importer a
DESIGN.md uses, so imported swatches inherit Poetry's contrast law.

1. In Figma, export the variables as JSON with a free plugin - **Tokens
   Studio** or **Design Tokens** (six7). These use the Plugin API, which
   reads variables on every plan; the REST Variables API is Enterprise-only,
   so do not rely on it.
2. Run `bin/rails "poetry:figma:import[variables.json]"` (or
   `poetry:design:import` - it detects `.json`).
3. **Read the report.** The importer walks DTCG groups and modes, resolves
   `{aliases}`, flattens `primary/DEFAULT` and `primary/foreground`, converts
   hex / rgb / DTCG-object / oklch into Poetry's OKLCH model, then measures
   every touched pair against WCAG AA. A swatch that fails AA is **dropped
   and reported with the nearest passing value** - never shipped. Anything
   with no Poetry role is dropped and listed too; the importer never guesses.
4. It writes `app/assets/tailwind/poetry/design-overrides.css` and wires the
   import. Rebuild CSS. `POETRY_DESIGN_FORCE=1` ships failing pairs on
   purpose (rarely right); `POETRY_DESIGN_JSON=1` prints a machine report.

Names that do not match a Poetry role (`color/brand/600`, say) are dropped,
not invented. Rename in Figma toward Poetry's semantic roles (`background`,
`foreground`, `primary`, `muted-foreground`, `border`, ...) and re-run.

## Door 2: a selection -> components (dual-MCP)

Needs the **Figma MCP** connected alongside the poetry MCP in one agent. The
remote server (`https://mcp.figma.com/mcp`) reads files by node id on every
plan, but a Starter plan, or a View or Collab seat on any plan, gets 20 tool
calls a month; a Dev or Full seat on a paid plan gets 200 a day (600 on
Enterprise). Spend them
on `get_design_context` for the frame, not on exploring. The live
current-selection path (`get_variable_defs` in context) wants the desktop
app plus a Dev or Full seat.

Flow:

1. Read the design - `get_design_context` (React + Tailwind by default),
   `get_variable_defs` (the tokens a selection uses), `get_screenshot` (keep
   layout fidelity).
2. Land the tokens first via Door 1 so Figma's variables line up with Poetry
   theme tokens; reconcile, do not duplicate.
3. Translate, do not copy. Map each Figma node to the nearest Poetry
   primitive - consult `list_components` / `describe_component`; assemble
   with `compose` / `build_page`, never hand-authored markup.
4. Run Poetry `check` LAST - a PASS verdict, not an eyeball.

Mapping guide:

- Auto-layout frame -> a Poetry block or a page section (`compose` routes it).
- Component instance -> the nearest Poetry component; its variant property ->
  the Poetry `variant` option, not a new class.
- Text -> component content / slots.
- Color, spacing, radius tokens -> Poetry theme tokens (Door 1), never
  per-instance CSS.

Optional: the Figma `create_design_system_rules` prompt writes a rule file
that teaches Figma's codegen agent Poetry's conventions - point it here so
token names and helper calls come out right.

Code Connect (Dev Mode showing `poetry_button(...)` ERB) is possible through
`*.figma.ts` template files, which emit any language. It needs a Professional
plan or higher (Professional allows one active library and one framework), a
Dev or Full seat, and a published Figma library Poetry does not ship yet.
Treat it as a later path, not a prerequisite.
