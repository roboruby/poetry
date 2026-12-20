# frozen_string_literal: true

module Poetry
  module Docs
    # The four gallery indexes - /components, /charts, /motion and /blocks:
    # a card for every catalog entry of the section, with a picture of its
    # first example. The pictures are committed under
    # app/assets/images/poetry_docs/previews, one in light and one in dark
    # for each entry, and `rake poetry_docs:previews` takes them again.
    #
    # @example The cards of the charts index
    #   Gallery.groups("charts") # => { nil => [#<Entry slug="adapter" ...>, ...] }
    module Gallery
      # The sections with an index, in the order the site lists them.
      SECTIONS = %w[components charts motion blocks].freeze

      # The colour schemes each entry is photographed in.
      SCHEMES = %w[light dark].freeze

      # Each index's heading, what it counts and the sentence under the heading.
      PAGES = {
        "components" => [ "Components", "components", "Every component Poetry ships, grouped by what it is for. " \
                                         "Each card shows the component's first example; its page has the rest, " \
                                         "the API and the keyboard and screen reader notes." ],
        "charts" => [ "Charts", "charts", "The chart families poetry-charts draws on the server as SVG. " \
                                "Each card shows the family's first example." ],
        "motion" => [ "Motion", "effects", "The effects poetry-motion adds to a page. The server draws each one " \
                                "finished, so a page reads right before its JavaScript runs and for a " \
                                "visitor who asks for reduced motion." ],
        "blocks" => [ "Blocks", "blocks", "Whole sections of an app built from the components: copy one into a view " \
                                "and change what it says." ]
      }.freeze

      module_function

      # The heading of a section's index.
      #
      # @param section [String] one of SECTIONS
      # @return [String]
      def title(section) = PAGES.fetch(section)[0]

      # What the index counts, in the plural: "effects" for motion.
      #
      # @param section [String] one of SECTIONS
      # @return [String]
      def noun(section) = PAGES.fetch(section)[1]

      # The sentence under the heading.
      #
      # @param section [String] one of SECTIONS
      # @return [String]
      def intro(section) = PAGES.fetch(section)[2]

      # A section's catalog entries.
      #
      # @param section [String] one of SECTIONS
      # @return [Array<DocsCatalog::Entry>]
      def entries(section)
        raise ArgumentError, "no gallery for #{section.inspect}" unless SECTIONS.include?(section)

        DocsCatalog.public_send(section)
      end

      # The cards under each heading: the components by family, the other
      # sections under one list with no heading (the nil key).
      #
      # @param section [String] one of SECTIONS
      # @return [Hash{String, nil => Array<DocsCatalog::Entry>}]
      def groups(section)
        section == "components" ? DocsCatalog.component_groups : { nil => entries(section) }
      end

      # Every entry with an index card, across the four sections.
      #
      # @return [Array<DocsCatalog::Entry>]
      def all_entries = SECTIONS.flat_map { |section| entries(section) }

      # The page the camera photographs: the standalone view of the
      # entry's default example, or of the block.
      #
      # @param entry [DocsCatalog::Entry]
      # @return [String]
      def example_path(entry)
        return "/examples/blocks/#{entry.slug}" if entry.section == "blocks"

        "/examples/#{entry.section}/#{entry.slug}/default"
      end

      # The picture's asset name, for image_path and image_tag.
      #
      # @param entry [DocsCatalog::Entry]
      # @param scheme [String] one of SCHEMES
      # @return [String]
      def image(entry, scheme)
        raise ArgumentError, "no scheme #{scheme.inspect}" unless SCHEMES.include?(scheme)

        "poetry_docs/previews/#{entry.section}/#{entry.slug}#{"-dark" if scheme == "dark"}.webp"
      end

      # Where the picture is kept in the engine.
      #
      # @param entry [DocsCatalog::Entry]
      # @param scheme [String] one of SCHEMES
      # @return [Pathname]
      def file(entry, scheme) = Poetry::Docs.root.join("app/assets/images", image(entry, scheme))

      # How many examples the entry's page shows, or nil for a block, which
      # has one page and no examples.
      #
      # @param entry [DocsCatalog::Entry]
      # @return [Integer, nil]
      def example_count(entry)
        return nil if entry.section == "blocks"

        Poetry::Docs.root.glob("app/views/examples/#{entry.section}/#{entry.slug}/_*.html.erb").size
      end

      # The words a card answers to in the index's filter, lowercased: the
      # entry's name, address and description, and the headings on its page
      # from the search index, so the name of an example finds the entry
      # that shows it.
      #
      # @param entry [DocsCatalog::Entry]
      # @return [String]
      def words(entry)
        headings = page_headings.fetch(entry.path, []).map { |hit| hit["title"] }
        [ entry.title, entry.slug.tr("-", " "), entry.description, *headings ].compact.join(" ").downcase.squish
      end

      # The search index's headings by the page they are on.
      #
      # @return [Hash{String => Array<Hash>}] heading entries by page path
      def page_headings
        @page_headings ||= SearchIndex.headings.group_by { |hit| hit["path"].split("#").first }
      end

      # The index as markdown, its twin at /<section>.md: every entry with
      # its address and description, under the same headings as the cards.
      #
      # @param section [String] one of SECTIONS
      # @return [String]
      def markdown(section)
        parts = [ "# #{title(section)}", intro(section) ]
        groups(section).each do |heading, list|
          lines = list.map do |entry|
            [ "- [#{entry.title}](#{entry.path}.md)", entry.description.presence ].compact.join(": ")
          end
          parts << [ ("## #{heading}" if heading), lines.join("\n") ].compact.join("\n\n")
        end
        "#{parts.join("\n\n")}\n"
      end
    end
  end
end
