# frozen_string_literal: true

Rails.application.routes.draw do
  # The eval capture rig (rake eval:capture) screenshots the frozen eval
  # arms at these pages; constraints keep the params filename-shaped.
  get "/eval/:task/:arm", to: "eval_arms#show",
                          constraints: { task: /[a-z0-9_]+/, arm: /[a-z0-9_]+/ }

  # The block previews: the browser tiers hold every shipped
  # block to the same axe + golden gates as the component previews.
  get "/blocks/:name", to: "blocks#show", constraints: { name: /[a-z0-9_]+/ }

  # The Lookbook browser over the sidecar preview corpus ("one corpus,
  # three uses"): param controls, source panes, and the same
  # component_preview layout the browser gates screenshot.
  mount Lookbook::Engine => "/lookbook" if defined?(Lookbook)

  # Pagination-adapter hosts (test/poetry/ui/pagination_adapters_test.rb).
  # Drawn here permanently because runtime route mutation is unreliable in
  # this suite: mutating at require time trips the Rails 8 lazy route set
  # into a mid-suite reload that strands the engines' autoloaded constants,
  # and additive draws from test setup get wiped by later route reloads.
  # The controller is defined by the test file; the routes are inert
  # otherwise (drawing to an undefined controller only fails at dispatch).
  # The scaffold form render test (test/generators/scaffold_templates_test.rb):
  # the generated form needs posts_path; no controller, routes only.
  resources :posts, only: %i[index create]
  # The StableId architectural gate (rake test:morph_identity) - permanent
  # for the same reload-safety reason as /phost below.
  get "/sgate" => "stable_id_gate#index"
  # The morph state gate (rake test:morph_state) - permanent for the same reason.
  get "/mgate" => "morph_state_gate#index"
  post "/mgate" => "morph_state_gate#save"
  get "/mgate/choices" => "morph_state_gate#choices"
  get "/mgate/dates" => "morph_state_gate#dates"
  get "/mgate/fields" => "morph_state_gate#fields"
  get "/mgate/orders" => "morph_state_gate#orders"
  get "/mgate/calls" => "morph_state_gate#calls"
  post "/mgate/calls" => "morph_state_gate#answer_call"
  get "/mgate/calls/framed" => "morph_state_gate#framed_calls"
  get "/mgate/calls/away" => "morph_state_gate#away"
  get "/mgate/panels" => "morph_state_gate#panels"
  get "/mgate/shell" => "morph_state_gate#shell"
  get "/mgate/marks" => "morph_state_gate#marks"
  get "/mgate/thread" => "morph_state_gate#thread"
  get "/mgate/framed" => "morph_state_gate#framed"
  get "/mgate/streamed" => "morph_state_gate#streamed"
  get "/mgate/region" => "morph_state_gate#region"

  # The composer menu gate (rake test:testers): server-fed menus under
  # real Turbo - permanent for the same reason.
  get "/cgate" => "composer_menu_gate#index"
  get "/cgate/people" => "composer_menu_gate#people"
  get "/cgate/broken" => "composer_menu_gate#broken"
  get "/cgate/missing" => "composer_menu_gate#missing"

  # The reorderable list gate (rake test:testers): moves the server keeps,
  # under real Turbo - permanent for the same reason.
  get "/rgate" => "reorderable_list_gate#index"
  get "/rgate/reset" => "reorderable_list_gate#reset"
  patch "/rgate/:id" => "reorderable_list_gate#update"

  # The drawer gate (rake test:drawer): a sheet with snap points, controls
  # of its own and drawers inside it - permanent for the same reason.
  get "/dgate" => "drawer_gate#index"
  # The sidebar gate (rake test:testers): a shell on either side, in every
  # variant and collapse mode - permanent for the same reason.
  get "/sidegate" => "sidebar_gate#index"
  # The tree gate (rake test:testers): rows the server keeps in order and
  # under their parents, under real Turbo - permanent for the same reason.
  get "/tgate" => "tree_gate#index"
  get "/tgate/reset" => "tree_gate#reset"
  get "/tgate/kept" => "tree_gate#kept"
  patch "/tgate/:id" => "tree_gate#update"

  get "/phost/kaminari" => "pagination_host#kaminari_page"
  get "/phost/kaminari_options" => "pagination_host#kaminari_options_page"
  get "/phost/pagy" => "pagination_host#pagy_page"
  get "/phost/will_paginate" => "pagination_host#will_paginate_page"

  mount Poetry::Ui::Engine => "/"
end
