# poetry navigation components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/navigation/<name>.md`.

- breadcrumb (`poetry_breadcrumb`): Shows the path to the current page as a trail of links. [requires: `with_item`]
- navigation_menu (`poetry_navigation_menu`): A site-navigation bar with links and optional dropdown panels. [requires: `label:`]
- pagination (`poetry_pagination`): Navigation for moving between pages of content. [requires: `current:`; `total:`]
- sidebar (`poetry_sidebar`): A collapsible app-shell navigation column. [requires: `with_nav`]
- tabs (`poetry_tabs`): A tablist of triggers that switch between content panels. [requires: `with_tab`]
