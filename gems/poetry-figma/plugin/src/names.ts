// The file name a variant's picture has on both sides: the plugin's
// export and Chrome's render (script/spike/matrix.rb writes the same).
export function pngName(componentId: string, key: string): string {
  const id = componentId.split("/").pop() as string
  return `${id}--${key.split(", ").join("--").split("=").join("-")}.png`
}

// Inter's style names in Figma, by weight.
export const INTER_STYLES: Record<number, string> = {
  100: "Thin", 200: "Extra Light", 300: "Light", 400: "Regular", 500: "Medium", 600: "Semi Bold", 700: "Bold",
  800: "Extra Bold", 900: "Black"
}
