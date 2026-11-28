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
   instance in other files survive a sync.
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
   takes on paid plans.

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

## Gates

`bundle exec rake` runs the tests and RuboCop; `bundle exec rake plugin:test`
typechecks and tests the plugin.
