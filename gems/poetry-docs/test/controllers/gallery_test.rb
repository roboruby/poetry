# frozen_string_literal: true

require "test_helper"

# The gallery indexes: /components, /charts, /motion and /blocks, a card
# for every catalog entry with a picture of its first example, and their
# markdown twins.
class GalleryTest < ActionDispatch::IntegrationTest
  GALLERY = Poetry::Docs::Gallery
  PREVIEWS = Poetry::Docs.root.join("app/assets/images/poetry_docs/previews")

  GALLERY::SECTIONS.each do |section|
    test "/#{section} has a card for every #{section} entry, linking to its page, with both pictures" do
      get "/#{section}"

      assert_response :success
      entries = GALLERY.entries(section)
      assert_equal entries.map(&:slug).sort, css_select("[data-gallery-card]").map { |card| card["data-gallery-card"] }.sort
      entries.each do |entry|
        card = "[data-gallery-card='#{entry.slug}']"
        assert_select "#{card} a[href=?]", entry.path, { count: 1 }, "#{entry.path} has no link on its card"
        assert_select "#{card} img", 2
        assert_includes css_select(card).first["data-words"], entry.title.downcase
      end
      assert_select "[data-gallery-filter-target=count]", text: "#{entries.size} #{GALLERY.noun(section)}"
    end

    test "/#{section}.md lists every #{section} entry with the address of its markdown" do
      get "/#{section}.md"

      assert_response :success
      assert_equal "text/markdown", response.media_type
      GALLERY.entries(section).each { |entry| assert_includes response.body, "](#{entry.path}.md)" }
    end
  end

  test "every entry has its picture in light and in dark, and no picture is left over" do
    expected = GALLERY.all_entries.product(GALLERY::SCHEMES).map { |entry, scheme| GALLERY.file(entry, scheme).to_s }
    on_disk = Dir.glob(PREVIEWS.join("**/*").to_s).select { |file| File.file?(file) }

    missing = (expected - on_disk).map { |file| file.delete_prefix("#{PREVIEWS}/") }
    assert_empty missing, "no picture yet - run `bundle exec rake poetry_docs:previews MISSING=1` in gems/poetry-docs"
    extra = (on_disk - expected).map { |file| file.delete_prefix("#{PREVIEWS}/") }
    assert_empty extra, "pictures of entries the catalog no longer has - a full `rake poetry_docs:previews` removes them"
  end

  test "the components index puts each card under its family's heading" do
    get "/components"

    Poetry::Docs::DocsCatalog.component_groups.each do |heading, entries|
      section = "section[aria-labelledby='#{heading.parameterize}']"
      assert_select "#{section} h2", text: heading
      assert_select "#{section} [data-gallery-card]", entries.size
    end
  end

  test "a gallery's sidebar section opens with its index, marked as the page shown" do
    get "/charts"

    assert_select "[data-slot=sidebar-menu-button][href='/charts'][data-active]", text: "All charts"
    assert_select "[data-slot=sidebar-menu-button][href='/motion']", text: "All effects"
  end

  test "the sitemap and the agents' site index name the four indexes" do
    get "/sitemap.xml"
    GALLERY::SECTIONS.each { |section| assert_includes response.body, "/#{section}</loc>" }

    get "/llms.txt"
    GALLERY::SECTIONS.each { |section| assert_includes response.body, "](/#{section}): the index" }
  end
end
