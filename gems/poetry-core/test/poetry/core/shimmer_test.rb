# frozen_string_literal: true

require "test_helper"

module Poetry
  module Core
    # tokens/aliases.css defines the shimmer a second time, so that it
    # follows data-motion on <html>. What it gives back under
    # data-motion="full", and what it takes under "reduce", are the vendored
    # utility's own words: a refresh of the vendored file that changes them
    # has to change them here.
    class ShimmerTest < Minitest::Test
      PROPERTIES = %w[background-image -webkit-text-fill-color animation].freeze

      def vendored = utility("vendor/shadcn-tailwind/tailwind.css")
      def followed = utility("tokens/aliases.css")

      # The body of a file's shimmer utility, on one line, comments dropped.
      def utility(file)
        Core.root.join(file).read[/^@utility shimmer \{\n(.*?)^\}/m, 1].gsub(%r{/\*.*?\*/}m, "").gsub(/\s+/, " ")
      end

      # What a piece of the utility says of the properties its stop touches,
      # the first time it names each.
      def said(piece)
        PROPERTIES.to_h { |property| [property, piece[/(?<![\w-])#{property}: ([^;]+);/, 1]] }
      end

      def test_full_gives_back_what_the_stop_takes_in_the_utilitys_own_words
        given_back = followed[/data-motion="full".*(?=:where\(:root\[data-motion="reduce"\])/]

        assert_equal said(vendored), said(given_back)
        assert_includes said(given_back)["background-image"], "linear-gradient"
        assert_includes vendored, "&:where([dir=\"rtl\"], [dir=\"rtl\"] *) { animation-direction: reverse; }"
        assert_includes given_back, "&:where([dir=\"rtl\"], [dir=\"rtl\"] *) { animation-direction: reverse; }"
      end

      def test_reduce_is_the_utilitys_own_stop
        stop = vendored[/@media \(prefers-reduced-motion: reduce\) \{ ([^}]*)\}/, 1]

        assert_equal PROPERTIES.sort, stop.scan(/([\w-]+): /).flatten.sort
        assert_equal stop, followed[/data-motion="reduce"\] \*\)& \{ ([^}]*)\}/, 1]
      end
    end
  end
end
