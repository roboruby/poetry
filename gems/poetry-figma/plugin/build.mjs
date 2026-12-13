// Builds the plugin into dist/: code.js (the main thread, bundled from
// src/code.ts) and ui.html (src/ui.html with src/ui.ts bundled inline,
// since a plugin's UI is one HTML string). Also two bundles an agent sends
// as code through the bridge's eval (or Figma's use_figma): applier.js
// (PoetryApplier.apply) and reader.js (PoetryReader.read).
import { build } from "esbuild"
import { mkdirSync, readFileSync, writeFileSync } from "node:fs"

const common = { bundle: true, target: "es2017", format: "iife", logLevel: "warning" }

mkdirSync("dist", { recursive: true })
await build({ ...common, entryPoints: ["src/code.ts"], outfile: "dist/code.js" })
// The panel carries Poetry's ERB writer as it is in the gem, for Export selection to run (src/export.ts).
const writer = readFileSync("../lib/poetry/figma/erb.rb", "utf8")
const ui = await build({ ...common, entryPoints: ["src/ui.ts"], write: false,
  define: { POETRY_ERB_WRITER: JSON.stringify(writer) } })
const html = readFileSync("src/ui.html", "utf8").replace("<!-- script -->", `<script>${ui.outputFiles[0].text}</script>`)
writeFileSync("dist/ui.html", html)
await build({ ...common, entryPoints: ["src/remote.ts"], outfile: "dist/applier.js", globalName: "PoetryApplier" })
await build({ ...common, entryPoints: ["src/read.ts"], outfile: "dist/reader.js", globalName: "PoetryReader" })
