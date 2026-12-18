# frozen_string_literal: true

module Poetry
  module Eval
    # The layout run (protocol and pre-registered predictions:
    # eval/layout.md). The usage skill's reference files are cut by
    # component and by block; the run sets that layout against the one it
    # replaced, a file a family, for an agent with a shell and no MCP
    # server. This module is both halves of it: the earlier layout rebuilt
    # from the files written today, so the two arms hold the same
    # contracts word for word, and the reading of what each unit did. Pure:
    # the fixture hands it the file map, and the rake task the manifests
    # and the findings.
    module Layout
      # The layouts, the earlier one first.
      LAYOUTS = %w[families files].freeze
      # The trials in the order they run: the layouts alternate, so a
      # change in the model or the machine over the run falls on both.
      TRIALS = %w[families-1 files-1 families-2 files-2 families-3 files-3].freeze
      # The folder a layout's hosts are built under. It is in front of the
      # agent as its working directory, so it says nothing of the layout.
      HOSTS = { "families" => "cedar", "files" => "maple" }.freeze
      # Dollars one trial of 12 units may cost, and the most the run may
      # spend: a trial is not started when the spend so far and one more
      # trial could pass the cap.
      ONE_TRIAL = 14.0
      CAP = 90.0

      # A traced call the belt refused: it asked and nothing ran.
      REFUSED = /\[error: [^\]]*(?:permission|requires approval|not allowed|denied|haven't granted)/i
      # A traced read of one of the usage skill's reference files: a
      # family's file or an index (forms), or a file in a folder (forms/button).
      REFERENCE = %r{\ARead: \.claude/skills/poetry/references/([a-z_]+(?:/[a-z0-9_-]+)?)\.md}
      # The commands a unit is counted by, each by how its traced call begins.
      COMMANDS = %w[show search guide start check].to_h do |name|
        [name, %r{\ABash: (?:\./)?bin/poetry\s+#{name}\b}]
      end.freeze

      # P1: the share of the earlier layout's reference characters a unit may read.
      HALF = 0.5
      # P2: the share of the earlier layout's cost a unit has to save.
      SAVING = 0.10
      # P3 and P4: the margin, in pages and in warnings, over a layout's pooled trials.
      MARGIN = 2
      # P4: how many times the earlier layout's warnings may be left.
      WARNINGS = 1.25
      # P5: how many turns the median may rise by.
      TURNS = 3

      # The words of the menu that differ between the layouts:
      # [as written today, as shipped with a file a family].
      MENU = [
        ["  `references/blocks.md`, the list of blocks (a block's source is\n  " \
         "`references/blocks/<name>.md`), and run\n  `bin/rails g poetry:block --list`. Composing a screen from\n  " \
         "scratch when a block matched is the known losing path.\n",
         "  `references/blocks.md` and `bin/rails g poetry:block --list`.\n  " \
         "Composing a screen from scratch when a block matched is the\n  known losing path.\n"],
        [/^Every component has a file of its own that holds its full contract\n.*?^them\. A block's file holds its source\.\n/m, # rubocop:disable Layout/LineLength
         "Load the reference for the family you are composing in - each file\n" \
         "carries the full contracts (options, variants, slots, wiring, RULE\nlines) for its components:\n"],
        [", form_builder (the form builder's rules)\n", "\n"]
      ].freeze

      # The paragraph that opened the blocks' file when it held every block's source.
      BLOCKS = <<~MD
        # poetry blocks - vetted composed screens

        Blocks are the DEFAULT starting point for a screen, not a
        fallback: the MCP `compose` tool routes a brief to the right one
        automatically (call it first); this file carries the same catalog
        with full source. `bin/rails g poetry:block <name>` copies one
        into app/views/blocks/ as source the app owns. Blocks carry the
        composed patterns - containment, status color-coding, page
        furniture, realistic content - so a screen starts composed, not
        blank. The sample content is meant to be replaced.
      MD

      # A file in a folder of the usage skill: the folder, then the name.
      MEMBER = %r{\Areferences/([^/]+)/([^/]+)\.md\z}
      # The line a block's source follows in its file.
      SOURCE = "Source (adapt freely - the sample content is meant to be replaced):\n\n"
      # A block's file read back: its title, its name, its description,
      # what it composes, and its source.
      BLOCK = /\A# (.+) \(`([^`]+)`\)\n([^\n]*)\nComposes: ([^\n]*)\.\n[^\n]*\n\n#{Regexp.escape(SOURCE)}(.*)\n\z/m

      # The text of today is not the text this was written against.
      class Error < StandardError; end

      module_function

      # The usage skill laid out as it shipped before the cut: one file a
      # family that holds every one of its components in full, one file for
      # every block with its source, and the menu that sent an agent to a
      # family's file. Rebuilt from the files written today, so a contract
      # reads the same in both layouts.
      #
      # @param files [Hash{String => String}] the usage skill as written today, by path
      # @param families [Array<String>] the gem's own families, whose file
      #   ends with the form builder's rules or with the line they would take
      # @return [Hash{String => String}] the earlier layout, by path
      def families(files, families: Poetry::Ui::SKILL_FAMILIES.keys)
        folders = files.keys.filter_map { |path| path[MEMBER, 1] }.uniq
        files.each_with_object({}) do |(path, text), laid|
          next if path.match?(MEMBER)

          folder = path[%r{\Areferences/([^/]+)\.md\z}, 1]
          members = files.select { |member, _| member[MEMBER, 1] == folder }
          laid[path] = if path == "SKILL.md" then menu(text)
                       elsif !folders.include?(folder) then text
                       elsif folder == "blocks" then blocks_file(members)
                       else family_file(members, own: families.include?(folder))
                       end
        end
      end

      # The menu with the words of the earlier layout in place of today's.
      def menu(text)
        MENU.reduce(text) do |menu, (today, earlier)|
          found = today.is_a?(Regexp) ? menu[today] : (today if menu.include?(today))
          unless found
            raise Error, "the menu's words were not found in SKILL.md - bring Layout::MENU up to date: " \
                         "#{today.inspect}"
          end

          menu.sub(found) { earlier }
        end
      end

      # A family's one file: its heading, its opening words, then every
      # member's section, the form builder's rules last.
      def family_file(members, own:)
        parts = members.map { |path, text| [path[MEMBER, 2], *member_parts(path, text)] }
        builder, components = parts.partition { |name, *| name == Poetry::Core::SkillText::BUILDER_FILE }
        _name, heading, opening, = components.first
        sections = components.map(&:last).join("\n")
        ending = own ? "#{builder.dig(0, 3)&.chomp}\n" : ""
        "# #{heading}\n\n#{opening}\n\n#{sections}\n#{ending}"
      end

      # A member's file read back: the family's heading, its opening words, the member's section.
      def member_parts(path, text)
        match = text.match(/\A# \S+ - ([^\n]+)\n\n(.*?)\n\n(## .*)\z/m)
        raise Error, "#{path} does not open with its family's words - bring Layout up to date" unless match

        match.captures
      end

      # The blocks' one file: the paragraph, then every block with its source.
      def blocks_file(members)
        sections = members.map do |path, text|
          match = text.match(BLOCK)
          raise Error, "#{path} is not a block's file as this reads one - bring Layout up to date" unless match

          title, name, description, composes, source = match.captures
          "## Block: #{title} (`#{name}`)\n\n#{description}\n" \
            "Composes: #{composes}. Generate: `bin/rails g poetry:block #{name}`.\n#{SOURCE}#{source}"
        end
        sections.empty? ? "#{BLOCKS}\n" : "#{BLOCKS}\n#{sections.join("\n\n")}\n\n"
      end

      # One unit as the run reads it.
      #
      # @param entry [Hash] the unit's manifest entry
      # @param findings [Hash, nil] what the check finds in its page
      #   (`"errors"`, `"warnings"`, `"design"`), or nil for no page
      # @return [Hash]
      def unit(entry, findings: nil)
        trace = Array(entry["trace"]).grep_v(REFUSED)
        reading = entry["reading"] || {}
        opened = trace.filter_map { |line| line[REFERENCE, 1] }
        { "cost_usd" => entry["cost_usd"], "turns" => entry["num_turns"], "duration_s" => entry["duration_s"],
          "read_references" => reading["family"], "read_command_line" => reading["command_line"],
          "read_all" => reading["all"],
          "reference_reads" => opened.size, "reference_files" => opened.uniq.sort,
          "searches" => entry.fetch("tools", {}).values_at("Grep", "Glob").sum(&:to_i),
          "commands" => COMMANDS.transform_values { |pattern| trace.count { |line| line.match?(pattern) } },
          "errors_left" => findings&.fetch("errors"), "warnings_left" => findings&.fetch("warnings"),
          "design_left" => findings&.fetch("design"),
          "artifact" => entry["artifact"] == true, "error" => entry["error"] }
      end

      # One layout's units, pooled over its trials.
      #
      # @param units [Array<Hash>] the units as {.unit} reads them
      # @return [Hash]
      def pool(units)
        ran = units.reject { |one| one["error"] }
        { "units" => units.size, "errored" => units.size - ran.size,
          "cost_usd" => ran.sum { |one| one["cost_usd"].to_f }.round(2),
          "mean_cost_usd" => mean(ran.filter_map { |one| one["cost_usd"] })&.round(3),
          "median_turns" => median(ran.filter_map { |one| one["turns"] }),
          "median_duration_s" => median(ran.filter_map { |one| one["duration_s"] }),
          "mean_read_references" => mean(ran.filter_map { |one| one["read_references"] })&.round,
          "mean_read_command_line" => mean(ran.filter_map { |one| one["read_command_line"] })&.round,
          "mean_read_all" => mean(ran.filter_map { |one| one["read_all"] })&.round,
          "median_reference_files" => median(ran.map { |one| one["reference_files"].size }),
          "opened_no_reference_file" => ran.count { |one| one["reference_files"].empty? },
          "searched" => ran.count { |one| one["searches"].positive? },
          "ran" => COMMANDS.keys.to_h { |name| [name, ran.count { |one| one.dig("commands", name).to_i.positive? }] },
          "pages_with_errors" => ran.count { |one| one["errors_left"].to_i.positive? },
          "errors_left" => ran.sum { |one| one["errors_left"].to_i },
          "warnings_left" => ran.sum { |one| one["warnings_left"].to_i },
          "design_left" => ran.sum { |one| one["design_left"].to_i },
          "no_page" => ran.count { |one| !one["artifact"] } }
      end

      # The run's result: each layout pooled, the five predictions, and the
      # rule for shipping read over them.
      #
      # @param units [Hash{String => Array<Hash>}] the units by layout
      # @return [Hash]
      def result(units)
        pooled = LAYOUTS.to_h { |layout| [layout, pool(units.fetch(layout, []))] }
        earlier, cut = pooled.values_at(*LAYOUTS)
        predictions = predictions(earlier, cut)
        { "schema" => "layout-v1", "layouts" => pooled, "predictions" => predictions,
          "ship" => ship(predictions, earlier, cut) }
      end

      # The five predictions, each true, false, or nil where a layout has no unit to read.
      def predictions(earlier, cut)
        warnings = [cut, earlier].map { |layout| layout["warnings_left"] + layout["design_left"] }
        { "p1_half_the_reference_characters_read" =>
            both(cut, earlier, "mean_read_references") { |new, old| new <= old * HALF },
          "p2_a_unit_costs_a_tenth_less" =>
            both(cut, earlier, "mean_cost_usd") { |new, old| new <= old * (1 - SAVING) },
          "p3_no_more_pages_with_errors" => cut["pages_with_errors"] <= earlier["pages_with_errors"] + MARGIN,
          "p4_no_more_warnings_left" => warnings.first <= (warnings.last * WARNINGS) + MARGIN,
          "p5_no_more_turns" => both(cut, earlier, "median_turns") { |new, old| new <= old + TURNS } }
      end

      # The rule for shipping: P3, P4 and P5 hold, and a unit does not cost
      # more. nil where a layout has no unit to read: the rule has no answer yet.
      def ship(predictions, earlier, cut)
        no_dearer = both(cut, earlier, "mean_cost_usd") { |new, old| new <= old }
        held = predictions.values_at("p3_no_more_pages_with_errors", "p4_no_more_warnings_left", "p5_no_more_turns")
        return nil if no_dearer.nil? || held.include?(nil)

        no_dearer && held.all?
      end

      # The mean of a list of numbers, or nil for none.
      #
      # @param numbers [Array<Numeric>]
      # @return [Float, nil]
      def mean(numbers) = numbers.empty? ? nil : numbers.sum.to_f / numbers.size

      # The middle of a list of numbers, or nil for none.
      #
      # @param numbers [Array<Numeric>]
      # @return [Numeric, nil]
      def median(numbers)
        sorted = numbers.sort
        return nil if sorted.empty?

        middle = sorted.size / 2
        sorted.size.odd? ? sorted[middle] : ((sorted[middle - 1] + sorted[middle]) / 2.0).round(1)
      end

      # The block's answer over one measure of the two layouts, or nil
      # where either has none.
      def both(cut, earlier, key)
        new = cut[key]
        old = earlier[key]
        new && old ? yield(new, old) : nil
      end
    end
  end
end
