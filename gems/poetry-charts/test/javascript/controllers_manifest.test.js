import { describe, expect, it } from "vitest"
import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"

import ChartTooltipController from "../../app/javascript/poetry/charts/tooltip_controller.js"
import ChartAdapterController from "../../app/javascript/poetry/charts/adapter_controller.js"
import ChartMotionController from "../../app/javascript/poetry/charts/motion_controller.js"
import ChartLiveController from "../../app/javascript/poetry/charts/live_controller.js"
import ChartWindowController from "../../app/javascript/poetry/charts/window_controller.js"
import ChartFitController from "../../app/javascript/poetry/charts/fit_controller.js"
import { mergedDocs, withDocs } from "./support/controller_docs.js"

// The controllers manifest, self-drift-gating (the poetry-core
// pattern, charts-sized): the JS surface (targets / values / public
// methods) is introspected from the LIVE controller classes and committed;
// the Ruby action-contract test validates every rendered data-action /
// target token against this file. Regenerate with `npm run manifest`.

const ROOT = path.dirname(path.dirname(path.dirname(fileURLToPath(import.meta.url))))
const MANIFEST_PATH = path.join(ROOT, "config", "controllers_manifest.json")

const CONTROLLERS = {
  "poetry--charts--tooltip": ChartTooltipController,
  "poetry--charts--adapter": ChartAdapterController,
  "poetry--charts--motion": ChartMotionController,
  "poetry--charts--live": ChartLiveController,
  "poetry--charts--window": ChartWindowController,
  "poetry--charts--fit": ChartFitController,
}

function publicMethods(klass) {
  return Object.getOwnPropertyNames(klass.prototype)
    .filter((name) => name !== "constructor" && !name.startsWith("#"))
    .sort()
}

// poetry-core's manifest shape: values serialize as {name: {type, default}}
// objects, not bare name arrays - Ruby's use_stimulus declaration
// validation and the registry both call .keys on the values map.
const serializeValues = (values = {}) =>
  Object.fromEntries(Object.entries(values).map(([name, definition]) => {
    const expanded = typeof definition === "function" ? { type: definition } : definition
    return [name, {
      type: expanded.type.name,
      ...(Object.hasOwn(expanded, "default") ? { default: expanded.default } : {})
    }]
  }))

// The prose rides along from each controller's file (poetry--charts--tooltip
// is tooltip_controller.js).
const fileFor = (identifier) =>
  path.join(ROOT, "app/javascript/poetry/charts", `${identifier.replace("poetry--charts--", "").replace(/-/g, "_")}_controller.js`)

function introspect() {
  return Object.fromEntries(
    Object.entries(CONTROLLERS).map(([identifier, klass]) => [
      identifier,
      withDocs({
        targets: [...(klass.targets ?? [])].sort(),
        values: serializeValues(klass.values),
        methods: publicMethods(klass),
        events: [...(klass.events ?? [])].sort(),
      }, mergedDocs([fileFor(identifier)])),
    ])
  )
}

describe("controllers manifest", () => {
  it("matches the committed config/controllers_manifest.json", () => {
    const live = introspect()

    if (process.env.MANIFEST_WRITE === "1") {
      fs.mkdirSync(path.dirname(MANIFEST_PATH), { recursive: true })
      fs.writeFileSync(MANIFEST_PATH, `${JSON.stringify(live, null, 2)}\n`)
      return
    }

    const committed = JSON.parse(fs.readFileSync(MANIFEST_PATH, "utf8"))
    expect(live).toEqual(committed)
  })
})
