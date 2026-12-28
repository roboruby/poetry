# frozen_string_literal: true

require "test_helper"

# The standalone example view: chrome-free single-example pages behind the
# "open standalone" link on every gallery frame.
class ExamplesControllerTest < ActionDispatch::IntegrationTest
  test "a component example renders standalone without the docs chrome" do
    get "/examples/components/badge/default"

    assert_response :success
    assert_includes response.body, "data-component"
    refute_includes response.body, "Toggle Sidebar", "docs chrome leaked into the standalone view"
    assert_includes response.body, 'name="robots" content="noindex"'
  end

  test "the data-dependent examples render standalone too" do
    first = ExamplesControllerTest.first_example("docs", "pagination")
    get "/examples/docs/pagination/#{first}"

    assert_response :success

    first = ExamplesControllerTest.first_example("demos", "interactive")
    get "/examples/demos/interactive/#{first}"

    assert_response :success
  end

  # A trigger's class can turn an icon inside it: [&[aria-expanded=true]_svg]:rotate-180.
  # A Button puts its words and icons in a label of their own, so one that
  # asks for the trigger's child (>svg) finds nothing, and the chevron stays.
  TURNS_AN_ICON = /\A\[&\[aria-expanded=true\]([^\]]*svg[^\]]*)\]:-?rotate-/

  test "a trigger that turns an icon as it opens has the icon its class names" do
    examples = Dir[Poetry::Docs.root.join("app/views/examples/components/**/_*.erb").to_s].select do |file|
      File.read(file, encoding: "UTF-8").include?("[&[aria-expanded=true]")
    end
    triggers = examples.flat_map do |file|
      slug, name = file.delete_suffix(".html.erb").split("/").last(2)
      get "/examples/components/#{slug}/#{name.delete_prefix("_")}"
      css_select("[aria-expanded]").to_a.filter_map do |trigger|
        icon = trigger["class"].to_s.split.filter_map { |token| token[TURNS_AN_ICON, 1] }.first
        [ "#{slug}/#{name}", trigger.css(icon.tr("_", " ").sub(/\A>/, "> ")).size ] if icon
      end
    end

    assert_equal %w[collapsible/_file_tree collapsible/_settings_panel collapsible/_with_icon], triggers.map(&:first).uniq.sort
    assert_equal [ 1 ], triggers.map(&:last).uniq, triggers.inspect
  end

  test "unknown pages and names 404, traversal never resolves" do
    get "/examples/components/badge/nope"

    assert_response :not_found

    get "/examples/components/never-shipped/default"

    assert_response :not_found
  end

  test "every gallery example links to its standalone view" do
    get "/components/badge"

    assert_includes response.body, "/examples/components/badge/"
    assert_includes response.body, "Open standalone"
  end

  test "blocks render standalone at viewport scale, stepper included" do
    get "/examples/blocks/app-shell"

    assert_response :success
    assert_includes response.body, "data-slot=\"sidebar-container\""
    refute_includes response.body, "contain-content", "the docs containment recipe must not leak standalone"

    get "/examples/blocks/stepper?step=2"

    assert_response :success

    get "/examples/blocks/never-shipped"

    assert_response :not_found
  end

  test "block pages link to their standalone view" do
    get "/blocks/app-shell"

    assert_includes response.body, "/examples/blocks/app-shell"
    assert_includes response.body, "Open standalone"
  end

  def self.first_example(section, slug)
    Poetry::Docs.root.join("app/views/examples/#{section}/#{slug}")
         .glob("_*.html.erb").map { |f| f.basename.to_s.delete_prefix("_").delete_suffix(".html.erb") }
         .sort_by { |name| [ name == "default" ? 0 : 1, name ] }.first
  end
end
