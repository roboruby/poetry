// Every page of the file, loaded. figma.loadAllPagesAsync() never settles in a file whose tab is hidden
// (another tab in front, or Figma behind other windows), timers throttled or not, while loading each
// page by itself takes milliseconds there (2026-12-05).
export async function loadPages(): Promise<void> {
  for (const page of figma.root.children) await page.loadAsync()
}
