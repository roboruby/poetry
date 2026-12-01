# audit - review a finished screen

Deterministic first, judgment second. Most AI-UI slop is mechanically
detectable; run the machines before offering opinions. And the machines
also run LAST: any edit the audit produces re-opens the gate - finish
with a clean `poetry:check` run AFTER the final edit, never before it.

## Run the linters

- `bin/rails poetry:check` - the hard gate: unknown components, options,
  variants, icon names, arity, wiring. Errors block; fix them first.
- `POETRY_CHECK_DESIGN=1 bin/rails poetry:check` - adds the design-slop
  tier (warnings; the taste tier). `POETRY_CHECK_JSON=1` for machine
  output; both accept a glob argument for one file.
- `bin/rails poetry:verify` - classes vs the compiled CSS (catches classes
  that never compiled, i.e. styles silently not applying).

## The design-lint rules (what each catches)

Every finding names its fix in the message. The 28 rules:

- `card-in-card` - a Card nested in a Card; flatten to one containment level.
- `icon-tile-over-heading` - the decorative icon-in-a-tile stacked above
  every heading; the stock AI-UI tell.
- `wall-of-cards` - everything boxed identically; vary the surface or merge
  regions.
- `off-scale-arbitrary` - `w-[347px]`-style values that sit off the scale;
  use the scale spelling.
- `gradient-off-token` - gradients built from palette utilities instead of
  tokens.
- `heading-skip` - h1 -> h3 ladder skips (remember Card titles default h3;
  pass `title_tag:`).
- `mixed-status-weight` - solid and soft status pills mixed in one table;
  keep one treatment family per surface.
- `center-everything` - body copy and controls center-aligned page-wide;
  center is for empty states and heroes.
- `shadow-stack` - stacked/oversized shadows on nested surfaces.
- `type-scale-monotony` - all content text at one size; hierarchy needs a
  scale (DOM tier - reads computed styles).
- `adjacent-same-surface` - sibling regions with identical surfaces and no
  separation (DOM tier).
- `contrast-adjacent` - adjacent text failing contrast against its own
  surface (DOM tier).
- `stock-theme-nudge` - the app still wears the stock look while a foreign
  DESIGN.md is present (DOM tier).
- `em-dash-overuse` - five or more em dashes in the page copy; the LLM
  prose tell. Rewrite most as periods, commas, or parentheses.
- `marketing-buzzword` - stock SaaS phrases ("streamline your",
  "enterprise-grade"); say what the product concretely does.
- `aphoristic-cadence` - "Not a X. Y." / "No X. Just Y." constructions;
  one lands, three read as generated copy.
- `numbered-section-markers` - sequential 01/02/03 editorial markers; cut
  the numbers or vary the section anatomy.
- `repeated-section-kickers` - a tracked-caps kicker above every section
  heading; keep at most one.
- `hero-eyebrow-chip` - a text eyebrow directly above the h1; fold it into
  the heading or cut it (badge announcement pills are fine).
- `oversized-h1` - display-size type (text-7xl+) carrying 40+ characters;
  shorten the headline or step the size down.
- `undersized-ui-text` - functional text under the 11px legibility floor
  (`text-[10px]`, an inline `font-size: 0.6rem`); UI text starts at
  `text-xs`. Size the label up, or drop the tracked-caps treatment that
  tempted the size.
- `blinking-cursor` - an animated caret glyph or hairline bar after copy;
  the fake-terminal typing tell. Cut it (a real caret belongs to a real
  input).
- `content-hidden-at-rest` - content at a bare `opacity-0` revealed by a
  hover at most, or never (waiting for a script); keyboard, touch and a
  failed script never see it. Render it visible, or reveal on
  `focus-visible` and a state too.
- `radial-halo` - a radial gradient, a zero-offset glow shadow
  (`shadow-[0_0_40px_...]`) or a blurred, rounded, positioned color blob;
  the neon hero tell. Use a flat token surface, the theme's `shadow-*`
  steps, or one directional scrim over imagery.
- `glyph-icon` - a symbol character doing an icon's work: all an element
  holds (`☰` in a button, `⌄` in a span, a row of `★`) or leading or
  trailing the words (`✓ Done`, `Products ▾`, `Learn more →`); and an
  emoji that is a button's, a link's or a summary's whole content with
  nothing else to name it. The reader's font draws a symbol, differently
  on every platform, and it is read aloud by its Unicode name. Render
  `poetry_icon` (the finding says what to look it up by). Keyboard keys
  (`⌘K`), code and a symbol between words are left alone.

Motion floor (perception physics, theme-independent - they read the motion
utilities an element carries):

- `motion-ease-in` - a bare `ease-in` on a transition; ease-in decelerates
  into rest, wrong for UI. Use `ease-out` for enters, `ease-in-out` for
  moves (a state-scoped `data-closed:ease-in` exit is fine).
- `motion-duration-ceiling` - a UI transition over ~500ms (`duration-700`,
  `duration-1000`, `duration-[800ms]`); past ~300ms UI reads as laggy.
- `motion-scale-from-zero` - an animated element resting at `scale-0`; it
  erupts from nothing. Start from `scale-95` with opacity, not zero.

`transition-all` is a REPORT-ONLY advisory (`bin/rake design:motion`), not a
gate: it animates every property including layout, so prefer the specific
transition (`transition-colors`, `transition-[color,box-shadow]`,
`transition-transform`). poetry ships the upstream default, so re-timing it
is a design decision, surfaced rather than enforced.

## Inventory it (the whole app, deterministic)

`bin/rails poetry:audit` writes `.poetry/audit/` - `summary.json` (the
headline numbers), `inventory.json` (components by call sites, every
declared axis with the values the templates pass and the values they never
pass, raw colors and off-scale lengths by uses, font sizes per template,
icons), `health.json` (every check and design finding with file, line and
fix), `flows.json` (routes, pages with the components they render, link
and form edges with unresolved targets recorded by kind, partials nothing
renders) - and `report.html`, the same numbers as a page. Cite the JSON
fields; never re-count what the files already hold. An axis value no
template passes is a state the app has no coverage of; a partial with no
static render site is listed beside the dynamic renders, never declared
dead.

## Score it (deterministic)

When the audit needs a NUMBER - a PR gate, a before/after, a fleet
sweep - compute the adherence score from findings, never from a
subjective sense of overall quality (the spectrum-audit rule).

Severity weights, fixed:

- **Critical 10** - each `poetry:check` ERROR (unknown component/option/
  variant/icon, arity, wiring, slot misuse). These also block outright.
- **High 5** - each `poetry:verify` failure (a class that never
  compiled: styling silently not applying).
- **Medium 2** - each design-slop WARNING (`POETRY_CHECK_DESIGN=1`, the
  rules above).
- **Low 1** - each critique-checklist finding (the judgment items; name
  the surface for every one you count).

Per category: `score = 100 - min(100, sum_of_weights)`. Overall
adherence = the weighted mean: contracts 40%, compiled styling 25%,
design slop 25%, critique 10%. Report all four category scores plus the
overall, each with its finding count - a score with no finding list is
not a score.

## The critique checklist (what detectors cannot see)

Work the rendered page, not the source:

1. **Squint test** - blur your eyes (or shrink the screenshot): does the
   page still have a shape - regions, a focal point, a reading order? If
   it goes uniform gray, hierarchy is missing.
2. **One-decision test** - can you say in one sentence what this page most
   wants the user to do? Is that the one filled-primary element?
3. **Consistency sweep** - same state, same treatment; same gap rhythm per
   region; aligned edges (one container width, not three).
4. **Content honesty** - would a real user's data look like this? Plausible
   distributions, realistic names/dates/amounts, an empty state where the
   data could be empty.
5. **Framing** - does the page's subject have breathing room? Does anything
   sit naked at the viewport origin?

Report findings in the linters' voice: name the surface, name the fix, and
express every fix through a token, variant, option, theme, or DESIGN.md
override - never per-instance CSS. Host CSS touching a THEME-OWNED `cn-*`
class (one a Poetry dictionary emits, or the installed fragment defines) is
either a DECLARED override (listed by `bin/rails poetry:design:overrides`;
respect it - it is recorded design intent) or drift to flag, never silently
extend. A host kit's own `cn-*` classes are the host's, not overrides;
never ask for them to be declared.
