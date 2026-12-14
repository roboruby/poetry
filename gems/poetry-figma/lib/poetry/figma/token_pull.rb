# frozen_string_literal: true

require "poetry/core"

module Poetry
  module Figma
    # A designer's token edits, read back from a library file, as the token
    # file Poetry's importer takes: `bin/rails "poetry:figma:import[path]"`,
    # which runs every color through the WCAG AA gate and writes the host's
    # design-overrides.css.
    #
    # The importer rewrites that file from what it is given, so a pull hands
    # it the whole set: the host's current overrides, both modes, with the
    # file's edits on top. An edit is a value that differs from the base,
    # the value Poetry last wrote into the variable (kept in the variable's
    # shared plugin data). A file built before bases were kept compares a
    # color against the CSS it was made from.
    #
    # Tokens Poetry derives from another (the radius and spacing steps, the
    # status colors' strong companions) are not imported: their edits are
    # reported with the token to change instead. Where the host's override
    # and the file both changed a token since the base, the pull keeps the
    # host's and reports the conflict; force: takes the file's.
    #
    # @example
    #   pull = Poetry::Figma::TokenPull.new(state, host_css: File.read(overrides))
    #   File.write("figma-tokens.json", JSON.pretty_generate(pull.tokens))
    #   puts pull.report("figma-tokens.json")
    class TokenPull
      # Two 8-bit steps on any channel: a color that went to code and back is
      # rounded through OKLCH on the way.
      TOLERANCE = 2.0 / 255
      # The color modes Poetry's tokens have.
      MODES = %w[light dark].freeze

      # One token value the file changed, and what the pull does with it:
      # :import, :derived, :conflict, :mode (a mode Poetry lacks),
      # :unreadable (an alias out of the file), :no_base or :new.
      Change = Struct.new(:name, :mode, :from, :to, :status, :note, keyword_init: true)

      # @return [Array<Change>]
      attr_reader :changes

      # @param state [Hash] what PoetryApplier.tokenState() returned from the file
      # @param host_css [String, nil] the host's design-overrides.css, when it has one
      # @param force [Boolean] take the file's value where the host changed the token too
      def initialize(state, host_css: nil, force: false)
        @state = state
        @host = host_css && Poetry::Core::TokenImport.css_vars(host_css, name: "design-overrides.css")
        @force = force
        @changes = read_changes
      end

      # The token file for the importer, in Poetry's own token format
      # (tokens.dtcg.json's shape): the host's overrides with the file's
      # edits on top.
      #
      # @return [Hash]
      def tokens
        colors = MODES.to_h { |mode| [mode, (@host&.dig("colors", mode) || {}).dup] }
        radius = @host&.dig("radius")
        imported.each do |change|
          if change.name == "radius"
            radius = format("%grem", (change.to / Tokens::REM).round(4))
          else
            colors[change.mode][change.name] = Poetry::Core::Tokens::Color.from_srgb(
              change.to.values_at("r", "g", "b"), alpha: change.to.fetch("a", 1.0)
            )
          end
        end
        out = { "color" => colors.transform_values { |set| set.sort.to_h { |name, color| [name, dtcg(color)] } } }
        out["dimension"] = { "radius" => { "$type" => "dimension", "$value" => radius } } if radius
        out
      end

      # The changes that go to the importer.
      #
      # @return [Array<Change>]
      def imported
        @changes.select { |change| change.status == :import }
      end

      # What the importer will do with the token file: the same plan
      # `poetry:figma:import` makes, AA gate and all, so the report can say
      # what ships before anything is written.
      #
      # @return [Poetry::Core::DesignMd::Import::Plan]
      def verdict
        @verdict ||= Poetry::Core::DesignMd::Import.new.plan(Poetry::Core::TokenImport.figma(tokens))
      end

      # The pull as text: the edits, what is not imported and why, the
      # importer's verdict, and the command to run.
      #
      # @param path [String] where the token file was written
      # @return [String]
      def report(path)
        lines = ["From #{@state["library"].to_s.empty? ? "the file" : @state["library"]}: " \
                 "#{imported.length} #{imported.length == 1 ? "edit" : "edits"} to import."]
        imported.each { |change| lines << "  #{line(change)}" }
        section(lines, :derived, "Derived in Poetry, not imported (change the token named instead):")
        section(lines, :conflict, "Changed in code and in the file since Poetry last wrote them " \
                                  "(the host's override kept; --force takes the file's):")
        section(lines, :mode, "In a mode Poetry does not have:")
        section(lines, :unreadable, "Not readable here:")
        section(lines, :new,
                "New variables in Poetry's collections (not Poetry tokens; add them in code or remove them):")
        legacy = @changes.count { |change| change.status == :no_base }
        if legacy == 1
          lines << "1 variable has no base yet; apply the plan once to record it."
        elsif legacy.positive?
          lines << "#{legacy} variables have no base yet; apply the plan once to record them."
        end
        if @host
          carried = MODES.sum { |mode| @host.dig("colors", mode).to_h.length } + (@host["radius"] ? 1 : 0)
          lines << "Carried over from the host's design-overrides.css: #{carried} #{carried == 1 ? "value" : "values"}."
        end
        lines.concat(verdict_lines)
        lines << "" << "Wrote #{path}. To import it: bin/rails \"poetry:figma:import[#{path}]\""
        lines.join("\n")
      end

      # A token's value as the report shows it: a color in hex (with its alpha), a size in px.
      #
      # @param value [Hash, Numeric, nil]
      # @return [String]
      def show(value)
        case value
        when Numeric then "#{format("%g", value.round(2))}px"
        when Hash
          hex = "##{value.values_at("r", "g", "b").map { |x| format("%02x", (x * 255).round) }.join}"
          value.fetch("a", 1.0) < 1.0 ? "#{hex} at #{(value["a"] * 100).round}%" : hex
        else "nothing"
        end
      end

      private

      def read_changes
        @state.fetch("variables").flat_map { |variable| changes_in(variable) } +
          Array(@state["strays"]).map do |stray|
            Change.new(name: stray["name"], status: :new, note: "in #{stray["collection"]}")
          end
      end

      def changes_in(variable)
        variable.fetch("values").filter_map do |mode, value|
          base = base_for(variable, mode)
          next if base && same?(value, base)

          change = Change.new(name: variable["name"], mode: mode, from: base, to: value)
          if (alias_name = variable.dig("aliases", mode))
            change.note = "an alias to #{alias_name}"
          end
          classify(change, variable)
        end
      end

      def classify(change, variable)
        change.status =
          if change.to.nil? then :unreadable
          elsif change.from.nil? then :no_base
          elsif variable["collection"] == Tokens::SIZE_COLLECTION then size_status(change)
          elsif !MODES.include?(change.mode) then :mode
          elsif variable["derived"] then derived(change, change.name.delete_suffix("-strong"))
          elsif conflict?(change) then :conflict
          else :import
          end
        change
      end

      # Only the radius is a token; its steps and the spacing steps are
      # Tailwind's multiples of it and of --spacing.
      def size_status(change)
        return :import if change.name == "radius"

        derived(change, change.name.start_with?("radius") ? "radius" : "spacing")
      end

      def derived(change, from)
        change.note = [change.note, "change #{from}"].compact.join("; ")
        :derived
      end

      # Whether the host overrides the token with a value other than the base:
      # the code changed it too since Poetry last wrote the file.
      def conflict?(change)
        return false if @force

        host = @host&.dig("colors", change.mode, change.name)
        return false unless host

        rgb = host.srgb
        hosted = { "r" => rgb[0], "g" => rgb[1], "b" => rgb[2], "a" => host.alpha }
        # Both changed it, to the same color: they agree.
        both = !same?(hosted, change.from) && !same?(hosted, change.to)
        change.note = "the host has #{host.css}" if both
        both
      end

      # The value Poetry last wrote, or for a file from before bases were
      # kept, the color the variable was made from.
      def base_for(variable, mode)
        base = variable.dig("base", mode)
        return base if base

        css = variable.dig("css", mode)
        css && Color.parse(css)
      end

      def same?(left, right)
        if left.is_a?(Numeric) || right.is_a?(Numeric)
          left.is_a?(Numeric) && right.is_a?(Numeric) && (left - right).abs <= 0.01
        else
          left.is_a?(Hash) && right.is_a?(Hash) && Color.close?(left, right, tolerance: TOLERANCE)
        end
      end

      def dtcg(color)
        value = { "colorSpace" => "oklch", "components" => [color.l, color.c, color.h] }
        value["alpha"] = color.alpha if color.alpha < 1.0
        { "$type" => "color", "$value" => value }
      end

      def section(lines, status, title)
        list = @changes.select { |change| change.status == status }
        return if list.empty?

        lines << title
        list.each { |change| lines << "  #{line(change)}" }
      end

      def line(change)
        mode = change.mode && !%w[default].include?(change.mode) ? " (#{change.mode})" : ""
        text = "#{change.name}#{mode}"
        text += ": #{show(change.from)} -> #{show(change.to)}" if change.from || change.to
        change.note ? "#{text} (#{change.note})" : text
      end

      # The importer's verdict on the pairs the file's edits touch: failing
      # pairs are dropped (with the nearest passing color), faint lines warned.
      def verdict_lines
        return [] if imported.empty?

        touched = imported.map { |change| [change.mode, change.name] }
        results = verdict.contrast.select do |result|
          result.roles.any? do |role|
            touched.include?([result.mode, role])
          end
        end
        failing = results.reject(&:pass)
        lines = ["The importer's AA check: #{results.length - failing.length} of #{results.length} pairs " \
                 "these edits touch pass."]
        failing.each { |result| lines << "  #{result}" }
        verdict.dropped.each do |drop|
          next unless touched.include?([drop.mode, drop.name])

          lines << "  dropped #{drop.name} (#{drop.mode}): #{drop.reason}"
        end
        verdict.edges.each { |edge| lines << "  #{edge}" }
        lines
      end
    end
  end
end
