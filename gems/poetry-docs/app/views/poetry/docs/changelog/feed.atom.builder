# frozen_string_literal: true

# The changelog's Atom feed (RFC 4287): one entry a release, its notes as
# HTML with absolute links, so a reader shows them off the site.
changelog = Poetry::Docs::Changelog
base = request.base_url
updated = ->(release) { "#{release["date"]}T00:00:00Z" }

xml.instruct! :xml, version: "1.0", encoding: "UTF-8"
xml.feed xmlns: "http://www.w3.org/2005/Atom" do
  xml.id "#{base}#{changelog_path}"
  xml.title "Poetry releases"
  xml.subtitle "Every release of the Poetry gems: what each one added, changed and fixed."
  xml.link rel: "self", type: "application/atom+xml", href: "#{base}#{changelog_feed_path}"
  xml.link rel: "alternate", type: "text/html", href: "#{base}#{changelog_path}"
  xml.updated(@releases.first ? updated.call(@releases.first) : Time.utc(2026).iso8601)
  xml.author { xml.name "Poetry" }

  @releases.each do |release|
    anchor = changelog.anchor(release["version"])
    xml.entry do
      xml.id "#{base}#{changelog_path}##{anchor}"
      xml.title "Poetry #{release["version"]}"
      xml.link rel: "alternate", type: "text/html", href: "#{base}#{changelog_path}##{anchor}"
      xml.published updated.call(release)
      xml.updated updated.call(release)
      # Commonmarker, which the docs depend on, through Poetry UI's parser seam:
      # raw HTML escaped, and no heading anchors, which lead nowhere in a reader.
      html = Poetry::Ui::MarkdownParser.to_html(changelog.release_markdown(release, base: base), with: :commonmarker)
      xml.content html, type: "html"
    end
  end
end
