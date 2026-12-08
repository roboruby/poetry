# frozen_string_literal: true

Rails.application.routes.draw do
  root to: proc { [200, { "Content-Type" => "text/plain" }, ["poetry-charts dummy"]] }

  # The interactive-chart doctrine demo: a real form, a server re-render.
  get "/interactive", to: "demo#interactive"

  # The live-mode demo: a streaming ticker feeding the client
  # renderer through the payload-script channel - zero server round trips.
  get "/live", to: "demo#live"

  # The sync demo: two sync-grouped charts + an interactive legend.
  get "/sync", to: "demo#sync"

  # The window demo: brush + drag-zoom over the live window.
  get "/window", to: "demo#window"

  # The fit demo: charts laid out at the size a phone-width card measures,
  # one also live, beside the same chart scaled.
  get "/fit", to: "demo#fit"
end
