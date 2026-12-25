# frozen_string_literal: true

# The drawer gate (rake test:drawer): a sheet with snap points that holds
# controls of its own, one in the part that shows at its first point and
# one under the window there, so what focus does to the sheet can be
# proven. It holds three drawers too, and the same three stand alone on
# the page: a plain bottom sheet, an edge panel and a sheet with snap
# points of its own. A drawer opened from inside another must stand where
# its twin stands alone. On the preview layout, so the page runs with
# motion or without it as the browser is told.
class DrawerGateController < ApplicationController
  layout "component_preview"

  def index; end
end
