import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import { getTools, executeTool, waitForToolsUntil, _resetArgumentShape } from "@poetry/agent"

// A Chrome-151-shaped ModelContext: getTools() serializes inputSchema and
// executeTool() parses only a JSON-string argument (spec issue #278).
const chrome151 = () => {
  const calls = []
  return {
    calls,
    getTools: vi.fn(async () => [
      {
        name: "poetry.sections.set_value", description: "Activate.", title: "",
        inputSchema: JSON.stringify({ type: "object", properties: { value: { type: "string", enum: ["a"] } } }),
        outputSchema: JSON.stringify({ type: "string" }),
        annotations: { readOnlyHint: false, untrustedContentHint: false }
      },
      { name: "broken", description: "Broken.", title: "", inputSchema: "{not json", outputSchema: "", annotations: null }
    ]),
    executeTool: vi.fn(async (tool, args) => {
      calls.push(args)
      if (typeof args !== "string") {
        const error = new Error("Failed to parse input arguments")
        error.name = "UnknownError"
        throw error
      }
      return `ran ${tool.name} with ${args}`
    })
  }
}

// A spec-shaped ModelContext: objects in, the stringified result out.
const specShaped = () => ({
  getTools: vi.fn(async () => [
    { name: "t", description: "T.", title: "", inputSchema: { type: "object", properties: {} },
      annotations: { readOnlyHint: true, untrustedContentHint: false } }
  ]),
  executeTool: vi.fn(async (tool, args) => {
    if (typeof args !== "object") throw new TypeError("object expected")
    return JSON.stringify(args)
  })
})

// A Tool as the specification has it since November 2026: attributes on the
// prototype with no setters, so a spread copies nothing and an assignment
// throws.
class ReadOnlyTool {
  #fields
  constructor(fields) { this.#fields = { title: "", description: "D.", source: null, origin: "https://example.test", annotations: null, ...fields } }
  get name() { return this.#fields.name }
  get title() { return this.#fields.title }
  get description() { return this.#fields.description }
  get inputSchema() { return this.#fields.inputSchema }
  get outputSchema() { return this.#fields.outputSchema }
  get source() { return this.#fields.source }
  get origin() { return this.#fields.origin }
  get annotations() { return this.#fields.annotations }
}

describe("the modelContext adapter", () => {
  beforeEach(() => _resetArgumentShape())

  it("hands the browser the promise its tools are waited for until", () => {
    document.modelContext = { waitForToolsUntil: vi.fn() }
    const registering = Promise.resolve()

    expect(waitForToolsUntil(registering)).toBe(true)
    expect(document.modelContext.waitForToolsUntil).toHaveBeenCalledWith(registering)
  })

  it("asks nothing of a browser that has no way to wait for tools, or no modelContext", () => {
    expect(waitForToolsUntil(Promise.resolve()), "no modelContext").toBe(false)

    document.modelContext = specShaped()
    expect(waitForToolsUntil(Promise.resolve()), "a browser from before the method").toBe(false)
  })

  it("leaves a browser that refuses the wait alone", () => {
    document.modelContext = {
      waitForToolsUntil: vi.fn(() => { throw new DOMException("the document is not fully active", "InvalidStateError") })
    }

    expect(waitForToolsUntil(Promise.resolve())).toBe(false)
  })

  afterEach(() => {
    delete document.modelContext
    _resetArgumentShape()
  })

  it("normalizes a serialized inputSchema to an object (null when the text is not JSON)", async () => {
    document.modelContext = chrome151()

    const [tool, broken] = await getTools()

    expect(tool.inputSchema).toEqual({ type: "object", properties: { value: { type: "string", enum: ["a"] } } })
    expect(broken.inputSchema).toBeNull()
    expect(tool.outputSchema).toEqual({ type: "string" })
    expect(broken.outputSchema, "an empty serialization is no output schema, which the spec reads as null").toBeNull()
  })

  it("hands a serialized tool out as a copy and gives the browser its own object back", async () => {
    const context = chrome151()
    const [given] = await context.getTools()
    Object.freeze(given)
    context.getTools = vi.fn(async () => [given])
    document.modelContext = context

    const [tool] = await getTools()

    expect(tool).not.toBe(given)
    expect(given.inputSchema, "the browser's object is left as it came").toBeTypeOf("string")
    expect([tool.name, tool.description, tool.annotations]).toEqual([given.name, given.description, given.annotations])
    await executeTool(tool, { value: "a" })
    expect(context.executeTool.mock.calls[0][0]).toBe(given)
  })

  it("returns a read-only Tool as it is, and reads one that still serializes off its prototype", async () => {
    const whole = new ReadOnlyTool({ name: "t", inputSchema: { type: "object" }, outputSchema: null })
    const serializing = new ReadOnlyTool({ name: "s", inputSchema: '{"type":"object"}', outputSchema: "" })
    const context = specShaped()
    context.getTools = vi.fn(async () => [whole, serializing])
    document.modelContext = context

    const [first, second] = await getTools()

    expect(first, "nothing to parse: the browser's own object").toBe(whole)
    expect([first.inputSchema, first.outputSchema]).toEqual([{ type: "object" }, null])
    expect([second.name, second.inputSchema, second.outputSchema]).toEqual(["s", { type: "object" }, null])
    _resetArgumentShape()
    await executeTool(second, {})
    expect(context.executeTool.mock.calls[0][0], "executeTool takes only what getTools() resolved").toBe(serializing)
  })

  it("falls back to JSON-string arguments when the browser rejects the object shape, then remembers", async () => {
    const context = chrome151()
    document.modelContext = context

    expect(await executeTool({ name: "x" }, { value: "a" })).toBe('ran x with {"value":"a"}')
    expect(context.calls).toEqual([{ value: "a" }, '{"value":"a"}'])

    await executeTool({ name: "x" }, { value: "b" })
    expect(context.calls.slice(2)).toEqual(['{"value":"b"}'])
  })

  it("goes string-first once getTools() reported serialized schemas", async () => {
    const context = chrome151()
    document.modelContext = context

    await getTools()
    await executeTool({ name: "x" }, {})

    expect(context.calls).toEqual(["{}"])
  })

  it("keeps the spec's object arguments on a spec-shaped browser and surfaces the original rejection", async () => {
    const context = specShaped()
    document.modelContext = context

    expect(await executeTool({ name: "t" }, { a: 1 })).toBe('{"a":1}')

    context.executeTool = vi.fn(async () => { throw new Error("no such tool") })
    await expect(executeTool({ name: "nope" }, {})).rejects.toThrow("no such tool")
  })
})
