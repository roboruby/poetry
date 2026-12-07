# frozen_string_literal: true

require "test_helper"

# States and overlays: the open and state axes a component's options give
# it, the options each variant renders with, the panel an open overlay
# draws outside itself, and the ERB a state becomes.
class StatesTest < Minitest::Test
  include FigmaFixtures

  REGISTRY = {
    "poetry/ui/select" => {
      "helper" => "poetry_select", "styles" => [],
      "options" => [{ "name" => "open", "type" => "boolean", "default" => false },
                    { "name" => "disabled", "type" => "boolean", "default" => false }]
    },
    "poetry/ui/sidebar" => {
      "helper" => "poetry_sidebar", "styles" => [],
      "options" => [{ "name" => "open", "type" => "boolean", "default" => true }]
    },
    "poetry/ui/accordion" => {
      "helper" => "poetry_accordion", "styles" => [],
      "options" => [{ "name" => "open", "type" => "list", "default" => "dynamic" }]
    },
    "poetry/ui/toggle" => {
      "helper" => "poetry_toggle",
      "styles" => [{ "name" => "variant", "variants" => %w[default outline], "default" => "default" }],
      "options" => [{ "name" => "disabled", "type" => "boolean", "default" => false }]
    }
  }.freeze

  def library
    Poetry::Figma::Library.new(registry: REGISTRY)
  end

  def component(path)
    library.components.find { |entry| entry["path"] == path }
  end

  def test_open_and_disabled_options_become_axes
    axes = component("poetry/ui/select")["axes"]

    assert_equal([%w[open false true], %w[state default disabled]],
                 axes.map { |axis| [axis["name"], *axis["values"]] })
    assert_equal "true", component("poetry/ui/sidebar")["axes"].first["default"]
    assert_empty component("poetry/ui/accordion")["axes"], "a list-typed open is not a boolean axis"
  end

  def test_an_open_overlay_is_drawn_at_rest_only_and_resting_variants_keep_their_old_names
    axes = Poetry::Figma::Library.with_pseudo_states(component("poetry/ui/select")["axes"])
    variants = library.variants(axes)
    keys = variants.map { |variant| variant["key"] }

    assert_equal %w[default hover pressed focus disabled], axes.last["values"]
    assert_includes keys, "open=false, state=hover"
    assert_includes keys, "open=true, state=default"
    refute_includes keys, "open=true, state=hover"
    assert_equal ["state=default", "open=false", "default"],
                 variants.find { |variant| variant["key"] == "open=false, state=default" }["aliases"]
    # An axis added to a set that had the other (Collapsible's state, beside its open): each
    # variant answers to the name it had then, so that node is updated, not left beside a new one.
    assert_equal ["open=true"], variants.find { |variant| variant["key"] == "open=true, state=default" }["aliases"]
    assert_equal ["state=hover"], variants.find { |variant| variant["key"] == "open=false, state=hover" }["aliases"]
    toggle = library.variants(component("poetry/ui/toggle")["axes"])

    assert_equal ["variant=outline"],
                 toggle.find { |variant| variant["key"] == "variant=outline, state=default" }["aliases"]
    assert_nil toggle.find { |variant| variant["key"] == "variant=outline, state=disabled" }["aliases"]
  end

  def test_each_variant_renders_with_its_options_said_either_way
    axes = component("poetry/ui/toggle")["axes"]
    select = component("poetry/ui/select")["axes"]

    assert_equal({ variant: :outline, disabled: true },
                 Poetry::Figma::Library.overrides(axes, { "variant" => "outline", "state" => "disabled" }))
    assert_equal({ open: false, disabled: false },
                 Poetry::Figma::Library.overrides(select, { "open" => "false", "state" => "hover" }))
  end

  def test_an_open_panel_hangs_outside_its_component_at_its_own_size
    tree = compile_popover
    panel = tree["children"].find { |node| node["overlay"] }
    trigger = tree["children"].find { |node| node["type"] == "INSTANCE" }

    assert panel["absolute"]
    refute_includes panel["sizing"].values, "FILL"
    assert_operator panel["y"], :>=, tree["h"], "the panel opens below the trigger"
    assert_equal "popover-trigger", trigger["name"], "a nested component that is a part is named for the part"
  end

  def test_states_become_options_or_nothing_in_erb
    erb = Poetry::Figma::Erb.new({ "components" => [{
                                   "id" => "poetry/ui/toggle", "variants" => [],
                                   "code" => { "helper" => "poetry_toggle",
                                               "axes" => {
                                                 "variant" => { "to" => "style", "default" => "default" },
                                                 "open" => { "values" => { "true" => { "open" => true } } },
                                                 "state" => { "values" => { "disabled" => { "disabled" => true } } }
                                               },
                                               "texts" => { "Label" => { "to" => "content" } } }
                                 }] })
    instance = lambda do |variant|
      erb.render({ "kind" => "component", "id" => "poetry/ui/toggle", "variant" => variant,
                   "texts" => { "Label" => "Bold" }, "swaps" => {}, "slots" => {} })
    end

    assert_includes instance.call({ "variant" => "outline", "state" => "disabled" }),
                    %(poetry_toggle(variant: :outline, disabled: true) { "Bold" })
    assert_includes instance.call({ "variant" => "default", "state" => "hover" }), %(poetry_toggle { "Bold" })
    assert_includes instance.call({ "open" => "true", "state" => "default" }), %(poetry_toggle(open: true) { "Bold" })
  end

  private

  def compile_popover
    compiler.variant(facts.dig("cells", "popover|open=true"), self_path: "poetry/ui/popover")
  end
end
