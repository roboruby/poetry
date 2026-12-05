# frozen_string_literal: true

# The dummy host's preview endpoint: GET /previews/<preview_name>/<example>
# (e.g. /previews/poetry/charts/container/default) renders one preview
# example via ViewComponent's stock preview machinery inside the
# component_preview layout. The browser tasks (rake test:accessibility /
# test:visual) drive these URLs - the poetry-ui rig, charts-sized.
class PreviewsController < ApplicationController
  include ViewComponent::PreviewActions

  # ViewComponent's preview actions switch the Content Security Policy off
  # on these routes. The policy walk (rake test:content_security_policy)
  # needs the host's own policy back on them; a host that sets none, as
  # every other run does, gets none here either.
  before_action { request.content_security_policy = Rails.application.config.content_security_policy }
end
