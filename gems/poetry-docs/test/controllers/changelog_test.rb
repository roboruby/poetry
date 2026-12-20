# frozen_string_literal: true

require "test_helper"

# /changelog, its markdown twin and Atom feed, and the New and Updated
# badges the latest release gives the sidebar and the gallery cards.
class ChangelogTest < ActionDispatch::IntegrationTest
  CHANGELOG = Poetry::Docs::Changelog

  test "data/changelog.json is what the gems' changelogs build" do
    # Compared whole, not diffed: the file is too long for a diff to read.
    assert CHANGELOG.build == JSON.parse(CHANGELOG::PATH.read),
           "data/changelog.json is stale - run bundle exec rake poetry_docs:changelog"
  end

  test "the releases are the dated versions, newest first" do
    versions = CHANGELOG.releases.map { |release| release["version"] }

    assert_equal versions.sort_by { |version| Gem::Version.new(version) }.reverse, versions
    assert CHANGELOG.releases.all? { |release| release["date"].match?(/\A\d{4}-\d{2}-\d{2}\z/) }
    undated = CHANGELOG.changelogs.flat_map { |_gem, parsed| parsed.reject { |version| version[:date] } }
                       .map { |version| version[:version] }
    assert_empty versions & undated, "a version still in progress is listed as a release"
  end

  test "a release's new items are exactly the catalog items the release before lacked" do
    release = CHANGELOG.releases.find { |candidate| candidate["version"] == "0.2.0" }
    previous = CHANGELOG.releases.find { |candidate| candidate["version"] == "0.1.13" }

    assert_equal (release["items"] - previous["items"]).sort, release["new"]
    assert_includes release["new"], "/components/composer"
    assert_includes release["new"], "/blocks/chat"
    assert_equal Poetry::Docs::DocsCatalog.motion.map(&:path).sort,
                 release["new"].grep(%r{\A/motion/}).sort, "every effect arrived in 0.2.0"
    assert_empty release["new"] & release["updated"]
    assert_empty release["updated"] - previous["items"], "an updated item was there before"
  end

  test "a release without a known catalog marks nothing new" do
    oldest = CHANGELOG.releases.last

    assert_nil oldest["items"]
    assert_empty oldest["new"]
    assert_empty oldest["updated"]
  end

  test "the badge follows the latest release" do
    latest = CHANGELOG.latest
    latest["new"].each { |path| assert_equal "New", CHANGELOG.badge(path) }
    latest["updated"].each { |path| assert_equal "Updated", CHANGELOG.badge(path) }
    rest = Poetry::Docs::Gallery.all_entries.map(&:path) - latest["new"] - latest["updated"]

    assert rest.any?
    rest.each { |path| assert_nil CHANGELOG.badge(path), "#{path} has a badge it was not given" }
  end

  test "a code span names a catalog item by its helper, its chart type or its block" do
    assert_equal "/components/composer", CHANGELOG.mention_path("poetry_composer(placeholder: \"Ask\")")
    assert_equal "/components/alert-dialog", CHANGELOG.mention_path("poetry_alert_dialog")
    assert_equal "/charts/bar", CHANGELOG.mention_path("poetry_chart(:bar, data: rows)")
    assert_equal "/charts/bar", CHANGELOG.mention_path("poetry_bar_chart")
    assert_equal "/blocks/chat", CHANGELOG.mention_path("rails g poetry:block chat")
    assert_nil CHANGELOG.mention_path("poetry_composer_prompt"), "a sub-helper is not its component"
    assert_nil CHANGELOG.mention_path("open:")
  end

  test "linked links each helper an entry names and leaves the rest" do
    text = "- `poetry_composer` and `poetry_composer_prompt`, and [`poetry_tabs`](/elsewhere)."

    assert_equal "- [`poetry_composer`](/components/composer) and `poetry_composer_prompt`, and " \
                 "[`poetry_tabs`](/elsewhere).", CHANGELOG.linked(text)
    assert_includes CHANGELOG.linked("`poetry_tabs`", base: "https://example.com"), "(https://example.com/components/tabs)"
  end

  test "parse reads a version's intro, its sections and an entry's continued lines" do
    parsed = CHANGELOG.parse(<<~MD)
      # Changelog

      ## [0.3.0]

      - In progress.

      ## [0.2.0] - 2026-12-15

      A paragraph first.

      ### Added

      - One entry
        that continues.
      - Two.

      ### Fixed

      - Three.

      ## [0.1.0] - 2026-09-05

      Lockstep release with the family; no changes in this gem.
    MD

    assert_equal %w[0.3.0 0.2.0 0.1.0], parsed.map { |version| version[:version] }
    assert_nil parsed.first[:date]
    released = parsed[1]
    assert_equal "A paragraph first.", released[:intro]
    assert_equal [ "Added", "Fixed" ], released[:sections].map { |section| section[:title] }
    assert_equal [ "- One entry\n  that continues.", "- Two." ], released[:sections].first[:entries]
    assert_empty parsed.last[:sections]
  end

  test "/changelog shows every release with its new items as cards and its notes linked" do
    get "/changelog"

    assert_response :success
    assert_select "h1", "Changelog"
    assert_equal CHANGELOG.releases.map { |release| release["version"] },
                 css_select("[data-changelog-release]").map { |section| section["data-changelog-release"] }
    CHANGELOG.releases.each do |release|
      section = "[data-changelog-release='#{release["version"]}']"
      assert_select "#{section} h2 a[href=?]", "##{CHANGELOG.anchor(release["version"])}"
      assert_select "#{section} time[datetime=?]", release["date"]
      assert_select "#{section} li[data-gallery-card]", release["new"].size
      assert_select "#{section} [data-changelog-gem]", release["gems"].size
    end
    assert_select "[data-changelog-release='0.2.0'] [data-changelog-gem='poetry-ui'] a[href='/components/composer']"
    assert_select "[data-changelog-release] [data-gallery-badge]", 0, "the changelog's own cards wear no badge"
    assert_select "a[href='/changelog.xml']", "Atom feed"
  end

  test "/changelog.md is the releases as markdown" do
    get "/changelog.md"

    assert_response :success
    assert_equal "text/markdown", response.media_type
    assert response.body.start_with?("# Changelog\n")
    latest = CHANGELOG.latest
    assert_includes response.body, "\n## #{latest["version"]} - #{latest["date"]}\n"
    assert_includes response.body, "[Composer](/components/composer)"
  end

  test "/changelog.xml is an Atom feed, an entry a release, its links absolute" do
    get "/changelog.xml"

    assert_response :success
    assert_equal "application/atom+xml", response.media_type
    feed = Nokogiri::XML(response.body, &:strict)
    atom = { "a" => "http://www.w3.org/2005/Atom" }
    entries = feed.xpath("/a:feed/a:entry", atom)
    assert_equal CHANGELOG.releases.size, entries.size
    assert_equal "Poetry #{CHANGELOG.latest["version"]}", entries.first.at_xpath("a:title", atom).text
    assert_equal "http://www.example.com/changelog.xml", feed.at_xpath("/a:feed/a:link[@rel='self']", atom)["href"]
    entries.each do |entry|
      links = Nokogiri::HTML5.fragment(entry.at_xpath("a:content", atom).text).css("a").map { |link| link["href"] }
      assert links.all? { |href| href.start_with?("http") }, "a relative link in #{entry.at_xpath("a:title", atom).text}"
    end
  end

  test "every page points a feed reader at the changelog's feed" do
    get "/components/accordion"

    assert_select "link[rel=alternate][type='application/atom+xml'][href='/changelog.xml']"
    assert_select "a[href='/changelog']", minimum: 2 # the header's link and the version line
  end

  test "the sidebar and the gallery cards wear the latest release's badges" do
    get "/components"

    Poetry::Docs::DocsCatalog.components.each do |entry|
      badge = CHANGELOG.badge(entry.path)
      card = css_select("[data-gallery-card='#{entry.slug}'] [data-gallery-badge]")
      assert_equal [ badge ].compact, card.map { |node| node.text.strip }, "#{entry.path}'s card"
    end
    sidebar = css_select("[data-sidebar-badge]").map { |node| node.text.strip }
    expected = Poetry::Docs::DocsCatalog.all.filter_map { |entry| CHANGELOG.badge(entry.path) }
    assert_equal expected.tally, sidebar.tally
  end

  test "the sitemap and llms.txt list the changelog" do
    get "/sitemap.xml"
    assert_includes response.body, "/changelog</loc>"

    get "/llms.txt"
    assert_includes response.body, "](/changelog.md)"
    assert_includes response.body, "](/changelog.xml)"
  end
end
