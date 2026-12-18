# shared_element - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## shared_element (`poetry_shared_element`)

An element a Turbo visit morphs from one page to the next, like a card into its detail page.

Class: Poetry::Motion::SharedElement::Component - BEM block `poetry-motion-shared_element`.
Content block REQUIRED (the element both pages share) - a blockless call raises.
- `as:` (symbol) - default "div" - The element it renders as.
- `name:` (string) - required - The view-transition name both pages give the element.
- PART `shared-element` - The element the visit morphs between pages; carries view-transition-name
- RULE: Use one name per element per page: two elements with the same name on one page cancel the transition. Build names from the record, such as product-42.
- RULE: Shared elements need <meta name="view-transition" content="same-origin"> in the layout; without it the visit swaps the page with no morph.
