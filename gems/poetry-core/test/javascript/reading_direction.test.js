// A controller that takes the left and the right arrow key asks which way
// the page is read: what comes next is on the left under dir="rtl". The
// sweep reads each controller's source, so a new one that forgets is
// caught; what each does with the answer is held by its own test and by
// poetry-ui's browser proofs (text_sides_*).
import { describe, it, expect } from "vitest"
import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"

const FOLDER = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../app/javascript/poetry/core")

// The controllers that take the two keys and do not ask, each with why.
const ASK_NOTHING = {
  combobox: "not turned yet: the keys walk the chips in the order they are written",
  command: "names the keys in a comment only: they are the input's",
  date_field: "goes by where each segment is drawn",
  mask: "moves a caret in text the mask writes left to right",
  resizable: "not turned yet: the right arrow widens the panel written first",
  select: "takes the keys to do nothing with them"
}

describe("the reading direction", () => {
  it("is asked for by every controller that takes the left and the right arrow key", () => {
    const silent = fs.readdirSync(FOLDER).filter((file) => file.endsWith("_controller.js")).filter((file) => {
      const source = fs.readFileSync(path.join(FOLDER, file), "utf8")
      return /Arrow(Left|Right)/.test(source) && !/directionOf\(/.test(source)
    })

    expect(silent.map((file) => file.replace("_controller.js", ""))).toEqual(Object.keys(ASK_NOTHING))
  })
})
