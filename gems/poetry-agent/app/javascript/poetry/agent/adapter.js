// The document.modelContext adapter - the ONE file that knows the WebMCP
// surface's shape, so API churn (the spec changed twice over the summer of
// 2026 and again through the autumn, and the shipping browser trails it)
// stays a one-file fix. Everything else in the runtime talks to this.
//
// Spec surface (rev 47e2b993e, 2026-11-23; config/upstream_watch.json pins
// the specification repository there, and the upstream watch test holds
// this line to the pin): document.modelContext with
// registerTool(tool, {signal, exposedTo}), getTools({fromOrigins}) resolving
// Tool objects, read-only (name, title, description, inputSchema,
// outputSchema, source, origin and annotations; a schema is an object, or
// null when the tool declared none), executeTool(tool, inputObject,
// {signal}) taking only a Tool that getTools() resolved and resolving the
// stringified result, waitForToolsUntil(promise), which holds the
// document's tools as not ready until the promise settles or the browser's
// own timeout passes, and the toolchange, toolactivated and toolcancel
// events on the context (an EventTarget); toolactivated fires once the
// tool's execute callback has been invoked. ToolAnnotations carries
// readOnlyHint, untrustedContentHint, consequentialHint and debugging.
//
// Shipping-browser deltas this file absorbs (Chrome 151, measured
// 2026-09-01; spec issue #278 tracks them): getTools() resolves plain
// objects, as the specification had it then, and reports inputSchema
// as a serialized JSON string, and executeTool() parses ONLY a JSON-string
// argument - an object rejects with UnknownError("Failed to parse input
// arguments"), not a TypeError. Chrome 155 deprecates the string form, so
// the object goes first and the string form is remembered only where a
// browser taught it. No shipping browser has been measured with
// waitForToolsUntil(), which reached the specification on 2026-11-23, so it
// is asked only of a browser that has the method.

/**
 * The live ModelContext, or null where the browser exposes none - callers
 * treat null as "do nothing", exactly like an edge bridge would.
 *
 * @returns {Object|null} the live ModelContext, or null
 */
export const modelContext = () =>
  (typeof document !== "undefined" && document.modelContext) || null

/**
 * Whether this browser exposes a ModelContext.
 *
 * @returns {boolean} true when document.modelContext exists
 */
export const supported = () => modelContext() !== null

/**
 * Registers one tool; resolves when the browser accepted it, rejects on a
 * duplicate name, an empty name/description, or an invalid schema.
 *
 * @param {Object} definition the tool definition (name, description, inputSchema, execute)
 * @param {Object} [root0] the options
 * @param {AbortSignal} [root0.signal] aborts the registration
 * @returns {Promise<void>} resolves once the browser accepted the tool
 */
export const registerTool = (definition, { signal } = {}) =>
  modelContext().registerTool(definition, signal ? { signal } : {})

/**
 * Tells the browser that the document is still registering tools, so a tool
 * consumer waits for the promise to settle before it reads them. It is a
 * hint and never an error: nothing is asked of a browser without the
 * method, and one that refuses (a document that is not fully active, a
 * permissions policy without "tools") is left alone.
 *
 * @param {Promise<*>} promise settles once the registrations have
 * @returns {boolean} true when the browser took the hint
 */
export const waitForToolsUntil = (promise) => {
  const context = modelContext()
  if (typeof context?.waitForToolsUntil !== "function") return false
  try {
    context.waitForToolsUntil(promise)
    return true
  } catch {
    return false
  }
}

// A serialized schema marks the string-argument build; remembering it lets
// executeTool go string-first without a wasted rejection.
let stringArguments = false

// A schema the browser serialized, as an object: null when the text is not
// JSON, and null (the spec's "none declared") when it is the empty string.
const parsedSchema = (text) => {
  if (text === "") return null
  try {
    return JSON.parse(text)
  } catch {
    return null
  }
}

// The browser's own object for each tool handed out as a copy: executeTool
// takes only what getTools() resolved.
const browsers = new WeakMap()

// What a tool is read by. A Tool keeps these on its prototype, where a
// spread finds nothing.
const FIELDS = ["name", "title", "description", "inputSchema", "outputSchema", "source", "origin", "annotations"]

// A tool whose schemas the browser serialized, as a copy with them parsed.
// The browser's object is never written to: a Tool is read-only, and an
// assignment to one throws in a module.
const parsed = (tool) => {
  const copy = { ...tool }
  for (const field of FIELDS) if (!(field in copy) && field in tool) copy[field] = tool[field]
  if (typeof copy.inputSchema === "string") copy.inputSchema = parsedSchema(copy.inputSchema)
  if (typeof copy.outputSchema === "string") copy.outputSchema = parsedSchema(copy.outputSchema)
  browsers.set(copy, tool)
  return copy
}

/**
 * The registered tools with inputSchema and outputSchema as objects: the
 * browser's own objects where it reports them so, and where it serialized
 * one, a copy with the schemas parsed (null when the text is not JSON, or
 * is empty for a schema the tool never declared). Either is taken by
 * executeTool.
 *
 * @param {Object} [options] the getTools options (fromOrigins)
 * @returns {Promise<Array<Object>>} the registered tools
 */
export const getTools = async (options = {}) => {
  const tools = await modelContext().getTools(options)
  return tools.map((tool) => {
    if (typeof tool.inputSchema === "string") stringArguments = true
    const serialized = typeof tool.inputSchema === "string" || typeof tool.outputSchema === "string"
    return serialized ? parsed(tool) : tool
  })
}

/**
 * Executes a tool with the spec's object arguments, falling back to the
 * JSON-string form the current Chrome build parses; when both shapes
 * reject, the first rejection surfaces.
 *
 * @param {Object} tool a tool getTools resolved (the browser is given its own object for it)
 * @param {Object} [args] the input arguments
 * @param {Object} [options] the executeTool options (signal)
 * @returns {Promise<string>} the stringified result
 */
export const executeTool = async (tool, args = {}, options = {}) => {
  const context = modelContext()
  const given = browsers.get(tool) ?? tool
  const asString = () => context.executeTool(given, JSON.stringify(args), options)
  if (stringArguments) return asString()
  try {
    return await context.executeTool(given, args, options)
  } catch (error) {
    try {
      const result = await asString()
      stringArguments = true
      return result
    } catch {
      throw error
    }
  }
}

/**
 * WebMCP tool-name grammar: 1-128 chars of ASCII alphanumerics, "_", "-", ".".
 */
export const TOOL_NAME = /^[A-Za-z0-9_.-]{1,128}$/
/**
 * Whether a name fits the WebMCP tool-name grammar.
 *
 * @param {string} name the candidate name
 * @returns {boolean} true when it matches TOOL_NAME
 */
export const validToolName = (name) => TOOL_NAME.test(name)

/**
 * Test seam: forget the argument shape the last browser taught us.
 */
export const _resetArgumentShape = () => {
  stringArguments = false
}
