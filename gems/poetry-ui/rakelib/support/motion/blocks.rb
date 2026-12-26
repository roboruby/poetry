# frozen_string_literal: true

# The blocks write some markup of their own beside the components they
# compose. The rule that stills a part finds it by its name, so an element
# a block animates has one: these rows fail on a block whose moving
# element lost its data-slot.
PoetryMotion.family "blocks" do
  declares "App Shell's header", page: "/blocks/app_shell", part: '[data-slot="app-shell-header"]', moves: "height"
  declares "Action Bar's bar", page: "/blocks/action_bar", part: '[data-slot="action-bar"]', moves: "translate"
end
