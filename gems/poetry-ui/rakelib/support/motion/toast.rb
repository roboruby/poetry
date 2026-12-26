# frozen_string_literal: true

# Toasts enter and leave by the theme's keyframes: one the page arrives
# with, and one a trigger stamps into the toaster.
PoetryMotion.family "toast" do
  opens "Toast", page: "toast/persistent", part: '[data-slot="toast"]', open: [:arrival],
                 close: [:press, '[data-slot="toast-close"]'], entry: "enter", exit: "exit", forms: %i[forced kept]
  opens "Toast a trigger stamps", page: "toaster/stamp_trigger", part: '#poetry-toaster [data-slot="toast"]',
                                  open: [:press, '[data-slot="toast-trigger"]'],
                                  close: [:press, '#poetry-toaster [data-slot="toast-close"]'],
                                  entry: "enter", exit: "exit"
end
