# Where the skill sends an agent for a contract

A run that compares two forms of one paragraph of the usage skill. The
protocol and the predictions below were written before any agent ran.

## Why

The two runs in `eval/wording.md` left 97 transcripts of an agent with a
shell and no MCP server building one page. Read afterwards:

| What an agent's tools handed it, a unit | Characters |
|---|---|
| Everything | 175,000 |
| The usage skill's family reference files | 145,000 |
| Everything `bin/poetry` printed | 1,600 |
| The contracts of the 9 components its page used, through `bin/poetry show` | 7,100 |

- `references/blocks.md` (58,000 characters) was read whole in 86 of the 97
  units and `references/data.md` (50,000) in 73. `references/forms.md`
  (111,000) was opened in 58.
- `bin/poetry show` was run in 6 units, `bin/poetry start` in 22.
- Units that read less than the median of family files cost $0.67 on
  average; the others cost $1.05. The correlation between the characters of
  family files read and a unit's cost is 0.71.

The skill tells an agent to load the reference for the family it is
composing in, and agents do. That correlation is not a cause: a harder
brief needs more families. This run asks whether the paragraph is the
cause.

## What is compared

One paragraph of `.claude/skills/poetry/SKILL.md`, under "Find your
component". Everything else an agent is given is the same in both arms.

- **`family`**, the shipped text: load the reference for the family you are
  composing in.
- **`show`**: one component's contract is `bin/poetry show <name>`, several
  names in one call; a block's source is `bin/poetry show <name> --block`;
  `bin/poetry search <words>` when the name is not known; a family's file
  holds every component of the family and is for the whole family, or for
  an app with no `bin/poetry` and no MCP server.

Both texts were in `Poetry::Eval::Benchmark::ROUTES` for the run; the `show`
text is kept at the end of this file. The shipped skill is not changed by
this run.

## The run

- The 12 page-scale briefs (`POETRY_BENCH_SPEC=pagescale`), the Poetry host
  only, three trials of each text: 72 units.
- The shell belt (`POETRY_BENCH_SHELL=1`) with what an install leaves, the
  check hook (`POETRY_BENCH_INSTALLED=1`). The belt allows `Edit` and
  `MultiEdit` and the two commands typed with a leading `./`, which the
  earlier runs refused.
- `POETRY_BENCH_SKILL_ROUTE=family` or `show`. The trials alternate:
  `family-1`, `show-1`, `family-2`, and so on.
- claude-sonnet-5, no judge.
- The command line is the one at `6a43335a`: `bin/poetry search`, and a
  `show` that takes several names.

A unit records its cost, its turns, its ordered tool calls, and how many
characters its tools handed it, by source. `rake eval:routing:report`
(`POETRY_ROUTING_RUN`) folds the six manifests and what the check finds in
each page into `results.json`.

## Predictions

Each is over a text's 36 units pooled.

- **R1. A unit costs a fifth less.** The mean cost of a `show` unit is at
  most 80% of a `family` unit's.
- **R2. Half the family files.** A `show` unit reads at most half the
  characters of family reference files a `family` unit reads.
- **R3. No more pages with an error.** The pages left with an error under
  `show` number at most the `family` count plus 2.
- **R4. No more warnings left.** The warnings left under `show` (the
  check's and the design tier's together) number at most 1.25 times the
  `family` count, plus 2.

For scale: under the shipped text the 48 pages of the two earlier runs were
left with 1 page with an error, 10 warnings on 5 pages, and no design-tier
warning.

The `show` text is worth shipping if R1, R3 and R4 hold. If R1 fails there
is no saving to ship it for. If R3 or R4 fails, the family files are doing
work that `show` does not, and the next question is which lines of them.

## When the run stops early

Added after the run's one-unit smoke and before any trial. That unit
(`show-1`, the login brief) loaded the skill with the `show` text, read
128,000 characters of family files and never ran `bin/poetry show`. One
unit decides nothing, and it is reason to say in advance when more units
would not either.

After the first trial of each text (24 units): the run stops there if fewer
than 3 of the 12 `show` units ran `bin/poetry show` or `bin/poetry search`,
and the `show` units read more than 80% of the characters of family files
the `family` units read. In that case the two texts did not change what an
agent does, the four predictions are reported on 12 units a side, and the
remaining 48 units are not bought to confirm it.

## What this run cannot show

- **An agent with the MCP server.** It has `describe_component` already;
  whether it also reads family files whole was not measured.
- **How good a page is.** There is no judge. A page is scored on what the
  check finds in it: errors, warnings, the design tier's warnings.
- **Another model**, or a brief outside these twelve.
- **A difference in pages left with an error.** They are too rare (1 in 48)
  for 36 units a side to separate the texts. R3 can only catch a large
  change for the worse.

## Beside the comparison

The `family` arm is the shipped text on a belt that now allows `Edit`. Set
against the 48 earlier units under the same wording it shows what the belt
change did, with nothing held equal between them. It is reported, and it is
not a result.

## The result (2026-11-25)

72 units, none errored. `eval/results/2026-11-25-routing/` holds the six
manifests, the pages and `results.json`.

| A unit, on average | `family` (shipped) | `show` |
|---|---|---|
| Units | 36 | 36 |
| Cost | $0.892 | $0.796 |
| Turns (median) | 25 | 27 |
| Characters of family files read | 134,744 | 65,732 |
| Characters from the command line | 5,661 | 16,791 |
| Characters from every tool | 171,432 | 120,206 |
| Units that ran `show` or `search` | 7 | 14 |
| Units that opened no family file | 4 | 11 |
| Pages left with an error | 0 | 0 |
| Warnings the check left | 0 | 0 |
| Warnings the design tier left | 1 | 4 |

- **R1 failed.** A `show` unit cost 10.7% less, not a fifth. Set brief
  against brief, the difference is $0.095 a unit with a standard error of
  $0.029, and `show` was the cheaper on 9 of the 12 briefs. Taken as two
  piles of 36 the costs overlap widely (a permutation test gives p = 0.23):
  the briefs differ from each other far more than the texts do.
- **R2 held.** A `show` unit read 49% of the family-file characters a
  `family` unit read.
- **R3 held.** No page was left with an error under either text: 72 pages,
  none.
- **R4 failed.** Four warnings were left under `show` against one under
  `family`, where the prediction allowed three. All five are the design
  tier's: three rows of identical cards (one under `family`, two under
  `show`) and two heading levels skipped (both under `show`). Two of the
  four were in units that ran neither `show` nor `search`.

By the rule written before the run, the `show` text is not worth shipping
as it stands: R1 and R4 failed.

What the run shows:

- **The paragraph moves some agents and not most.** 14 of 36 took the route
  against 7 of 36 under the shipped text. Those 14 read 19,000 characters of
  family files (9 opened none) and cost $0.72 a unit. The 22 that did not
  take it read 95,000 and cost $0.85.
- **Where the route is taken it is cheaper, and the pages check as clean.**
  The saving over the whole arm is small because 22 of 36 read the family
  files as before.
- **Agents that ask for a contract want its rules.** 40 of the 82 `show`
  calls under the `show` text asked for `--detail full`, and 32 of the 82
  named several components in one call.
- **The design guidance was read less under `show`**: the design skill's
  composition reference in 12 of 36 units against 18. Five warnings in 72
  pages are too few to say that is why the design tier found more.

The early stop was asked after the first trial of each text: 2 of the 12
`show` units had run `show` or `search`, and they had read 61% of what the
`family` units read. The second number was under the line, so the run went
on.

### Beside the comparison

The `family` arm is the shipped text with the hook, on the belt that now
allows `Edit`: what the run with the hook in `eval/wording.md` asked to be
run again. No page of its 36 was left with an error. 13 units edited their
page (32 edits) and 3 calls were refused, where the earlier belt refused
every `Edit` and every command typed with a leading `./`. Across the two
arms 72 commands were typed that way, and 8 calls of any kind were
refused. Nothing is held equal between this arm and the earlier runs, so
it is a reading and not a result.

### What it cost

$60.77 for the 72 units, the smoke unit among them, against $65 expected.

### Not built, and suggested by the run

- **A default `show` that carries the rules.** Half the calls went back for
  them.
- **A reference file for each component.** Most agents read files and do
  not run commands. A file that holds one component would let that habit
  fetch one component.

## Retired

The `POETRY_BENCH_SKILL_ROUTE` knob left the fixture when the paragraph it
rewrote did: the usage skill's reference files are cut by component now,
so the shipped paragraph gives a path for one component and there is no
family route to set a command against. The comparison that followed is in
`eval/layout.md`. This file, `eval/routing.rb` and the run's results stay
as the record. The paragraph the `show` arm read:

> One component's contract: `bin/poetry show <name>` - what a call
> needs, on one screen. Several names go in one call (`bin/poetry show
> badge stat data_table`), and `--detail full` adds a component's RULE
> lines and wiring. A block's source: `bin/poetry show <name> --block`.
> Not sure what it is called: `bin/poetry search <words>`. With the
> poetry MCP server, `describe_component` gives the same. Each
> family's file below holds EVERY component of the family in full and
> runs to tens of thousands of characters: open one when the whole
> family is the subject, or when the app has neither `bin/poetry` nor
> the MCP server:
