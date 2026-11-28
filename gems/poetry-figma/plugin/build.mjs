// Builds the plugin into dist/: code.js (the main thread, bundled from
// src/code.ts) and ui.html (src/ui.html with src/ui.ts bundled inline,
// since a plugin's UI is one HTML string).
import { build } from "esbuild"
import { mkdirSync, readFileSync, writeFileSync } from "node:fs"

mkdirSync("dist", { recursive: true })
await build({ entryPoints: ["src/code.ts"], bundle: true, outfile: "dist/code.js", target: "es2017", format: "iife",
  logLevel: "warning" })
const ui = await build({ entryPoints: ["src/ui.ts"], bundle: true, write: false, target: "es2017", format: "iife",
  logLevel: "warning" })
const html = readFileSync("src/ui.html", "utf8").replace("<!-- script -->", `<script>${ui.outputFiles[0].text}</script>`)
writeFileSync("dist/ui.html", html)
await build({ entryPoints: ["src/remote.ts"], bundle: true, outfile: "dist/applier.js", target: "es2017", format: "iife",
  globalName: "PoetryApplier", logLevel: "warning" })
