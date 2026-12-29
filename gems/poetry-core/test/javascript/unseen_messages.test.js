import { describe, expect, it } from "vitest"
import { UnseenMessages } from "@poetry/controllers/helpers/unseen_messages"

// Which messages are new to a reader, by the rows alone.
const rows = (...ids) => ids.map((id, index) => {
  const row = document.createElement("div")
  if (id) row.dataset.messageId = id
  row.getBoundingClientRect = () => ({ top: index * 100 })
  return row
})
const viewport = (bottom) => ({ getBoundingClientRect: () => ({ bottom }) })
const reading = (...ids) => {
  const unseen = new UnseenMessages()
  unseen.read(rows(...ids))
  return unseen
}

describe("helpers/unseen_messages", () => {
  it("counts what comes after the messages there were, once each", () => {
    const unseen = reading("a", "b")
    expect([unseen.count, unseen.last]).toEqual([0, "b"])

    unseen.read(rows("a", "b", "c"))
    unseen.read(rows("a", "b", "c", null, "d"))
    expect([unseen.count, unseen.last]).toEqual([2, "b"])
  })

  it("counts no history, no first messages and no other conversation", () => {
    const unseen = reading("b")
    unseen.read(rows("a", "b"))
    expect(unseen.count).toBe(0)

    unseen.read(rows("x", "y"))
    expect(unseen.count).toBe(0)

    const empty = reading()
    empty.read(rows("a"))
    expect(empty.count).toBe(0)
  })

  it("counts no more a message that is taken away, and goes on from the ones before it", () => {
    const unseen = reading("a", "b")
    unseen.read(rows("a", "b", "c"))
    unseen.read(rows("a", "b"))
    expect(unseen.count).toBe(0)

    unseen.read(rows("a", "d"))
    expect(unseen.count).toBe(1)
  })

  it("goes on from the last message a reader knew of, on a page that comes back", () => {
    const unseen = new UnseenMessages("b")
    unseen.read(rows("a", "b", "c", "d"))
    expect([unseen.count, unseen.last]).toEqual([2, "b"])

    const gone = new UnseenMessages("z")
    gone.read(rows("a", "b"))
    expect(gone.count).toBe(0)
  })

  it("lets go of the ones in sight, and of all of them at the end", () => {
    const unseen = reading("a")
    const now = rows("a", "b", "c", "d")
    unseen.read(now)
    unseen.look(now, viewport(100))
    expect(unseen.count).toBe(3)

    unseen.look(now, viewport(201))
    expect([unseen.count, unseen.last]).toEqual([1, "c"])

    unseen.clear()
    expect([unseen.count, unseen.last]).toEqual([0, "d"])
  })
})
