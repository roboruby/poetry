// useFormReset: a control drawn over a hidden input, through a reset of
// its form. The browser puts the inputs back to what the server rendered
// last and knows nothing of what is drawn from them.
import { useListen } from "@poetry/controllers/behaviors/listen"

/**
 * Runs `restore` once a reset of `form` has put its fields back, until
 * teardown(controller): a frame later, since reset fires before they are.
 * A reset an app prevented restores nothing.
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {HTMLFormElement | null | undefined} form - the form the control posts with, if any
 * @param {() => void} restore
 */
export function useFormReset(controller, form, restore) {
  if (!form) return

  useListen(controller, form, "reset", (event) => {
    window.requestAnimationFrame(() => {
      if (!event.defaultPrevented && controller.element.isConnected) restore()
    })
  })
}
