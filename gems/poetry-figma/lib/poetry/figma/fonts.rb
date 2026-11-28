# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module Poetry
  module Figma
    # The Inter the capture renders with: the one Figma has. Measured on
    # 2026-11-28, Figma's Inter sets text at Inter 3.19's widths rounded up to
    # whole pixels (19 of 20 samples exact; Inter 4 was off by 0.9 px on
    # average), so Chrome renders the components with Inter 3.19's static
    # fonts and the two sides wrap and hug alike.
    #
    # @example
    #   Poetry::Figma::Fonts.install("tmp/library/fonts")
    #   Poetry::Figma::Fonts.css("/pf/fonts") # => "@font-face { ... }"
    module Fonts
      # Inter's release whose metrics Figma's Inter has.
      VERSION = "3.19"
      # The release archive.
      ARCHIVE = "https://github.com/rsms/inter/releases/download/v#{VERSION}/Inter-#{VERSION}.zip".freeze
      # Each weight's file in the release's "Inter Web" folder.
      WEIGHTS = { 100 => "Thin", 200 => "ExtraLight", 300 => "Light", 400 => "Regular", 500 => "Medium",
                  600 => "SemiBold", 700 => "Bold", 800 => "ExtraBold", 900 => "Black" }.freeze

      module_function

      # Puts the static woff2 of every weight in +dir+, fetching the release once.
      #
      # @param dir [String]
      # @return [String] the directory
      def install(dir)
        FileUtils.mkdir_p(dir)
        return dir if WEIGHTS.values.all? { |name| File.exist?(File.join(dir, "Inter-#{name}.woff2")) }

        Dir.mktmpdir("poetry-figma-inter") do |work|
          archive = File.join(work, "inter.zip")
          system("curl", "-fsSL", "-o", archive, ARCHIVE, exception: true)
          system("unzip", "-o", "-q", archive, "-d", work, exception: true)
          WEIGHTS.each_value do |name|
            FileUtils.cp(File.join(work, "Inter Web", "Inter-#{name}.woff2"), dir)
          end
        end
        dir
      end

      # The @font-face rules for every weight, the files served under +prefix+.
      #
      # @param prefix [String] the URL path the fonts are served from
      # @return [String]
      def css(prefix)
        WEIGHTS.map do |weight, name|
          %(@font-face { font-family: "Inter"; src: url("#{prefix}/Inter-#{name}.woff2") format("woff2"); ) +
            %(font-weight: #{weight}; font-style: normal; })
        end.join("\n")
      end
    end
  end
end
