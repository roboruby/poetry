import { fileURLToPath } from "node:url"
import { defineConfig } from "vitest/config"

// Vitest + jsdom, the poetry-core shape. The aliases mirror the packages'
// exports maps so "@poetry/agent/..." and "@poetry/controllers/..."
// specifiers resolve in tests too (the core helpers from the sibling gem).
// The docs' controllers, whose engine has no package of its own, are tested
// here too and take this package's Stimulus.
export default defineConfig({
  resolve: {
    alias: {
      "@hotwired/stimulus": fileURLToPath(new URL("./node_modules/@hotwired/stimulus", import.meta.url)),
      "@hotwired/turbo-rails": fileURLToPath(new URL("./test/javascript/support/turbo.js", import.meta.url)),
      "@poetry/agent": fileURLToPath(new URL("./app/javascript/poetry/agent", import.meta.url)),
      "@poetry/controllers": fileURLToPath(new URL("../poetry-core/app/javascript/poetry/core", import.meta.url))
    }
  },
  test: {
    environment: "jsdom",
    include: ["test/javascript/**/*.test.js"]
  }
})
