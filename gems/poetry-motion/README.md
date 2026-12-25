# poetry-motion

Poetry's motion tier: opt-in animated effects for Rails, built on Poetry
behaviors.

Documentation: https://poetryui.com/libraries/motion, and a page for each
effect, such as https://poetryui.com/motion/confetti.

```erb
<%= poetry_number_ticker(value: @orders.count) %>
<%= poetry_text_reveal("Every word arrives in order.", tag: :h2) %>
```

Twenty-one effects: layout (animated list, layout group, shared element),
pointer (spotlight card, magnetic, dock, tilt card), text (typewriter,
scramble, word rotate, text reveal), scroll (scroll progress, parallax),
canvas (particles, confetti, globe), drag (draggable, swipe cards), plus the
marquee, the number ticker and the background.

The server renders every effect's finished state, so a page reads right
before any JavaScript runs, in print, and with reduced motion. Motion is
enhancement on top.

- **The engine loads on demand.** The framework-free `motion` API (MIT) is
  vendored as one file of about 28 KB gzipped and pinned without preload. A
  page with no motion element never fetches it; the first behavior that
  needs it calls `loadEngine()`. Confetti and the globe load their own small
  canvas kernels the same way, canvas-confetti (ISC) and cobe (MIT). The
  effect controllers themselves register eagerly, about 6 KB gzipped
  together, so a press on an effect in the first moments after paint
  reaches a live controller.
- **One motion policy.** `@poetry/motion/policy` decides reduced motion
  once (the user's setting, or `data-motion="reduce"` or `"full"` on
  `<html>`), reads the motion tokens, returns animated elements to their
  server-rendered finished state before Turbo caches a page, and keeps layout
  animation out of the way of a Turbo visit transition.
- **Tokens in the theme.** `--motion-duration-*`, `--motion-ease-*` and
  `--motion-spring-*`, overridden like any other token.

CSS keeps doing what CSS does: presence, hover and focus transitions and
keyframe loops stay in poetry-core and plain CSS. This gem is for springs,
scroll-linked values, pointer input, drag and layout animation.

## Install

```ruby
gem "poetry-motion"
```

```sh
bin/rails g poetry:install --motion
```

The installer copies the tokens stylesheet into `app/assets/tailwind/poetry/`,
imports it, and registers the motion controllers in
`app/javascript/controllers/index.js`.

## Development

```sh
bundle exec rake   # Ruby tests, RuboCop, then npm test
npm run vendor:motion   # rebuild the engine after a motion bump
```

The JS suite drift-gates the committed engine, holds it to 30 KB gzipped,
and proves nothing imports it statically.

## License

Available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
The vendored motion engine (MIT) and the canvas kernels, canvas-confetti
(ISC) and cobe (MIT), keep their own licenses; see `THIRD_PARTY_NOTICES.md`.
