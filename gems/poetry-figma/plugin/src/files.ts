// Which library a file holds. Each theme and mode is its own file (one
// variable mode on Starter), marked with its library ("robosite·light").

// Why a plan for `library` may not be applied in a file with this mark, or
// null when it may. A file marked for another library refuses it: an apply
// that reaches the wrong file (a tab switched under it, a command run late)
// would rebuild that file's components. A file holding a Poetry library from
// before the mark refuses it too, unless the apply adopts the file.
export function libraryRefusal(mark: string, holdsLibrary: boolean, library: string, adopt = false): string | null {
  if (mark && mark !== library) {
    return `this file holds the ${mark} library, not ${library}: open the file that holds it, or a new one`
  }
  if (!mark && holdsLibrary && !adopt) {
    return `this file holds a Poetry library with no mark; apply with --adopt to make it the ${library} file`
  }
  return null
}
