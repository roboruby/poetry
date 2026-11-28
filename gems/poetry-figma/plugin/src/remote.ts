// The applier as code an agent sends: the bridge's eval (any Figma plan)
// or Figma's own use_figma (Professional and up) runs this bundle followed
// by `return await PoetryApplier.apply(plan)`. Same applier as the plugin's.
export { apply } from "./apply"
