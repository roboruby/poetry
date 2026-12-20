# poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/motion/<name>.md`.

- animated_list (`poetry_animated_list`): A list whose Turbo Stream changes animate: new items fade in, removed ones fade out, the rest slide into place. [requires: a content block]
- background (`poetry_background`): A decorative background in CSS alone: a grid or dot pattern, with aurora, meteors, a retro grid or ripples.
- confetti (`poetry_confetti`): A burst of confetti over the page from a click, or once when a success message renders.
- dock (`poetry_dock`): A row of links or buttons that swell toward the pointer, the nearest most, like a launcher. [requires: a content block]
- draggable (`poetry_draggable`): Content you can pick up and move, springing home on release or staying where it lands. [requires: a content block]
- globe (`poetry_globe`): A dotted, slowly turning globe with markers at the places you give it.
- layout_group (`poetry_layout_group`): Elements that share a data-layout-id move as one thing between places, like an active-tab indicator. [requires: a content block]
- magnetic (`poetry_magnetic`): A wrapper that pulls its control a few pixels toward the pointer and springs it home. [requires: a content block]
- marquee (`poetry_marquee`): Items that scroll in a loop, logos or testimonials, with a pause control; the loop is CSS. [requires: a content block]
- number_ticker (`poetry_number_ticker`): A number that counts up to its server-rendered value when it comes into view. [requires: `value:`]
- parallax (`poetry_parallax`): Content that drifts at its own pace as it scrolls through the viewport. [requires: a content block]
- particles (`poetry_particles`): A field of slow-drifting dots behind the content, optionally linked by faint lines.
- scramble (`poetry_scramble`): Text that decodes from random glyphs into itself when it comes into view. [requires: `text:`]
- scroll_progress (`poetry_scroll_progress`): A thin bar that fills as the reader scrolls the page or one long element.
- shared_element (`poetry_shared_element`): An element a Turbo visit morphs from one page to the next, like a card into its detail page. [requires: `name:`; a content block]
- spotlight_card (`poetry_spotlight_card`): A surface with a soft glow that follows the pointer across it. [requires: a content block]
- swipe_cards (`poetry_swipe_cards`): A stack of cards to swipe left or right, one decision each, with keyboard and button paths. [requires: `label:`; `with_actions`]
- text_reveal (`poetry_text_reveal`): A short passage whose words brighten one after another as it scrolls into view. [requires: `text:`]
- tilt_card (`poetry_tilt_card`): A surface that leans toward a fine pointer and springs back flat. [requires: a content block]
- typewriter (`poetry_typewriter`): A line typed out a character at a time when it comes into view. [requires: `text:`]
- word_rotate (`poetry_word_rotate`): A word that turns over into the next in place, then settles on the first. [requires: `words:`]
