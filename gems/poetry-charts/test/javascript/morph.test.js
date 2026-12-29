import { describe, expect, it } from "vitest"
import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"

// A Turbo morph takes away what a controller wrote and the server did not
// render. The sweep reads each controller's source, so a new one that
// writes and forgets is caught; what each does is held by its own test.

const FOLDER = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../app/javascript/poetry/charts")
const WRITES = /\.(set|toggle|remove)Attribute\(|\.(hidden|textContent) = |setProperty\(|\.style\.\w+ = /
const ANSWERS = /\bafterMorph\(|"turbo:(before-)?morph/

describe("every chart controller that writes on its elements", () => {
  it("hears a morph", () => {
    const silent = fs.readdirSync(FOLDER).filter((file) => file.endsWith("_controller.js")).filter((file) => {
      const source = fs.readFileSync(path.join(FOLDER, file), "utf8")
      return WRITES.test(source) && !ANSWERS.test(source)
    })

    expect(silent).toEqual([])
  })
})
