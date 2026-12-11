// A text style's plan id is its name ("text/text-sm/medium"), so a style a
// compiler change renames (a tracking or a leading added) is a new style,
// and the old one stays in the file once its texts take the new one: 13 of
// 57 in default light, 27 of 58 in Sera light on 2026-12-11. A library's
// apply deletes a style Poetry made (it carries Poetry's id) that its plan
// no longer names, once no layer in the file uses it. A designer's own
// style carries no id and is never deleted, nor is a Poetry style a layer
// still uses (a screen drawn with an older plan).
export function leftoverStyle(poetryId: string, named: Set<string>, used: boolean): boolean {
  return poetryId !== "" && !named.has(poetryId) && !used
}
