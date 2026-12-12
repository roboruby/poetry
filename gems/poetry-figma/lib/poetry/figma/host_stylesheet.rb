# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"

module Poetry
  module Figma
    # The stylesheet an app's library is captured with: the app's own
    # Tailwind entry (its theme, its overrides, its own CSS), compiled again
    # with Poetry's component previews as sources. The app's build holds the
    # classes its views and Poetry's components use; a preview draws a
    # component with classes of its own (a width to lay out in, a grid of
    # examples), which no app's build has.
    #
    # @example
    #   Poetry::Figma::HostStylesheet.compile(Rails.root) # => "/*! tailwindcss ... */"
    module HostStylesheet
      # Where an app installed by `poetry:install` keeps its Tailwind entry (tailwindcss-rails 4).
      ENTRY = "app/assets/tailwind/application.css"

      module_function

      # The app's stylesheet with the previews' classes.
      #
      # @param root [String, Pathname] the app's root
      # @param sources [Array<String>] the files whose classes are added
      # @return [String] the compiled CSS
      # @raise [RuntimeError] when the app has no Tailwind entry, or Tailwind fails
      def compile(root, sources: preview_sources)
        entry = File.join(root.to_s, ENTRY)
        raise "#{ENTRY} is not in #{root}: the capture compiles the app's Tailwind entry" unless File.file?(entry)

        Dir.mktmpdir("poetry-figma-css") do |dir|
          input = File.join(dir, "input.css")
          output = File.join(dir, "output.css")
          File.write(input, entry_css(entry, sources))
          # From the app's root, where its entry's own sources are found.
          out, status = Open3.capture2e(tailwind, "-i", input, "-o", output, chdir: root.to_s)
          raise "Tailwind could not compile #{ENTRY}: #{out.lines.last(3).join.strip}" unless status.success?

          File.read(output)
        end
      end

      # The entry Tailwind is given: the app's own, then each source.
      #
      # @param entry [String] the app's entry, an absolute path
      # @param sources [Array<String>]
      # @return [String]
      def entry_css(entry, sources)
        ([%(@import "#{entry}";)] + sources.map { |source| %(@source "#{source}";) }).join("\n") << "\n"
      end

      # Poetry's preview files and the block templates the library draws, as
      # poetry-ui's own preview build lists them (rakelib/css.rake), less its
      # test host's layout.
      #
      # @return [Array<String>]
      def preview_sources
        ui = Poetry::Ui.root
        (Dir[ui.join("app/components/**/preview.rb").to_s] +
          Dir[ui.join("app/components/**/*preview*.html.erb").to_s] +
          Dir[ui.join("lib/generators/poetry/block/templates/*.html.erb").to_s]).sort
      end

      # The Tailwind executable the app's bundle has (tailwindcss-ruby, which tailwindcss-rails brings).
      #
      # @return [String]
      def tailwind
        require "tailwindcss/ruby"
        Tailwindcss::Ruby.executable
      end
    end
  end
end
