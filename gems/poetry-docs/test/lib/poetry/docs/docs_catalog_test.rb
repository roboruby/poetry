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
