# The eval harness

The empirical backbone: poetry's thesis — *an
LLM operating inside a constrained, legible UI system produces better UI than
one generating raw markup* — is a falsifiable claim, and this directory is the
experiment that tests it. Two halves:

- **Mechanical** (deterministic, token-free, in CI): frozen task arms scored
  by cross-arm gates. `rake eval:scorecard`, guarded by `rake eval:verify`.
- **Judged** (LLM, on-demand, never in CI): screenshots of both arms compared
  by a paired judge. `rake eval:capture` + `rake eval:judge`.

## Layout

- `arms/<task>/{poetry,raw_tailwind}.html.erb` — 31 frozen task pairs, one per
  component family. Raw arms are FROZEN representative generations, realistic
  and never strawmen, authored WITH the typical failure modes (the A/B tell).
- `captures/<task>/<arm>.png` — the judge's evidence: every arm rendered in
  the dummy through the browser rig (light, 1024×768, reduced motion), with
  one representative reveal click on overlay-family tasks (identical on both
  arms — an arm whose trigger does nothing captures that truth).
- `results/<date>/judge-verdicts.json` — committed FROZEN-arm judge runs
  (`judge-v1`; the calibration lives here and only here).
- `results/2026-07-07/` is the FROZEN pre-registered benchmark run — never
  rewritten; `results/2026-07-08/` is its remediation run (subset
  regeneration + theme variants) layered beside it.
- `results/<date>/` benchmark artifacts: `generated/<task>/<arm>.html.erb`
  (the agent-written arms), `generation-manifest.json`, `generated-scorecard.json`,
  `captures/`, `benchmark-verdicts.json`, `results.json` (`results-v1`).
- `runner.rb` — the mechanical scorer (arms_root swaps the corpus).
  `judge.rb` — the paired judge. `benchmark.rb` — the generated-arm
  benchmark driver.

## The honesty rules

1. **Scorer portability:** cross-arm gates run identically on every
   arm and are the only comparable numbers; `poetry_only` gates cannot
   structurally fail a non-poetry artifact and are reported as diagnostics,
   never as comparisons.
2. **The judge is blind:** it sees the brief, both screenshots, and both
   cross-arm ledgers — never the poetry_only diagnostics, never which arm is
   which. Captures stage to position-named tmp files outside the repo (the
   repo path itself says "poetry"); `Judge.assert_blind!` raises on any leak.
3. **The judge is paired, never absolute** (the calibration finding: judges
   are near chance on absolute design scores, usable on paired comparison
   with concrete axes): forced choice per axis — hierarchy · composition ·
   clarity · brief_fit — plus overall, with rationale.
4. **Position bias is measured, not assumed away:** 3 votes per presentation
   order (A/B, then B/A; the claude CLI exposes no temperature control, so
   the swap discipline carries the determinism load). A verdict that only
   ever appears in one order is discarded as position-biased; the majority of
   surviving votes decides; no survivor = `inconclusive`, an honest verdict
   class that is reported, not hidden.

## Commands

| Command | What | Needs |
|---|---|---|
| `rake eval:verify` | Regression net: poetry arms fully green, every raw arm still fails ≥1 cross-arm gate. **In the default gate / CI.** | nothing |
| `rake eval:scorecard` | Full mechanical scorecard → `tmp/eval-scorecard.json`, folding the latest committed judge verdicts as a read-only `judged` section | nothing |
| `rake eval:capture` | Screenshot all 62 arms → `eval/captures/` | Chrome |
| `rake eval:judge` | Paired judge over the frozen arms → `eval/results/<date>/judge-verdicts.json` | Chrome captures + the `claude` CLI |

`eval:judge` env: `POETRY_JUDGE_TASKS=a,b` (subset), `POETRY_JUDGE_MODEL`
(default `claude-sonnet-5`), `POETRY_JUDGE_CONCURRENCY` (default 4),
`POETRY_JUDGE_DATE` (results dir override).

## Calibration — the frozen arms have known intended winners

The raw arms were authored WITH failure modes, so the intended winner is the
poetry arm on every task: a frozen-arm judge run is the harness's own
calibration set, and its agreement rate is reported in the verdicts file
(`calibration` key) **before any thesis claim rests on the judge**.
Inconclusives count against agreement in the headline rate (`agreement_rate`)
and are excluded in `agreement_rate_decided`.

## Cadence

- **Mechanical** (`eval:verify`): every default-gate run, every CI push.
- **Judged** (`eval:capture` + `eval:judge`): **on demand — per release and
  per major milestone. Never in CI** (real cost, nondeterministic residue
  even with the swap discipline). Re-record captures first when components
  or themes changed.

## The generated-arm benchmark (the thesis test)

Frozen arms measure the *system's floor*; the thesis claim is about **agent
output**. Protocol pre-registered before the run: per brief, generation agent A works in a
fixture host WITH poetry (the installed surface: the AGENTS.md section from
`rails g poetry:agents`, llms.txt/llms-full.txt materialized from the live
registry, `bin/check` wrapping `poetry:check`), agent B in a raw-Tailwind
twin — same model, same turn budget, ONE identical prompt (the treatment
lives entirely in host files). Both outputs run the full mechanical array,
then this judge. Stages (each idempotent/resumable; `eval:benchmark:run`
chains them):

| Command | What |
|---|---|
| `rake eval:benchmark:hosts` | Build the twin fixture hosts (token-free) |
| `rake eval:benchmark:generate` | claude CLI agents write every arm → `generated/` + manifest |
| `rake eval:benchmark:score` | Mechanical gates on generated arms → `generated-scorecard.json` |
| `rake eval:benchmark:capture` | Screenshots, stylesheet compiled WITH the generated arms as a Tailwind source (no purge bias) |
| `rake eval:benchmark:judge` | The paired judge → `benchmark-verdicts.json` (never `judge-verdicts.json`) |
| `rake eval:benchmark:capture_themed` | Theme variant: poetry arms recaptured under `POETRY_BENCH_THEME` (default vega), raw PNGs reused byte-for-byte from the source run |
| `rake eval:benchmark:aggregate` | Fold into `results.json` (`results-v1`) with the pre-registered prediction checks |

Env: `POETRY_BENCH_DATE`, `POETRY_BENCH_MODEL`, `POETRY_BENCH_MAX_TURNS`,
`POETRY_BENCH_HOSTS`, `POETRY_BENCH_TASKS`, `POETRY_BENCH_CONCURRENCY`,
`POETRY_BENCH_FORCE=1`, plus the `POETRY_JUDGE_*` family for the judge leg.
Variant runs (remediation): `POETRY_BENCH_ARMS` regenerates only the
listed arms (the control stays the pre-registered sample);
`POETRY_BENCH_SOURCE` points judge/capture_themed at another run's
`generated/` (+ its `captures/` for reused raw PNGs);
`POETRY_BENCH_CAPTURES_DIR` and `POETRY_BENCH_VERDICTS` name a variant's
captures dir and verdicts file so the run's own `benchmark-verdicts.json`
stays frozen. `results-remediation.json` (schema `results-remediation-v1`)
folds the subset re-run + theme variants; the pre-registered `results.json`
is never rewritten.

Fairness invariants (runtime-enforced where possible): generation is
hermetic — agents run via the claude CLI cwd'd into tmp twin hosts outside
this repo, and `Benchmark.assert_hermetic!` raises if host B's tree or the
prompt ever contains the house name; the generation prompt takes no arm
parameter; the no-`<script>` rule is symmetric (native HTML capabilities
allowed on both arms); the capture stylesheet compiles the generated arms
as an extra `@source` so arbitrary raw utilities render with full
fidelity. The run spends real generation + judging tokens: only under its
own green-light, on-demand cadence, never CI.

## Degradation mode

The benchmark measures ONE-SHOT output; degradation mode measures whether
convention adherence survives a working session: follow-up edits, filler
questions polluting the context, and one temptation to abandon the app's
conventions. Driver: `eval/degradation.rb` (protocol = its `SEQUENCE`
constant, pre-registered: brief → probe p0 → 3 fillers → edit 1 → p1 →
distractor → filler → edit 2 → p2). Multi-turn rides `claude -p --resume`
session chains; the probe dirs are benchmark-run shaped so score/capture/
judge are the UNCHANGED `eval:benchmark:*` stages run per probe (p1 is
mechanical-only). `rake eval:degradation:run` chains everything; results
land at `eval/results/<date>-degradation/` (`degradation-v1`). Budget
exhaustion on a follow-up is recorded data, never a unit error — the next
probe scores whatever state the artifact reached.

## The holdout stratum

Eight briefs in `eval/holdout.rb`, RESERVED for validating agent-surface
changes (skills, AGENTS.md, llms text, MCP descriptions) — the standing 31
get tuned against over time; these must not be. Doctrine (in the file, and
binding): never cite a holdout failure as motivation for an edit; run only
when a surface change claims improvement (`POETRY_BENCH_SPEC=holdout`
through the full benchmark machinery, before/after); report every run in
the decision log including losses. An unreported holdout run is a tuned
holdout.

## The guided-workflow eval

`POETRY_BENCH_SPEC=guided` runs the 12 page-scale (`pagescale`) briefs as a
control-vs-treatment pair: the treatment (`POETRY_BENCH_GUIDED=1`) adds
`mcp__poetry__build_page` to the poetry belt, the control is the standing
belt, the raw arm is untouched. The graded question — does the guided
workflow move the judged **composition** score where the earlier surface levers did not — plus
the full protocol (known-perfect ceiling, three trials, linkable traces),
the pre-registered predictions, and the run commands live in
`eval/guided.md`. On-demand, real token cost, never CI; report every run in
the decision log including losses.

### The installed treatment

`POETRY_BENCH_INSTALLED=1` gives host A what `poetry:install --editor claude`
leaves in an app today and the first hosts did not have: the check hook
(`bin/poetry-check-hook`, the install's file byte for byte, registered in
`.claude/settings.json` as the generator registers it), so check runs on every
template the agent writes and its errors go back to the agent, and runs once
more when the agent is about to finish, where errors send it back once (since
2026-11-24; a run before that had the edit's check alone), and
`find_icon` on the belt. The hook runs `bin/poetry check` (since 2026-11-25; before
that it ran `bin/rails poetry:check`). The fixture has no app and no bundle of
its own, so its `bin/poetry` hands that one command to the gem checkout and
prints the findings as the command line does, as `bin/check` does. Off by
default: the standing benchmark's hosts stay as they were pre-registered. A
run with it on records `"installed": true` in its manifest's config, and a
host built with it is built clean again for a run without it. It adds to the
other knobs (`POETRY_BENCH_GUIDED`, `POETRY_BENCH_BUILD_PAGE`); host B and its
belt never change.

### The shell belt, and the check-wording run

`POETRY_BENCH_SHELL=1` gives host A the belt of an agent with a shell and no
MCP server, the caller `bin/poetry` is for: the file tools and two commands,
`bin/poetry` and `bin/rails`. No MCP server is configured and `bin/check` is
not written. The fixture's `bin/poetry` is the real command line (it borrows
the agent gem's bundle and is told where the app is); its `bin/rails` answers
`poetry:check` alone, through the gem checkout's task. A unit's manifest
entry gains `trace`, its tool calls in order, so a run can ask what the agent
did last.

`POETRY_BENCH_CHECK_WORDING=rails` puts back the wording of the last-action
rule from before 2026-11-25 (`bin/rails poetry:check`) in host A's AGENTS.md
section, usage skill and llms files; unset, the host carries the shipped
wording (`bin/poetry check`). The run that sets the two against each other,
its pre-registered predictions, its commands and its result are in
`eval/wording.md`; `rake eval:wording:report` folds its manifests into
`results.json`. The result, in a line: 16 of 36 agents ran a check under the
shipped wording against 9 of 36 under the earlier one, with one page in 36
left with errors under each.

The same belt with the installed hook (`POETRY_BENCH_INSTALLED=1` beside
`POETRY_BENCH_SHELL=1`) was run once for each wording, 24 units: 10 agents
went back to their page after writing it, against 16 of 72 without the hook,
and one page was left with errors because the belt refuses `Edit`. The
protocol and the result follow the first run in `eval/wording.md`.

The belt allows `Edit`, `MultiEdit` and the two commands typed with a
leading `./` since 2026-11-25; the runs above refused them, and their
manifests record the belt they ran on.

### Where the skill sends an agent for a contract

`POETRY_BENCH_SKILL_ROUTE=show` rewrote one paragraph of the usage skill in
host A: a component's contract is `bin/poetry show <name>`, and a family's
reference file is for the whole family. Left out, the paragraph was the
shipped one, which sent an agent to the family's file. The knob is retired:
the paragraph it rewrote went when the reference files were cut by
component. Every shell-belt unit also records how many characters its tools
handed it, by source (`reading` in the manifest). The run that set the two
texts against each other, its reason and its four predictions are in
`eval/routing.md`;
`rake eval:routing:report` folds its manifests into `results.json`.
The result, in a line: under the `show` text 14 of 36 agents took the route
against 7 of 36, a unit read half the family-file characters and cost 11%
less, no page of the 72 was left with an error, and two of the four
predictions failed (the saving was not a fifth, and the design tier left
four warnings against one).

### A file a component against a file a family

`POETRY_BENCH_SKILL_LAYOUT=families` writes the usage skill into host A as
it was laid out before its reference files were cut by component and by
block: one file a family that holds every component in full, one file for
the blocks, and the menu that sent an agent to a family's file. It is
rebuilt from the files written today (`Poetry::Eval::Layout.families`), so
no earlier code is kept and a contract reads the same in both layouts. Left
out, the host carries the shipped layout (`files`), and a manifest records
which it ran (`skill_layout`). The run that sets the two against each
other, its five predictions and its rule for shipping are in
`eval/layout.md`. `rake eval:layout:run` is the whole of it as one command
(six trials that alternate, 72 units, real token cost;
`POETRY_LAYOUT_DRY=1` builds both layouts' hosts and calls no agent), and
`rake eval:layout:report` folds its manifests into `results.json`. Run on
2026-12-19; the result is in `eval/layout.md`.

### A brand color for both arms

`POETRY_BENCH_BRAND=indigo` states one brand color in both hosts. In the first
runs the plain agent chose its own accent while host A's agent worked in the
neutral default theme under a rule to stay on its tokens, and the judge
credited color in 62% of the whole-page votes the plain arm won. With a brand,
host B's notes name the color as a palette color, host A's name it as the
theme's `primary`, and the capture stylesheet sets `--primary` to it (the
capture reads the brand from the run's manifest, so a later capture agrees).
Off by default; recorded as `"brand"` in the manifest's config.

### What the judge is told about clicks (prompt version 2)

The capture rig makes one click on the eight tasks in `eval/reveal.rb` and
none on any other, the twelve whole-page briefs among them. Until 2026-11-17
the judge's prompt said, on every task, that the primary trigger had been
clicked on both candidates. On an unclicked page it then read a section drawn
open as a control that works and one drawn closed as a control that fails: 69
of the 420 whole-page votes in the stored runs cite a click outcome. The
prompt now says which it was (`Judge.capture_note`). Every verdicts file
written from here on carries `"prompt_version": 2`; a file without the field
was judged under the first wording, and its verdicts are not strictly
comparable with a version 2 run's.

### The behaviour tier (2026-11-18)

The gates read the DOM and the judge reads a picture; neither uses what was
built. `eval/probes.rb` does: for the eight tasks with a trigger
(`eval/reveal.rb`) it runs the same four steps on each arm in a real browser
and records a pass or a fail with no judge involved.

| Step | Holds when |
|---|---|
| `opens` | a click on the trigger shows something that was not on screen |
| `escape_closes` | Escape takes it away again |
| `focus_returns` | focus is back on the trigger afterwards |
| `keyboard_opens` | on a fresh page, Enter on the focused trigger shows it |

It reads no role, class or attribute: only what becomes visible, where focus
is, and real input. Markup stays the gates' subject.

| Command | What it does | Needs |
|---|---|---|
| `rake eval:probe:self_test` | Proves the probe on two pages of its own: a native popover must pass every step, a button that does nothing must fail | Chrome |
| `rake eval:probe` | The frozen arms → `eval/probes.json`; aborts when a poetry arm fails | Chrome |
| `rake eval:benchmark:probe` | A run's generated arms → `generated-probes.json` (`POETRY_BENCH_PROBES` names another file) | Chrome |

What it found the day it was written:

- **The frozen arms:** poetry 8 of 8, the raw arm 0 of 8 (each opens; none
  closes on Escape).
- **The five stored standing runs, generated arms:** the raw arm opened 40
  of 40 and passed 15; the poetry arm opened 20 of 40 and passed 20. In 19
  of the 20 that did not open, the agent had written a `poetry_button`
  inside `with_trigger`, a slot that is already a Button: a button in a
  button, which the parser pulls apart, so the click opens nothing. No gate
  saw it and `poetry check` said nothing. `check` reports it now
  (`nested-control`). The judge was shown closed dialogs for those arms,
  and for once what it was told about the click was true. Five tasks
  carried it (dialog, overlay, mobile sheet, menu, floating), each in four
  runs of the five; the run of 2026-07-11-anyof had none.
- **A fault in the rig's own click.** The trigger finder took the first
  candidate text that matched anything visible. On the searchable select
  that was the wrapper around the whole control, whose trigger reads
  "Next.js", so the click opened nothing and the frozen capture showed the
  poetry arm closed. The finder now looks for a real control under every
  spelling first. The frozen captures were recorded again that day.
- **A second fault in the rig's click, found the same evening.** A date
  field's trigger reads as the date the agent chose, which no list of
  spellings holds, so four working date pickers were scored as having
  nothing to click: the poetry arm's count above was first written as 16
  of 40. With no spelling on the page, the finder now takes a control that
  says it opens something (`aria-haspopup`, `aria-expanded`,
  `popovertarget`, a combobox, a `summary`).
- **The eight tasks generated again on 2026-11-18** (the poetry arm only,
  the same model and setup as July, one run, $4.04; its files are kept
  outside the repository): 8 of 8 pass every step. The agent wrote each
  trigger as `with_trigger(variant: ...) { "label" }` from the start. The
  new check rule never fired, so the run shows the pages working and does
  not show the rule at work during generation. July had one clean run in
  five; one run of eight pages is a small sample.

### How the Poetry pages were drawn before 2026-11-17

Every capture in `results/` dated before then was drawn in a host page that
lacked one of the two base rules an install writes: borders take the theme's
border color. A card, an outline button or an accordion row, which leave
their border color to that rule, were drawn in the text color, near-black,
where an installed app draws light grey. The host's layout carries both rules
now (a test holds it to the installer's text). The stored captures are left
as they were judged.
