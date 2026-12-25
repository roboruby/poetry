# frozen_string_literal: true

# The drawer gate (rake test:drawer): a sheet with snap points that holds
# controls of its own, one in the part that shows at its first point and
# one under the window there, so what focus does to the sheet can be
# proven. On the preview layout, so the page runs with motion or without
# it as the browser is told.
class DrawerGateController < ApplicationController
  layout "component_preview"

  def index; end
end
