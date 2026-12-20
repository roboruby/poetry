# frozen_string_literal: true

require "json"
require "open3"

module Poetry
  module Docs
    # The family's releases, read from every gem's CHANGELOG.md into
    # data/changelog.json: the /changelog page, its Atom feed and the New
    # and Updated badges come from that file. Only dated versions are
    # releases; the notes for the next version, undated, stay out.
    #
    # What a release added is exact, not read from its prose: each release
    # records the catalog items it shipped (its components, charts, effects
    # and blocks), and an item is New in a release that has it when the
    # release before did not. Those lists are kept in the file once known,
    # so a release is read from its git tag only the first time, and the
    # release being dated now takes the tree's own catalog. An item is
    # Updated when the release names its helper (`poetry_dialog`) under
    # Added or Changed, it was there before, and it is not New. Badges
    # follow the latest release and change when the next one ships.
    #
    # @example Rebuild the committed file
    #   Changelog.write! # => number of releases written
    module Changelog
      PATH = Poetry::Docs.root.join("data/changelog.json")

      # The gems first in a release, in this order; the others follow by name.
      GEM_ORDER = %w[poetry poetry-ui poetry-core poetry-charts poetry-motion poetry-island poetry-agent
                     poetry-docs poetry-figma poetry-extract poetry-simple_form poetry-jumpstart_pro].freeze

      # The sections whose mentions mark an item Updated.
      UPDATING = %w[Added Changed].freeze

      # The gem each gallery section's registry belongs to, as its folder in
      # the repository (read at a release's tag) and its loaded root (read now).
      REGISTRIES = { "components" => "gems/poetry-ui", "charts" => "gems/poetry-charts",
                     "motion" => "gems/poetry-motion" }.freeze
      ROOTS = { "components" => -> { Poetry::Ui.root }, "charts" => -> { Poetry::Charts.root },
                "motion" => -> { Poetry::Motion.root } }.freeze

      VERSION_LINE = /\A## \[(?<version>[^\]]+)\](?: - (?<date>\d{4}-\d{2}-\d{2}))?/
      # A gem's whole entry for a release that changed nothing in it.
      LOCKSTEP = /no changes in this gem/i

      module_function

      # The releases, newest first, from the committed file.
      #
      # @return [Array<Hash>] each with version, date, items, new, updated and gems
      def releases = data.fetch("releases")

      # The newest release, or nil before the first.
      #
      # @return [Hash, nil]
      def latest = releases.first

      # The badge an entry's page wears while the latest release is current.
      #
      # @param path [String] a catalog entry's path (/components/composer)
      # @return [String, nil] "New", "Updated" or nil
      def badge(path)
        release = latest or return nil
        return "New" if release["new"].include?(path)

        "Updated" if release["updated"].include?(path)
      end

      # The anchor of a release on /changelog (0.2.0 -> v0-2-0).
      #
      # @param version [String]
      # @return [String]
      def anchor(version) = "v#{version.tr(".", "-")}"

      # A digest of the committed file, for cache keys.
      #
      # @return [String]
      def digest
        @digest ||= PATH.exist? ? Digest::SHA256.file(PATH).hexdigest[0, 16] : "none"
      end

      # The committed file, parsed once.
      #
      # @return [Hash]
      def data
        @data ||= PATH.exist? ? JSON.parse(PATH.read) : { "releases" => [] }
      end

      # The text of an entry with each helper it names linked to its page:
      # `poetry_composer` becomes [`poetry_composer`](/components/composer).
      #
      # @param text [String] markdown
      # @param base [String] put before each path, for a link read off the site (the feed)
      # @return [String]
      def linked(text, base: "")
        text.gsub(/(?<!\[)`([^`\n]+)`/) do |span|
          path = mention_path(Regexp.last_match(1))
          path ? "[#{span}](#{base}#{path})" : span
        end
      end

      # The catalog item a code span names, or nil: a helper with or
      # without its arguments, a chart by its type, a block by its
      # generator.
      #
      # @param code [String] the text inside the backticks
      # @return [String, nil] the item's path
      def mention_path(code)
        if (type = code[/\Apoetry_chart\(:([a-z_]+)/, 1])
          return paths_by_helper["poetry_#{type}_chart"]
        end
        if (block = code[/poetry:block ([a-z0-9-]+)/, 1])
          return paths_by_helper["block:#{block}"]
        end

        paths_by_helper[code[/\Apoetry_[a-z0-9_]+/]]
      end

      # Helper names (and block generator names) to the catalog's paths.
      #
      # @return [Hash{String => String}]
      def paths_by_helper
        @paths_by_helper ||= begin
          map = {}
          ROOTS.each do |section, root|
            YAML.safe_load_file(root.call.join("config/component_registry.yml")).fetch("components").each do |key, entry|
              slug = DocsCatalog.slug_for(section, key) or next
              map[entry["helper"]] = "/#{section}/#{slug}" if entry["helper"]
            end
          end
          DocsCatalog.blocks.each { |block| map["block:#{block.slug}"] = block.path }
          map
        end
      end

      # Writes data/changelog.json from the gems' changelogs.
      #
      # @return [Integer] the number of releases
      def write!
        built = build
        PATH.write("#{JSON.pretty_generate(built)}\n")
        @data = nil
        @digest = nil
        built["releases"].size
      end

      # The file's contents, built again from the gems' changelogs, the
      # item lists the committed file already holds, and the release tags.
      #
      # @param kept [Hash] the committed file
      # @return [Hash]
      def build(kept: data)
        known = kept.fetch("releases").to_h { |release| [ release["version"], release["items"] ] }
        dated = changelogs.flat_map { |_gem, parsed| parsed.map { |version| version.values_at(:version, :date) } }
                          .select(&:last).group_by(&:first).transform_values { |pairs| pairs.map(&:last).max }
        versions = dated.sort_by { |version, _| Gem::Version.new(version) }.reverse
        newest = versions.first&.first
        releases = versions.map do |version, date|
          items = known[version] || items_at_tag(version) || (current_items if version == newest)
          { "version" => version, "date" => date, "items" => items&.sort, "gems" => gems_for(version) }
        end
        releases.each_with_index { |release, index| mark(release, releases[index + 1]) }
        { "releases" => releases }
      end

      # Sets a release's new and updated lists against the release before it.
      def mark(release, previous)
        before = previous&.dig("items")
        unless release["items"] && before
          release["new"] = []
          release["updated"] = []
          return
        end

        release["new"] = release["items"] - before
        named = release["gems"].flat_map { |gem| gem["sections"] }
                               .select { |section| UPDATING.include?(section["title"]) }
                               .flat_map { |section| section["entries"] }
                               .flat_map { |entry| entry.scan(/`([^`\n]+)`/).flatten.filter_map { |code| mention_path(code) } }
        release["updated"] = (named.uniq & before & release["items"]) - release["new"]
        release["updated"].sort!
      end

      # Each gem's entry for a version, the gems that changed nothing left out.
      def gems_for(version)
        changelogs.filter_map do |gem, parsed|
          found = parsed.find { |entry| entry[:version] == version } or next
          next if found[:sections].empty? && found[:intro].match?(LOCKSTEP)
          next if found[:sections].empty? && found[:intro].empty?

          { "name" => gem, "intro" => found[:intro],
            "sections" => found[:sections].map { |section| { "title" => section[:title], "entries" => section[:entries] } } }
        end
      end

      # Every gem's changelog, parsed, in GEM_ORDER and then by name.
      #
      # @return [Array<Array(String, Array<Hash>)>]
      def changelogs
        @changelogs ||= begin
          root = Poetry::Docs.root.join("../..")
          files = { "poetry" => root.join("CHANGELOG.md") }
          Dir.glob(root.join("gems/*/CHANGELOG.md").to_s).each { |file| files[File.basename(File.dirname(file))] = Pathname(file) }
          files.select { |_gem, file| file.exist? }
               .sort_by { |gem, _| [ GEM_ORDER.index(gem) || GEM_ORDER.size, gem ] }
               .map { |gem, file| [ gem, parse(file.read) ] }
        end
      end

      # One changelog's versions: each with its date (nil while it is in
      # progress), the paragraphs before its first entry, and its sections
      # of entries. An entry is a top-level bullet with the lines under it.
      #
      # @param text [String]
      # @return [Array<Hash>]
      def parse(text)
        versions = []
        text.each_line(chomp: true) do |line|
          if (match = VERSION_LINE.match(line))
            versions << { version: match[:version], date: match[:date], intro: +"", sections: [] }
          elsif (current = versions.last)
            add_line(current, line)
          end
        end
        versions.each do |version|
          version[:intro] = version[:intro].strip
          version[:sections].each { |section| section[:entries].map!(&:rstrip) }
        end
      end

      # Files one line of a version: a section heading, a new entry, a line
      # of the entry before it, or a line of the version's intro.
      def add_line(version, line)
        if (title = line[/\A### (.+)/, 1])
          version[:sections] << { title: title.strip, entries: [] }
        elsif line.start_with?("- ", "* ")
          version[:sections] << { title: nil, entries: [] } if version[:sections].empty?
          version[:sections].last[:entries] << +line
        elsif (entry = version[:sections].last&.dig(:entries)&.last) && (line.start_with?(" ") || line.empty?)
          entry << "\n#{line}"
        elsif version[:sections].empty?
          version[:intro] << "#{line}\n"
        elsif !line.strip.empty?
          version[:sections].last[:entries] << +line
        end
      end

      # The catalog items shipped at a release's tag, or nil without the tag.
      def items_at_tag(version)
        root = Poetry::Docs.root.join("../..").to_s
        tag = "v#{version}"
        return nil unless system("git", "-C", root, "rev-parse", "--verify", "--quiet", "#{tag}^{commit}",
                                 out: File::NULL, err: File::NULL)

        items = REGISTRIES.flat_map do |section, dir|
          registry = tag_registry(root, tag, dir) or next []
          registry.fetch("components", {}).keys.filter_map do |key|
            slug = DocsCatalog.slug_for(section, key)
            "/#{section}/#{slug}" if slug
          end
        end
        blocks = tag_registry(root, tag, REGISTRIES["components"])&.fetch("blocks", nil) || {}
        items += blocks.keys.map { |slug| "/blocks/#{slug}" }
        # The earliest releases kept their registries elsewhere: no items
        # read means not known, never an empty catalog.
        items.empty? ? nil : items
      end

      # A gem's registry as it stood at a tag, or nil when the gem had none.
      def tag_registry(root, tag, dir)
        text, result = Open3.capture2("git", "-C", root, "show", "#{tag}:#{dir}/config/component_registry.yml",
                                      err: File::NULL)
        result.success? ? YAML.safe_load(text) : nil
      end

      # The tree's own catalog items.
      def current_items = Gallery.all_entries.map(&:path)

      # The releases as markdown, the twin of /changelog.
      #
      # @return [String]
      def markdown
        parts = [ "# Changelog", "Every release of the Poetry gems, newest first, from each gem's CHANGELOG.md." ]
        releases.each { |release| parts << "## #{release["version"]} - #{release["date"]}\n\n#{release_markdown(release)}" }
        "#{parts.join("\n\n")}\n"
      end

      # One release as markdown, below its version heading: what it added,
      # then each gem's notes under the gem's name, helpers linked.
      #
      # @param release [Hash] one of releases
      # @param base [String] put before each link's path
      # @return [String]
      def release_markdown(release, base: "")
        parts = []
        news = release["new"].filter_map { |path| (entry = DocsCatalog.find_by_path(path)) && "[#{entry.title}](#{base}#{path})" }
        parts << "New: #{news.join(", ")}." if news.any?
        release["gems"].each do |gem|
          parts << "### #{gem["name"]}"
          parts << gem["intro"] if gem["intro"].present?
          gem["sections"].each do |section|
            entries = linked(section["entries"].join("\n"), base: base)
            parts << [ ("#### #{section["title"]}" if section["title"]), entries ].compact.join("\n\n")
          end
        end
        parts.join("\n\n")
      end
    end
  end
end
