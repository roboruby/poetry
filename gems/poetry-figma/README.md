# poetry-figma

Poetry in Figma, both ways. **This is the S0 spike** of the plan in the Poetry
notes: it proves that Poetry's own components can be compiled into a real Figma
library (component sets with variant, text, instance-swap and slot properties,
bound to variables named after Poetry's tokens), applied by a plugin on any
Figma plan, and kept in step with the code without breaking a single instance.
It is not in the family's release yet.

## How it works

1. **The compiler** (Ruby) renders each component's variants through the app's
   real theme in headless Chrome. It reads every element's box and computed
   style, and asks Chrome's DevTools protocol which declaration set each value,
   so `background-color: var(--primary)` binds the `primary` variable and
   `gap: calc(var(--spacing) * 2)` binds `spacing/2`. Each binding is checked
   against the color or size Chrome drew before it is kept. The result is a
   **build plan**: deterministic JSON with a stable id and a hash on every object.
2. **The applier** (TypeScript, the Plugin API) reconciles a Figma file to the
   plan. It finds each object by its shared plugin data, skips it when the hash
   is unchanged, and updates it in place otherwise, so component keys and every
   instance in other files survive a sync. A component's own layers are kept
   and restyled too, never cleared and drawn again, so what a designer set on
   an instance (a title's color, a hidden layer, a slot's content) survives a
   change in Poetry. `send apply --force` updates every variant; `--fresh`
   builds them from nothing. A file holds one library and is marked with it
   (`vega·dark`): a plan for another library is refused there, and a file
   holding a library from before the mark takes one only with `--adopt`.
3. **The reader and the emitter** take a frame designed in Figma back to ERB. The reader
   (TypeScript, sent through the bridge) reads each Poetry instance as its component id, variant,
   text and swap properties and slot contents, never as the layers it draws; the emitter (Ruby)
   turns that into `poetry_*` helper calls by lookup in the plan's code hints, and frames into
   flex containers whose classes come from the spacing variables bound to them.
4. **The bridge** (`poetry-figma bridge`, the standard library on localhost)
   lets a command line or an agent drive the running plugin: status, apply,
   export, read, and `eval` (Plugin API code sent through the bridge, which is
   the agent-built route on a Starter plan). The same applier also ships as a
   bundle that runs through `eval`, which is the shape Figma's own `use_figma`
   takes on paid plans. The plugin can stay open in several files at once,
   each in its own tab, with Figma in the background: a send names the file
   by its library (`send --file vega·dark status`, or `POETRY_FIGMA_FILE`).

## Running the spike

```bash
# 1. Compile: render, read through Chrome, write tmp/spike/plan.json and Chrome's pictures
cd gems/poetry-ui && bundle exec ruby ../poetry-figma/script/spike/capture.rb

# 2. Build the plugin and start the bridge
cd ../poetry-figma && bundle exec rake plugin
exe/poetry-figma bridge --dir tmp/spike

# 3. In Figma desktop: Plugins > Development > Import plugin from manifest
#    (plugin/manifest.json), then run Poetry (development) in a design file.

# 4. Drive it
exe/poetry-figma send apply tmp/spike/plan.json          # or --code to send the applier as code
exe/poetry-figma send export tmp/spike/figma
exe/poetry-figma parity tmp/spike/chrome tmp/spike/figma

# 5. The round trip: a frame designed from the library, back to ERB, rendered
exe/poetry-figma send read-design Checkout tmp/roundtrip/snapshot.json
exe/poetry-figma erb tmp/roundtrip/snapshot.json tmp/spike/plan.json > tmp/roundtrip/checkout.html.erb
cd ../poetry-ui && bundle exec ruby ../poetry-figma/script/spike/render_erb.rb \
  ../poetry-figma/tmp/roundtrip/checkout.html.erb ../poetry-figma/tmp/roundtrip/rendered.png
```

## Tokens, both ways

Every variable the applier writes keeps its **base**, the value Poetry last
wrote, in shared plugin data. A designer's edit to a variable is never
overwritten by an unchanged plan: it waits in the file to be pulled. When the
code and the file both changed a token since the base, the applier keeps the
file's value and reports the conflict (`--force` takes the plan's).

```bash
# The file's token edits, merged onto the host's design-overrides.css, as a
# token file in Poetry's own format; the report says what the AA gate will drop
exe/poetry-figma send pull-tokens tmp/figma-tokens.json --host path/to/app

# In the app: Poetry's importer, WCAG AA gate and all, writes design-overrides.css
bin/rails "poetry:figma:import[tmp/figma-tokens.json]"

# Back to Figma: capture through the app's overrides and apply; the variables
# the designer changed now match the code and become the new base
cd gems/poetry-ui && bundle exec ruby ../poetry-figma/script/library/capture.rb \
  --overrides path/to/app/app/assets/tailwind/poetry/design-overrides.css --out ../poetry-figma/tmp/app
```

The pull hands the importer the whole override set, because the import
rewrites `design-overrides.css` from what it is given: the host's current
overrides in both modes, with the file's edits on top. Tokens Poetry derives
from another (the radius and spacing steps, the status colors' strong
companions) are reported with the token to change instead, and variables a
designer adds to Poetry's collections are reported, never imported.

## Screens

A page of the app comes into Figma as a frame of the library's instances on
the file's Screens page (Starter has no team libraries, so screens live in
the library's own file). `Poetry::Figma::ScreenCompiler` compiles the page:
its own markup becomes auto-layout frames, and every Poetry component in it
becomes an instance carrying the page's content through its properties, the
parts found by the plan's code hints. A text part sets its TEXT property; a
slot part's content is compiled into the instance's slot, keeping the
part's layout; a part the page leaves out is hidden, an empty slot emptied;
a swappable icon takes the page's; where the page restyles the component
(its own classes on it), the instance overrides its root's fill, border and
shadow and its texts' colors. A component stays as layers, with the reason
in the report, when its content outgrows its properties, or when, outside
them, the page draws something its main does not (a table's rows, an
avatar's initials, a chart's line), since an instance would show the main's.

```bash
# A Poetry block stands in for a page of the app, read through Chrome at a breakpoint
cd gems/poetry-ui && bundle exec ruby ../poetry-figma/script/screens/capture.rb pricing --width 1440
cd ../poetry-figma && exe/poetry-figma send apply tmp/screens/pricing-1440/plan.json --code
exe/poetry-figma send export-screens tmp/screens/figma
```

### Screens back to views

A screen a designer edits comes back as a view: the reader takes it as a
snapshot (instances as their component, variant, texts, swaps and slots;
frames as layout and surface; hidden layers marked), and the ERB emitter
writes `poetry_*` calls for the instances and Tailwind markup for the rest:
grids, fills, borders, radii and shadows as classes, spacers as margins, a
capped centered column as `mx-auto w-full max-w-5xl`, a restyled instance's
root and text color as its `class:`, the accordion items the design shows
open as `open:`, and a slot the design grows (a pricing card's body) as its
part's class option (`content_class: "grow"`).

### Pages of a running app

`script/screens/capture_page.rb` takes a page of a host app, not a Poetry
block: it runs inside the host (`bin/rails runner`), visits the path, signs
a user in through Warden's test mode when the page needs one, and compiles
the page against the library plan for the page's mode (a dark page against
the dark library). The host's bundle needs `cuprite`, and its stylesheet
must be built: a page whose stylesheet defines no Poetry tokens is refused.

```bash
cd path/to/app && bin/rails tailwindcss:build
bin/rails runner path/to/poetry-figma/script/screens/capture_page.rb /chats/23 --name loans_chat \
  [--user someone@example.com] [--width 1440] [--library plan.json]
cd path/to/poetry-figma && exe/poetry-figma send apply tmp/screens/loans_chat-1440/plan.json --code
```

A screen's plan uses the library's variables and text styles and never
rewrites them: it adds only what the file lacks. A scrolled container shows
the window Chrome shows (a transcript at its latest message), and
`report.json` lists the components kept as layers and why.

`--user` takes an id or an email and signs in the way the host's tests do:
Warden's test mode in a Devise app, or a session row and its signed
`session_id` cookie in an app on Rails' authentication generator. The page is
shown in the light scheme whatever the machine prefers (`--scheme dark` for
the other). A host with its own design gets its own library file:
`script/library/capture.rb --overrides <its design-overrides.css> --name <host>`
names the file (`robosite·light`) apart from the theme's.

A screen's closed panels reach Figma too: the capture reads each closed
`*-content` part open, then closes it again, and it becomes a hidden layer.
A designer opens an item by showing its layer, and every item's content
comes back in the view, closed or not.

```bash
exe/poetry-figma send read-design "Pricing · 1440" tmp/pricing.json
exe/poetry-figma erb tmp/pricing.json tmp/library/plan.json > app/views/pricing/show.html.erb
```

## Review in the plugin

The plugin's window is the designer's Review panel. **Check for changes**
lists what changed in the file since Poetry last built it, in the designer's
words: token edits, the text pairs a color edit makes fail WCAG AA (Poetry's
own contrast ledger, carried in the plan), each edited variant's changes
("padding left and right 16 → 20", "added a layer"), and variables added to
Poetry's collections. **Send to developer** hands the review to a running
bridge, which saves it as `figma-review-<time>.json`; **Copy review** puts the
same file on the clipboard when there is no bridge. The developer turns it
into the token file, overrides and change requests without Figma open:

```bash
exe/poetry-figma review tmp/figma-review-20261129-212045.json --host path/to/app --plan tmp/library/plan.json
exe/poetry-figma send review [out.json]   # the same review, through the bridge (refreshes the panel too)
```

A variant's fingerprint sees a value bound to a variable as its binding, so a
token edit is never mistaken for an edit to every component using it.

## Component edits, back to code

The capture records, for every value of every node, the theme rule that set
it (`sources.json`, beside the plan). The applier tags each node with its path
in the plan's tree and fingerprints each variant it builds. A variant a
designer edits no longer matches its fingerprint: an unchanged plan leaves it
alone, and a changed plan rebuilds it only when the code now draws what the
designer did; otherwise the file's version is kept and reported.

```bash
# The edited variants, compared with the plan they were built from
exe/poetry-figma send pull-components tmp/edits --plan tmp/library/plan.json
```

The pull writes proposals for review, never into the app:

- `figma-overrides.css`: each changed value as a rule on the theme's `cn-*`
  class that set it, written as the token it matches (a spacing or radius
  step, a color token, or the variable the designer bound). An edit to one
  variant is scoped to that variant's classes; the same edit on every
  variant using the rule overrides the rule itself. The file goes to
  `app/assets/tailwind/figma-overrides.css`, imported after the theme.
- `overrides.yml`: a declaration per rule for `overrides:` in
  `config/poetry_components.yml`, which `bin/rails poetry:design:overrides`
  audits.
- `change-requests.md`: what the theme cannot carry (a layer added, removed,
  hidden or moved, a text rewritten, a nested component swapped, a value set
  by the component's own classes), with the route: copy the component into
  the app with `bin/rails generate poetry:add`, or send the request to Poetry.

## Gates

`bundle exec rake` runs the tests and RuboCop; `bundle exec rake plugin:test`
typechecks and tests the plugin.
