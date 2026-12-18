# A file a component against a file a family

A run that compares two layouts of the usage skill's reference files. The
protocol and the predictions below were written on 2026-12-18, before any
agent ran.

## Why

The usage skill held each family of components in one file. Read from the
169 runs kept from the three evaluations of 2026-11-25 (`eval/wording.md`,
`eval/routing.md`), every one an agent with a shell and no MCP server
building one of 12 pages on claude-sonnet-5:

| | Characters |
|---|---|
| Reference files an agent reads, a run | 135,000 to 145,000 |
| The sections of the 8 components its page uses | 16,000 (28,000 at the ninetieth percentile) |
| The whole files of the 4 families those come from | 179,000 |
| One component's section | 2,200 at the median, 16,400 the largest |

- 67 of the 169 runs read a family's file by line range at least once, and
  108 searched the skill's files for a heading: agents were already trying
  to read one component.
- `references/blocks.md` (58,000 characters) was opened in 135 runs, and
  whole in all but 3 of its 136 reads.
- With the skill naming `bin/poetry show` for one component, 14 of 36 ran
  it (`eval/routing.md`). An agent opens files. That text was not shipped.

So the files are cut to the unit an agent reads. A family's file
(`references/forms.md`) is an index, one line a component; a component's
contract is a file of its own (`references/forms/button.md`), under the
words that opened its family's file; `references/blocks.md` lists the
blocks and a block's source is a file (`references/blocks/pricing.md`).
`SKILL.md` gives the path rule and every name. That is 155 files where
there were 14, and this run asks whether an agent reads less for it and
leaves pages as sound.

## What is compared

The layout of `.claude/skills/poetry/` in the fixture host
(`POETRY_BENCH_SKILL_LAYOUT`). Everything else an agent is given is the
same in both arms.

- **`families`**, the layout shipped before the cut: one file a family
  that holds every one of its components in full, one for the blocks with
  every source, and the menu that says to load the reference for the
  family you are composing in.
- **`files`**, the layout written today: the menu with the path rule, an
  index a family, a file a component and a file a block.

The fixture's host holds poetry-ui's own families and no chart, motion or
island gem, so its usage skill is 11 files under `families` (393,000
characters, the largest 119,000) and 117 under `files` (426,000
characters, the largest 16,600).

No earlier code is kept for the first arm. `Poetry::Eval::Layout.families`
rebuilds it from the files written today: each family's file is its
members' sections put back under the family's opening words, the blocks'
file is every block's file put back under its paragraph, and the menu
takes back the three passages that differ (`Layout::MENU`). A contract
reads the same in both arms, word for word. On the day this was written
the rebuilt files matched the 14 shipped before the cut byte for byte. A
text that has moved on stops the build of that arm (`Layout::Error`), so
the layout written today is never measured against itself.

## The run

- The 12 page-scale briefs (`POETRY_BENCH_SPEC=pagescale`), the Poetry host
  only, three trials of each layout: 72 units, about $65.
- The same agent as the last run (`eval/routing.md`): the shell belt
  (`POETRY_BENCH_SHELL=1`), so a shell and no MCP server, with what an
  install leaves, the check hook (`POETRY_BENCH_INSTALLED=1`). The belt
  allows `Edit`. claude-sonnet-5, no judge.
- The trials alternate: `families-1`, `files-1`, `families-2`, and so on.
- A layout's hosts are built under a folder whose name says nothing of the
  layout (`Layout::HOSTS`): the folder is the agent's working directory.

A unit records its cost, its turns, its ordered tool calls, and how many
characters its tools handed it, by source. The characters of reference
files are counted the same way in both arms: the text every `Read` of a
file under `.claude/skills/poetry/references/` handed back, a slice
counted as the slice. `rake eval:layout:report` (`POETRY_LAYOUT_RUN`) folds
the six manifests and what the check finds in each page into
`results.json`.

## Predictions

Each over a layout's 36 runs:

1. A run reads at most half the characters of reference files.
2. A run costs at least 10% less.
3. Pages left with an error: at most the old layout's count plus 2.
4. Warnings left, the check's and the design check's together: at most
   1.25 times the old layout's, plus 2.
5. Turns: the median is at most 3 above the old layout's.

How each is computed (`Poetry::Eval::Layout.result`): 1 and 2 on the mean
of a layout's runs, the new layout's against the old one's; 3 on the count
of pages in which the check finds an error; 4 on the warnings summed over a
layout's pages; 5 on the median of a layout's runs. A run that errored
(no result from the agent) is counted and left out of the means.

For scale: under the layout shipped before the cut, the 36 pages of the
routing run's `family` arm were left with no error, no warning from the
check and 1 from the design tier; a run cost $0.89, took 25 turns at the
median and read 135,000 characters of reference files.

## The rule for shipping

Ship if 3, 4 and 5 hold and a run does not cost more. If 1 fails, agents
read as much as before and the layout changed nothing worth 155 files.

"Does not cost more" is the mean cost of a run under the new layout at most
the mean under the old one. `results.json` carries the rule's answer as
`ship`.

## What this run cannot show

An agent with the MCP server, how good a page is beyond what the check
finds, another model.

And of this harness:

- **The command line is the same in both arms.** `bin/poetry guide poetry
  --file references/forms.md` prints today's index in the `families` arm
  too, since the fixture's `bin/poetry` is the real one. The report counts
  the units that ran `bin/poetry guide`, so a leak would be seen.
- **Searches are not counted as reading.** What a `Grep` or a `Glob` over
  the skill's folder hands back is in a unit's total and not in its
  reference characters. The report gives both, and how many units
  searched.
- **A difference in pages left with an error.** They are rare: none in
  the 72 pages of the routing run. Prediction 3 can only catch a large
  change for the worse.

## Commands

    # the whole run: six trials, alternating, then the report
    POETRY_LAYOUT_RUN=2026-12-18-layout POETRY_BENCH_HOSTS=<a folder to keep> \
      bundle exec rake eval:layout:run

    # the same with no agent called: both layouts' hosts built, nothing spent
    POETRY_LAYOUT_DRY=1 POETRY_LAYOUT_RUN=2026-12-18-layout POETRY_BENCH_HOSTS=<a folder to keep> \
      bundle exec rake eval:layout:run

    # the result again, from the six manifests and the pages
    POETRY_LAYOUT_RUN=2026-12-18-layout bundle exec rake eval:layout:report

A trial is a process of its own (`rake eval:benchmark:generate` with the
trial's knobs in its environment), started by the one command. The run is
resumable: a unit already recorded is not bought again, so the same
command picks up a run that stopped. It stops itself before a trial
when the spend so far and one more trial ($14) could pass $90
(`POETRY_LAYOUT_CAP`), and after a trial in which a unit errored.
`POETRY_LAYOUT_TRIALS=files-1 POETRY_BENCH_TASKS=login` is one unit, to
prove a run before buying it.

The manifests, the pages and `results.json` land in
`eval/results/<POETRY_LAYOUT_RUN>/`, a folder a trial. The hosts, and each
unit's whole transcript beside its host, stay under `POETRY_BENCH_HOSTS`.

Real token cost: about $65 for the 72 units (the routing run's 72 cost
$60.77, in 72 minutes), approved before the run. The harness calls the
`claude` command line and holds no key of its own, so the run is paid by
whatever that command is signed in with on the machine that starts it.
Never in CI.
