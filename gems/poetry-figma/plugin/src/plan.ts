// The build plan's shape, as Poetry::Figma::Plan writes it.

export interface Color { r: number; g: number; b: number; a: number }
export interface Paint { r: number; g: number; b: number; opacity: number; var?: string; matched?: string }

export interface PlanVariable {
  id: string; name: string; type: "COLOR" | "FLOAT"; codeSyntax: string; scopes: VariableScope[]
  values: Record<string, Color | number>; derived?: boolean; css?: Record<string, string>
}
export interface PlanCollection { id: string; name: string; modes: string[]; variables: PlanVariable[] }

export interface PlanTextStyle {
  id: string; name: string; family: string; weight: number; size: number; lineHeight: number | null
  letterSpacing: number; italic?: boolean
  // Capitals carry their case in their style: Figma unlinks a text from its style when its case is set.
  textCase?: "UPPER"
}

export interface PlanIcon { id: string; name: string; svg: string }

export interface Sizing { h: "HUG" | "FILL" | "FIXED"; v: "HUG" | "FILL" | "FIXED"; wrap?: boolean }

export interface Layout {
  mode: "HORIZONTAL" | "VERTICAL" | "GRID" | "NONE"
  primary?: "MIN" | "MAX" | "CENTER" | "SPACE_BETWEEN"
  counter?: "MIN" | "MAX" | "CENTER" | "BASELINE"
  gap?: { value: number; var?: string }
  wrap?: boolean
  crossGap?: { value: number; var?: string }
  padding: { t: number; r: number; b: number; l: number; vars?: Record<string, string> }
  grid?: {
    columns: { type: "FLEX" | "FIXED" | "HUG"; value?: number }[]
    rows: { type: "FLEX" | "FIXED" | "HUG"; value?: number }[]
    columnGap: { value: number; var?: string }
    rowGap: { value: number; var?: string }
  }
}

export interface Effect { type: "DROP_SHADOW" | "INNER_SHADOW"; color: Color; x: number; y: number; blur: number; spread: number }

interface Base {
  name: string; x: number; y: number; w: number; h: number; sizing?: Sizing
  grid?: { row: number; column: number; rowSpan?: number; columnSpan?: number; vAlign?: "CENTER" | "MAX"; hAlign?: "CENTER" | "MAX" }
  absolute?: boolean
  // An absolute layer's pin to its parent's edges (a select's chevron: right, centered).
  constraints?: { h: ConstraintType; v: ConstraintType }
  // An absolute layer placed where Figma lays its parent out, its hidden layers taking no room (an underline
  // drawn as a layer): set again once the parent has its size, which would stretch it with the parent.
  afterSizing?: boolean
  overlay?: boolean
  // false: a hidden layer (a closed accordion item's answer)
  visible?: boolean
}
export interface FrameSpec extends Base {
  type: "FRAME"; layout?: Layout; fills?: Paint[]; strokes?: Paint[]
  strokeWeights?: { t: number; r: number; b: number; l: number }
  radius?: { tl: number; tr: number; br: number; bl: number }; radiusVars?: Record<string, string>
  effects?: Effect[]; opacity?: number; clips?: boolean; vars?: { w?: string; h?: string }
  slot?: string; children?: NodeSpec[]
  // The boolean property that shows this layer (a text button's leading icon, hidden until asked).
  toggle?: string
  // An image's pixels (base64 PNG), filling the frame.
  image?: { data: string; scaleMode: "FILL" | "FIT" }
}
export interface TextSpec extends Base {
  type: "TEXT"; characters: string; style: string; align: "LEFT" | "CENTER" | "RIGHT" | "JUSTIFIED"
  case?: "UPPER"; decoration?: "UNDERLINE" | "STRIKETHROUGH"; fills?: Paint[]; property?: string
  // The boolean property that shows this text (an icon-size button's page number, hidden until asked).
  toggle?: string
  // An underline drawn unlike its text: a muted color, an offset, a thickness (px).
  underline?: Underline
  // Where the line sits in a box taller than it (an input's text, set lower as Chrome sets it): TOP unless said.
  alignVertical?: "TOP" | "CENTER" | "BOTTOM"
  // A run's look within the text: its style and color, the line under or through it, and the spacing
  // after a character that stands for an inline box's padding (inline code's).
  ranges?: TextRange[]
  // One line: a box shorter than Figma's (which rounds a fractional line up to a whole pixel) or
  // taller, so that the layer after it sits where Chrome draws it.
  maxHeight?: number
  minHeight?: number
}
export interface IconSpec extends Base { type: "ICON"; icon: string | null; svg: string; color?: Paint; swap?: string }
// In a screen an instance also carries the page's content: its slots' children, and the layers of
// parts the page leaves out, hidden.
export interface InstanceSpec extends Base {
  type: "INSTANCE"; component: string; props: Record<string, string>; texts?: Record<string, string>
  slots?: Record<string, NodeSpec[]>; hidden?: string[]
  // Booleans the page turns on (a button that shows its leading icon).
  toggles?: Record<string, boolean>
  // A box shorter or taller than the one it hugs, so that the layer after it sits where Chrome draws it.
  maxHeight?: number
  minHeight?: number
  // Components it holds as instances (a menu's trigger Button), set as the page has them, by layer name.
  nested?: Record<string, NestedSpec>
  // Where the page restyles the component: its root's look, its text layers' colors, slots that grow.
  overrides?: { fills?: Paint[]; strokes?: Paint[]; strokeWeights?: { t: number; r: number; b: number; l: number }
    effects?: Effect[]; radius?: { tl: number; tr: number; br: number; bl: number }; radiusVars?: Record<string, string> }
  textFills?: Record<string, Paint[]>
  // How the page sets a text unlike the component's layer (a table's links underlined).
  textLooks?: Record<string, { style?: string; case?: TextCase; decoration?: TextDecoration; underline?: Underline }>; grow?: string[]; empty?: string[]; swaps?: Record<string, string>
  // Stretched wider than it hugs (a button across a vertical group): how its root sets the lines it hugs.
  align?: "LEFT" | "CENTER" | "RIGHT"
  // What it shows of its own beyond its properties (a table's pager: three pages, the second current).
  at?: LayerOverride[]
}
// One layer of an instance by its place in the main (child indexes from the root) and its name,
// which must agree: hidden or shown, a component it holds set, a text's characters or color.
export interface LayerOverride {
  // The name the layer must have; null where a swap renames it (an icon hidden by place).
  path: number[]; name: string | null; visible?: boolean; nested?: NestedSpec; characters?: string; fills?: Paint[]
  // An image in an icon's box (an avatar in an icon button), with the page's corners.
  image?: { data: string; scaleMode: "FILL" | "FIT" }; radius?: { tl: number; tr: number; br: number; bl: number }
}
// A page of the app as a frame of the library's instances, built on the Screens page.
export interface PlanScreen { id: string; name: string; width: number; tree: FrameSpec }
export type NodeSpec = FrameSpec | TextSpec | IconSpec | InstanceSpec
export interface Underline { color?: Paint; offset?: number; thickness?: number }
export interface TextRange {
  start: number; end: number; style?: string; fills?: Paint[]
  decoration?: "UNDERLINE" | "STRIKETHROUGH"; underline?: Underline; letterSpacing?: number
}
export interface NestedSpec {
  props?: Record<string, string>; texts?: Record<string, string>; swaps?: Record<string, string>
  toggles?: Record<string, boolean>; hidden?: string[]
  // What it shows of its own beyond its properties (its avatar), as an instance's at.
  at?: LayerOverride[]
  // Its text layers as the page sets them (a pager's labels in bold capitals), by layer name.
  textFills?: InstanceSpec["textFills"]; textLooks?: InstanceSpec["textLooks"]
}

export interface PlanProperty { type: "TEXT" | "SLOT" | "INSTANCE_SWAP" | "BOOLEAN"; name: string; default?: string | boolean; preferred?: string[] }
export interface PlanAxis { name: string; values: string[]; default: string }
export interface PlanVariant {
  id: string; key: string; hash: string; props: Record<string, string>; tree: FrameSpec; aliases?: string[]
}
export interface PlanInteraction {
  from: string; to: string; layer?: string
  trigger: "ON_CLICK" | "ON_HOVER" | "ON_PRESS" | "ON_KEY_DOWN"; keys?: number[]
  transition?: "DISSOLVE" | "SMART_ANIMATE"
}
export interface PlanComponent {
  id: string; name: string; description: string; docs: string | null
  axes: PlanAxis[]; properties: PlanProperty[]; variants: PlanVariant[]; interactions?: PlanInteraction[]
}

// A text pair Poetry holds to WCAG AA: a white foreground is "white"; a translucent surface names what it sits over.
export interface PlanContrastPair { fg: string; bg: string; bgAlpha?: number; bgOver?: string }

export interface Plan {
  format: number; poetry: string; theme: string; mode?: string; hash: string; warnings: string[]
  contrast?: PlanContrastPair[]
  screens?: PlanScreen[]
  collections: PlanCollection[]; textStyles: PlanTextStyle[]; icons: PlanIcon[]; components: PlanComponent[]
}
