import { describe, expect, it } from "vitest"
import { forgetBuild, matchesKept, readsAsEdited, stateDigest, type NodeState } from "../src/state"

// A variant holding a Button, as built and as the file holds it later.
function variant(props: Record<string, string | boolean>, gap = 8): NodeState {
  return { name: "dialog", type: "COMPONENT", gap, children: [
    { name: "button", type: "INSTANCE", component: "poetry/ui/button", props }
  ] } as unknown as NodeState
}

describe("matchesKept", () => {
  const built = variant({ Label: "Save", size: "default" })
  const kept = JSON.stringify(built)
  const digest = stateDigest(built)

  it("is unchanged when the nested component gained a property since", () => {
    expect(matchesKept(variant({ Label: "Save", size: "default", "Leading icon": false }), digest, kept)).toBe(true)
  })

  it("sees a designer's edit to a nested property, or to the variant itself", () => {
    expect(matchesKept(variant({ Label: "Send", size: "default", "Leading icon": false }), digest, kept)).toBe(false)
    expect(matchesKept(variant({ Label: "Save", size: "default" }, 12), digest, kept)).toBe(false)
  })

  it("has only the fingerprint to go on when no state was kept", () => {
    expect(matchesKept(variant({ Label: "Save", size: "default", "Leading icon": false }), digest, "")).toBe(false)
  })
})

describe("a build cut off partway", () => {
  // Markdown as built, and as a cut-off rebuild left it: its root renamed for its layer and its
  // height fixed, nothing else done yet.
  const built = { name: "Markdown", type: "COMPONENT", sizing: ["FIXED", "HUG"], children: [
    { name: "h3", type: "TEXT", characters: "Late orders" }
  ] } as unknown as NodeState
  const half = { ...built, name: "markdown", sizing: ["FIXED", "FIXED"], h: 460.13 } as NodeState
  const lost = new Error("Unable to establish connection to Figma after 10 seconds.")

  // A component's plugin data, holding the record of its last build.
  function component() {
    const data = new Map([["built", stateDigest(built)], ["built-state", JSON.stringify(built)]])
    return {
      read: (key: string) => data.get(key) || "",
      setSharedPluginData: (_ns: string, key: string, value: string) => { data.set(key, value) }
    }
  }

  it("read as a designer's edit while the record of the last build stayed", async () => {
    const node = component()
    const rebuild = async () => { throw lost }

    await expect(rebuild()).rejects.toThrow(lost)
    expect(readsAsEdited(half, node.read("built"), node.read("built-state"))).toBe(true)
  })

  it("is built again once the record goes before the build", async () => {
    const node = component()
    const rebuild = async () => {
      forgetBuild(node)
      throw lost
    }

    await expect(rebuild()).rejects.toThrow(lost)
    expect(readsAsEdited(half, node.read("built"), node.read("built-state"))).toBe(false)
  })

  it("still sees a designer's edit to a component built in full", () => {
    const node = component()

    expect(readsAsEdited(built, node.read("built"), node.read("built-state"))).toBe(false)
    expect(readsAsEdited(half, node.read("built"), node.read("built-state"))).toBe(true)
  })
})
