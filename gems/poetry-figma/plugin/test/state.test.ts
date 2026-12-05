import { describe, expect, it } from "vitest"
import { matchesKept, stateDigest, type NodeState } from "../src/state"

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
