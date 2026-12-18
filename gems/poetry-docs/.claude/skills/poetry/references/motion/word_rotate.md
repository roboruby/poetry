# word_rotate - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## word_rotate (`poetry_word_rotate`)

A word that turns over into the next in place, then settles on the first.

Class: Poetry::Motion::WordRotate::Component - BEM block `poetry-motion-word_rotate`.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `direction:` (symbol) - one of up|down, default "up" - Which way the next word travels: up, rising from below, or down, dropping in from above while the last one drops out below.
- `interval:` (integer) - default 2500 - Milliseconds each word shows.
- `rounds:` (integer) - default 1 - How many times it goes through the words; 0 keeps going.
- `words:` (list) - required - The words, the first one first.
- PART `word-rotate` - The cell the words share, sized to the longest | states: data-direction=up|down (always - the way the next word travels)
- PART `word-rotate-word` - One word; the active one shows | states: data-active (the word showing); data-ending-style (the word leaving, from its turn until its transition ends)
- WIRING root: `poetry--motion--word-rotate` (if animate) registers; values interval, rounds
- WIRING word: `poetry--motion--word-rotate` (if animate) targets word
- RULE: The first word is the one that counts: it is what renders, what a screen reader hears and where the rotation stops. Order the words so the sentence reads right with only it.
- RULE: Keep rounds: small. A rotation that runs past five seconds is auto-updating content and needs a way to stop it (WCAG 2.2.2); rounds: 0 never stops.
