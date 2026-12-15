require "test_helper"

# The docs catalog (Poetry::Docs::DocsCatalog) read directly: the pages
# of each section and of the whole site, the groups the sidebar and the
# landing's flyout place them in, and the facts a gallery page reads from
# its gem's registry. The pages that show these are walked under
# test/controllers; this says what each list holds, in a fraction of the
# time.
class DocsCatalogTest < ActiveSupport::TestCase
  Catalog = Poetry::Docs::DocsCatalog

  test "the whole site is every section's pages, in section order" do
    sections = [ Catalog.docs, Catalog.components, Catalog.charts, Catalog.motion, Catalog.blocks, Catalog.demos,
                 Catalog.apis, Catalog.libraries, Catalog.icons ]

    assert_equal sections.flatten, Catalog.all
  end

  test "the chart pages are the charts, named for their kind, without the pieces every chart is drawn in" do
    assert_equal %w[adapter area bar composed line pie radar radial-bar scatter], Catalog.charts.map(&:slug)
    assert_equal "Radial Bar Chart", Catalog.charts.find { |chart| chart.slug == "radial-bar" }.title
  end

  test "a gallery page reads its class, parts, wiring and behaviors from its own gem's registry" do
    { "charts" => [ "line", "Poetry::Charts::LineChart::Component", "chart-brush" ],
      "components" => [ "tabs", "Poetry::Ui::Tabs::Component", "tabs" ],
      "motion" => [ "animated-list", "Poetry::Motion::AnimatedList::Component", "animated-list" ] }.each do |section, (slug, name, part)|
      assert_equal name, Catalog.class_name_for(section, slug)
      assert_includes Catalog.parts_for(section, slug).map { |entry| entry["name"] }, part
      assert_equal "root", Catalog.wiring_for(section, slug).first["element"] unless section == "charts"
      assert_predicate Catalog.behaviors_for(section, slug), :present?, "#{section}/#{slug}"
    end
    assert_equal "frame", Catalog.wiring_for("charts", "line").first["element"]
    assert_equal [ nil, nil ], [ Catalog.class_name_for("blocks", "tabs"), Catalog.wiring_for("api", "tabs") ]
  end

  # The API section's table: what the YARD export does not carry (an
  # option a parent class declares, a chart's shared fit: and with_brush,
  # an effect's spring:) comes from here.
  test "a gallery page's API table reads every option and slot its class takes from its own gem's registry" do
    names = ->(section, slug) { Catalog.registry_api_for(section, slug).transform_values { |rows| rows.map { |row| row["name"] } } }

    assert_equal %w[options slots], Catalog.registry_api_for("components", "sheet").keys
    assert_includes names.call("components", "sheet")["options"], "open", "a Sheet's open: is its parent class's"
    assert_includes names.call("components", "sheet")["slots"], "trigger"
    assert_includes names.call("charts", "line")["options"], "fit"
    assert_includes names.call("charts", "line")["slots"], "brush"
    assert_includes names.call("charts", "radial-bar")["options"], "inner_radius"
    assert_includes names.call("motion", "number-ticker")["options"], "spring"
    assert_equal [ nil, nil ], [ Catalog.registry_api_for("components", "nothing"), Catalog.registry_api_for("blocks", "chat") ]
  end

  test "a path finds its page, one no surface lists included" do
    assert_equal "Evals", Catalog.find_by_path("/evals").title
    assert_equal "Theming", Catalog.find_by_path("/theming").title
    assert_nil Catalog.find_by_path("/nowhere")
  end

  test "a page's title names its kind only when another page has the same title" do
    titles = %w[/theming /components/button /pagination /components/pagination /ag-ui /demos/agui-relay].map do |path|
      Catalog.page_title(Catalog.find_by_path(path))
    end

    assert_equal [ "Theming", "Button", "Pagination guide", "Pagination", "AG-UI Relay guide", "AG-UI Relay demo" ], titles
  end

  test "only a component page has agent tools" do
    assert_equal [ "set_value" ], Catalog.tools_for("components", "tabs").map { |tool| tool["name"] }
    assert_nil Catalog.tools_for("api", "tabs")
  end

  test "a controller's manifest entry is Poetry's, and a host's controller has none" do
    assert_equal Poetry::Core::Stimulus::Manifest.catalog.fetch("poetry--core--tabs"), Catalog.controller_definition("poetry--core--tabs")
    assert_nil Catalog.controller_definition("host--thing")
  end

  test "the flyout's groups hold every component once" do
    placed = Catalog.component_groups.values.flatten

    assert_equal Catalog.components.map(&:slug).sort, placed.map(&:slug).sort
    assert_equal placed.size, placed.uniq.size
    assert_equal %w[attachment bubble citation composer markdown marker message message-scroller sources trace],
                 Catalog.component_groups.fetch("Chat & streaming").map(&:slug)
  end

  test "the flyout's groups refuse a component they do not place, or one that is gone" do
    real = Catalog.components
    added = Catalog::Entry.new(slug: "new-thing", title: "New Thing", section: "components")

    unmemoized(:@component_groups) do
      with_stub(Catalog, :components, -> { real + [ added ] }) do
        assert_equal "components missing from COMPONENT_GROUPS: new-thing", assert_raises(RuntimeError) { Catalog.component_groups }.message
      end
      with_stub(Catalog, :components, -> { real.reject { |entry| entry.slug == "trace" } }) do
        assert_equal "component_groups references unknown slugs: trace", assert_raises(RuntimeError) { Catalog.component_groups }.message
      end
    end
  end

  test "the sidebar's sections refuse a guide they do not place, or one that is gone" do
    real = Catalog.docs
    added = Catalog::Entry.new(slug: "new-guide", title: "New Guide", section: "docs")

    unmemoized(:@doc_sections) do
      with_stub(Catalog, :docs, -> { real + [ added ] }) do
        assert_equal "guide pages missing from DOC_SECTIONS: new-guide", assert_raises(RuntimeError) { Catalog.doc_sections }.message
      end
      with_stub(Catalog, :docs, -> { real.reject { |entry| entry.slug == "theming" } }) do
        assert_equal "doc_sections references unknown slugs: theming", assert_raises(RuntimeError) { Catalog.doc_sections }.message
      end
    end
  end

  private

  # A list the catalog keeps once read, read afresh inside the block and
  # kept as it was after it.
  def unmemoized(name)
    kept = Catalog.instance_variable_get(name)
    Catalog.instance_variable_set(name, nil)
    yield
  ensure
    Catalog.instance_variable_set(name, kept)
  end

  # minitest 6 no longer bundles minitest/mock; swapping the singleton
  # method directly keeps the stub dependency-free.
  def with_stub(mod, name, replacement)
    original = mod.method(name)
    mod.define_singleton_method(name, replacement)
    yield
  ensure
    mod.define_singleton_method(name, original)
  end
end
