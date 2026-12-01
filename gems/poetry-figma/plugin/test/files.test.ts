import { describe, expect, it } from "vitest"
import { libraryRefusal } from "../src/files"

describe("libraryRefusal", () => {
  it("takes a plan in the file marked for its library, and in a new file", () => {
    expect(libraryRefusal("robosite·light", true, "robosite·light")).toBeNull()
    expect(libraryRefusal("", false, "vega·dark")).toBeNull()
  })

  it("refuses a plan in a file marked for another library, adopting or not", () => {
    expect(libraryRefusal("robosite·light", true, "default·light")).toMatch(/holds the robosite·light library/)
    expect(libraryRefusal("robosite·light", true, "default·light", true)).not.toBeNull()
  })

  it("takes an unmarked file that holds a library only when adopting it", () => {
    expect(libraryRefusal("", true, "default·light")).toMatch(/--adopt/)
    expect(libraryRefusal("", true, "default·light", true)).toBeNull()
  })
})
