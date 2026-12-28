# frozen_string_literal: true

# The sidebar gate (rake test:testers): one shell in the window's whole
# width, on the side and in the variant, the collapse mode and the state
# the address names, so where the column, the room kept for it and the
# page lie can be measured for each. The previews draw one side.
class SidebarGateController < ApplicationController
  layout "component_preview"

  def index
    @options = { side: params.fetch(:side), variant: params.fetch(:variant), collapsible: params.fetch(:collapsible),
                 open: params.fetch(:open) == "true" }
  end
end
