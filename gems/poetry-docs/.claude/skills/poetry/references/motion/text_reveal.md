# text_reveal - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## text_reveal (`poetry_text_reveal`)

A short passage whose words brighten one after another as it scrolls into view.

Class: Poetry::Motion::TextReveal::Component - BEM block `poetry-motion-text_reveal`.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `tag:` (symbol) - one of p|h1|h2|h3|h4|blockquote|div, default "p" - The element the passage renders as.
- `text:` (string) - required - The passage, plain text.
- PART `text-reveal` - The passage; --reveal-progress (0 to 1) brightens its words | vars: --reveal-progress (how far the reveal has come, 1 when finished); --reveal-count (how many words the passage has)
- PART `text-reveal-word` - One word, aria-hidden; its opacity follows the progress | vars: --word-index (the word's position)
- WIRING root: `poetry--motion--text-reveal` (if animate) registers
- BEHAVIOR scroll_value (activated by its JS) - Progress from 0 to 1 tied to scrolling; the finished state under reduced motion.
- RULE: Text reveal is for a short passage of plain text (a statement, a quote), never body copy, links or form labels: the words are rebuilt as spans.
- RULE: Words not yet revealed are dimmed below text contrast on purpose; readers get the whole passage from its hidden copy, and nothing the page needs may live only in a reveal.
