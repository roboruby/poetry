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

Both texts are in `Poetry::Eval::Benchmark::ROUTES`. The shipped skill is
not changed by this run.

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
