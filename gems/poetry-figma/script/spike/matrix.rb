# frozen_string_literal: true

# The S0 matrix: five components, every variant the spike builds, the ERB
# that renders each one, and which parts become Figma properties. P2
# derives all of this from the registry; the spike writes it out so the
# compiler can be judged on its own.
module Spike
  BUTTON_VARIANTS = %w[default destructive outline secondary ghost link].freeze
  BUTTON_SIZES = %w[default xs sm lg icon icon-xs icon-sm icon-lg].freeze
  BADGE_VARIANTS = %w[default secondary destructive outline ghost link success warning info].freeze
  ALERT_ICONS = %w[circle-alert info triangle-alert circle-check].freeze

  module_function

  # The file name a variant's picture has on both sides: Chrome's render
  # and the plugin's export (plugin/src/names.ts writes the same).
  def png_name(id, key)
    "#{id}--#{key.gsub(", ", "--").tr("=", "-")}.png"
  end

  def button_erb(variant, size)
    if size.start_with?("icon")
      [%(<%= poetry_button(variant: :#{variant}, size: :"#{size}", label: "Add") do |button| %>),
       "<% button.with_leading { poetry_icon(name: :plus) } %><% end %>"].join
    else
      %(<%= poetry_button(variant: :#{variant}, size: :"#{size}") { "Button" } %>)
    end
  end

  MATRIX = [
    {
      id: "button", path: "poetry/ui/button", name: "Button",
      usage: %(<%= poetry_button(variant: :outline, size: :sm) { "Save" } %>),
      axes: [{ "name" => "variant", "values" => BUTTON_VARIANTS, "default" => "default" },
             { "name" => "size", "values" => BUTTON_SIZES, "default" => "default" }],
      properties: [{ "type" => "TEXT", "name" => "Label", "default" => "Button" }],
      roles: { "label" => { text: "Label" } },
      code: { "helper" => "poetry_button",
              "axes" => { "variant" => { "to" => "style", "default" => "default" },
                          "size" => { "to" => "style", "default" => "default" } },
              "texts" => { "Label" => { "to" => "content" } } },
      variants: BUTTON_VARIANTS.product(BUTTON_SIZES).map do |variant, size|
        { key: "variant=#{variant}, size=#{size}", props: { "variant" => variant, "size" => size },
          erb: button_erb(variant, size) }
      end
    },
    {
      id: "badge", path: "poetry/ui/badge", name: "Badge",
      usage: %(<%= poetry_badge(variant: :secondary) { "New" } %>),
      axes: [{ "name" => "variant", "values" => BADGE_VARIANTS, "default" => "default" }],
      properties: [{ "type" => "TEXT", "name" => "Label", "default" => "Badge" }],
      roles: { "text" => { text: "Label" } },
      code: { "helper" => "poetry_badge", "axes" => { "variant" => { "to" => "style", "default" => "default" } },
              "texts" => { "Label" => { "to" => "content" } } },
      variants: BADGE_VARIANTS.map do |variant|
        { key: "variant=#{variant}", props: { "variant" => variant },
          erb: %(<%= poetry_badge(variant: :#{variant}) { "Badge" } %>) }
      end
    },
    {
      id: "input", path: "poetry/ui/input", name: "Input", width: 280,
      usage: %(<%= poetry_input(name: :email, placeholder: "Email") %>),
      axes: [{ "name" => "state", "values" => %w[default disabled invalid], "default" => "default" }],
      properties: [{ "type" => "TEXT", "name" => "Placeholder", "default" => "Email" }],
      roles: { "placeholder" => { text: "Placeholder" } },
      code: { "helper" => "poetry_input",
              "axes" => { "state" => { "values" => { "disabled" => { "disabled" => true },
                                                     "invalid" => { "invalid" => true } } } },
              "texts" => { "Placeholder" => { "to" => "option", "name" => "placeholder" } } },
      variants: [
        { key: "state=default", props: { "state" => "default" }, erb: %(<%= poetry_input(placeholder: "Email") %>) },
        { key: "state=disabled", props: { "state" => "disabled" },
          erb: %(<%= poetry_input(placeholder: "Email", disabled: true) %>) },
        { key: "state=invalid", props: { "state" => "invalid" },
          erb: %(<%= poetry_input(placeholder: "Email", invalid: true) %>) }
      ]
    },
    {
      id: "alert", path: "poetry/ui/alert", name: "Alert", width: 420,
      usage: %(<%= poetry_alert(variant: :destructive) { |alert| alert.with_title { "Error" }; "Try again." } %>),
      axes: [{ "name" => "variant", "values" => %w[default destructive], "default" => "default" }],
      properties: [{ "type" => "TEXT", "name" => "Title", "default" => "Heads up" },
                   { "type" => "TEXT", "name" => "Description",
                     "default" => "You can adjust preferences at any time." },
                   { "type" => "INSTANCE_SWAP", "name" => "Icon", "default" => "icon/circle-alert",
                     "preferred" => ALERT_ICONS.map { |name| "icon/#{name}" } }],
      roles: { "alert-title" => { text: "Title" }, "alert-description" => { text: "Description" },
               "icon:alert" => { swap: "Icon" } },
      code: { "helper" => "poetry_alert", "block" => "alert",
              "axes" => { "variant" => { "to" => "style", "default" => "default" } },
              "texts" => { "Title" => { "to" => "slot", "name" => "title" }, "Description" => { "to" => "content" } },
              "swaps" => { "Icon" => { "name" => "icon", "argument" => "name" } } },
      variants: %w[default destructive].map do |variant|
        { key: "variant=#{variant}", props: { "variant" => variant },
          erb: [%(<%= poetry_alert(variant: :#{variant}) do |alert| %><% alert.with_icon(name: :"circle-alert") %>),
                %(<% alert.with_title { "Heads up" } %>You can adjust preferences at any time.<% end %>)].join }
      end
    },
    {
      id: "card", path: "poetry/ui/card", name: "Card", width: 380,
      usage: %(<%= poetry_card { |card| card.with_title { "Revenue" }; "$12,345" } %>),
      axes: [],
      properties: [{ "type" => "TEXT", "name" => "Title", "default" => "Notifications" },
                   { "type" => "TEXT", "name" => "Description", "default" => "You have 3 unread messages." },
                   { "type" => "SLOT", "name" => "Content" }, { "type" => "SLOT", "name" => "Footer" }],
      roles: { "card-title" => { text: "Title" }, "card-description" => { text: "Description" },
               "card-content" => { slot: "Content" }, "card-footer" => { slot: "Footer" } },
      code: { "helper" => "poetry_card", "block" => "card",
              "texts" => { "Title" => { "to" => "slot", "name" => "title" },
                           "Description" => { "to" => "slot", "name" => "description" } },
              "slots" => { "Content" => { "to" => "content" }, "Footer" => { "to" => "slot", "name" => "footer" } } },
      variants: [
        { key: "default", props: {},
          erb: [%(<%= poetry_card do |card| %><% card.with_title { "Notifications" } %>),
                %(<% card.with_description { "You have 3 unread messages." } %>),
                %(<% card.with_footer { poetry_button(variant: :outline, size: :sm) { "Cancel" } } %>),
                "Choose what you want to hear about.<% end %>"].join }
      ]
    },
    {
      id: "icons", path: "icons", name: "Icons", icons_only: true,
      variants: (ALERT_ICONS + %w[plus]).map do |name|
        { key: "icon=#{name}", props: {}, erb: %(<%= poetry_icon(name: :"#{name}", class: "size-4") %>) }
      end
    }
  ].freeze
end
